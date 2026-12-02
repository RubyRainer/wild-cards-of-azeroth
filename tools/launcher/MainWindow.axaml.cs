using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using Avalonia.Platform.Storage;
using Avalonia.Threading;

namespace HordesOfAzeroth.Launcher
{
    // The Wild Cards of Azeroth launcher: installs and updates the game, then plays it
    // on the Wild Cards server. Play starts the game at its login screen; Login there
    // asks the launcher's agent (tools\agent) to log in to the server and carry the
    // game's connection through the server's tunnel, so the launcher stays running
    // (in the tray) while the game does.
    public partial class MainWindow : Window
    {
        // Bug reports go to the GitHub repository's issues.
        static string NewIssueUrl => string.IsNullOrEmpty(UpdateCheck.Repository) ? "" : $"https://github.com/{UpdateCheck.Repository}/issues/new?template=bug_report.md";
        static readonly TimeSpan UpdateInterval = TimeSpan.FromMinutes(15);
        static readonly TimeSpan ServerCheckInterval = TimeSpan.FromMinutes(1);
        static string FullRepairText => Loc.T("The launcher checks every game file and puts back the ones that are missing or damaged. Your characters live on the server and aren't touched.");
        static string QuickRepairText => Loc.T("Some game files were missing or damaged, so the launcher puts them back.");

        enum LauncherState { Missing, NotInstalled, Installing, Ready, UpdateAvailable, Starting, Playing }

        readonly GameFolder m_folder = GameFolder.Find();
        readonly GameClient m_game;
        readonly UpdateCheck m_updates;
        readonly LauncherSettings m_settings;
        readonly Installer m_installer;
        static readonly TimeSpan MenuReclickWindow = TimeSpan.FromMilliseconds(300);
        readonly Dictionary<ContextMenu, DateTime> m_menuClosedAt = new Dictionary<ContextMenu, DateTime>();
        readonly DispatcherTimer m_updateTimer = new DispatcherTimer();
        readonly DispatcherTimer m_serverTimer = new DispatcherTimer();
        TrayIcon m_tray;
        NativeMenuItem m_trayOpen;
        NativeMenuItem m_trayQuit;
        LauncherState m_state;
        Manifest m_latest;
        List<ReleaseNote> m_notes = new List<ReleaseNote>();
        int m_notePage;
        bool m_quitting;
        bool m_closed;
        bool m_setUp;
        bool m_askingToClose;
        bool m_shuttingDown;
        bool m_checkingServer;
        CancellationTokenSource m_installCancel;
        bool m_updating;
        bool m_repairing;
        WildCards.Agent.LobbyService m_lobby;

        // The Wild Cards server everyone plays on (from the release's manifest).
        string ServerAddress => m_latest?.Server ?? UpdateCheck.DefaultServer;

        public MainWindow()
        {
            InitializeComponent();
            Loc.Use(GameConfig.ReadLanguage(m_folder));
            Loc.Apply(this);
            m_game = new GameClient(m_folder);
            m_updates = new UpdateCheck(m_folder);
            m_settings = LauncherSettings.Load(m_folder);
            m_game.UseDirectX12 = m_settings.UseDirectX12;
            m_installer = new Installer(m_folder);
            StartAgent();
            WatchMenuClosing(LanguageMenu, OptionsMenu);
            Opened += OnOpened;
            Closing += OnClosing;
            Closed += (s, e) => m_closed = true;
            KeyDown += (s, e) =>
            {
                if (e.Key == Key.Escape)
                    SetNotesOpen(false);
            };
            Program.LaunchRequested += () => Dispatcher.UIThread.Post(ShowFromTray);
        }

        IBrush Brush(string key) => (IBrush)Application.Current.FindResource(key);

        async void OnOpened(object sender, EventArgs e)
        {
            // Avalonia raises Opened every time the window is shown again from the tray.
            if (m_setUp)
            {
                RefreshState();
                _ = CheckServerAsync();
                return;
            }
            m_setUp = true;
            Installer.RemoveOldLauncher();
            OldWorld.ForgetServerAtSignIn();
            ClientFonts.Load(m_folder);
            UseClientFonts();
            LoadArt();
            ShowLanguage();
            CreateTray();

            m_latest = m_updates.LoadCached();
            ShowNotes(m_latest?.Notes);
            RefreshState();

            m_serverTimer.Interval = ServerCheckInterval;
            m_serverTimer.Tick += async (s, a) => await CheckServerAsync();
            m_serverTimer.Start();
            _ = CheckServerAsync();

            m_updateTimer.Interval = UpdateInterval;
            m_updateTimer.Tick += async (s, a) => await CheckForUpdatesAsync(false);
            m_updateTimer.Start();
            await CheckForUpdatesAsync(false);

            if (m_game.IsRunning)
                await WatchRunningGameAsync();
        }

        void UseClientFonts()
        {
            TitleText.FontFamily = ClientFonts.Title;
            Tagline.FontFamily = ClientFonts.Body;
            PrimaryButton.FontFamily = ClientFonts.Title;
        }

        void LoadArt()
        {
            foreach (string candidate in new[] { Path.Combine(m_folder.LauncherData, "launcher-art.jpg"), Path.Combine(m_folder.LauncherData, "launcher-art.png") })
            {
                if (!File.Exists(candidate))
                    continue;
                try
                {
                    Art.Source = new Bitmap(candidate);
                    return;
                }
                catch (Exception e) when (e is IOException || e is ArgumentException || e is InvalidOperationException)
                {
                }
            }
            using (Stream art = AssetLoader.Open(new Uri("avares://WildCardsLauncher/art/background.jpg")))
                Art.Source = new Bitmap(art);
        }

        // ---- The local link to the server -----------------------------------------

        // The agent the game's login screen calls (127.0.0.1, with this session's secret)
        // to log in to the server through its tunnel.
        void StartAgent()
        {
            try
            {
                m_lobby = new WildCards.Agent.LobbyService(new WildCards.Agent.AgentOptions
                {
                    Secret = WildCards.Agent.LobbyService.NewSecret(),
                    ApiPortFallback = true,
                    LogFile = Path.Combine(m_folder.Root, "Logs", "agent.log"),
                });
                m_lobby.Start();
                m_game.LobbySecret = m_lobby.Secret;
                m_game.LobbyPort = m_lobby.ApiPort;
            }
            catch (Exception error) when (!(error is OutOfMemoryException))
            {
                m_lobby = null;
                LauncherLog.Write(m_folder, "The launcher's link to the server couldn't start: " + error.Message);
            }
        }

        // The line under Play: whether the server is up, and how many are playing.
        async Task CheckServerAsync()
        {
            if (m_checkingServer || !IsVisible)
                return;
            m_checkingServer = true;
            string server = ServerAddress;
            try
            {
                if (string.IsNullOrEmpty(ServerText.Text))
                    ShowServer("Muted", Loc.T("Checking {0}…", server));
                using CancellationTokenSource timeout = new CancellationTokenSource(TimeSpan.FromSeconds(10));
                using HttpResponseMessage response = await Web.Client.GetAsync($"https://{server}/wildcards.json", timeout.Token);
                if ((int)response.StatusCode >= 500)
                {
                    ShowServer("Problem", Loc.T("The server isn't running right now. Try again later."));
                    return;
                }
                if (!response.IsSuccessStatusCode)
                {
                    ShowServer("Problem", Loc.T("{0} isn't answering as a Wild Cards server", server));
                    return;
                }
                Dictionary<string, object> status = Json.Parse(await response.Content.ReadAsStringAsync(timeout.Token)) as Dictionary<string, object>;
                int online = status != null && status.TryGetValue("online", out object count) && count != null ? Convert.ToInt32(count, CultureInfo.InvariantCulture) : 0;
                string players = online == 0 ? Loc.T("nobody playing yet") : online == 1 ? Loc.T("1 playing") : Loc.T("{0} playing", online);
                ShowServer("Ok", Loc.T("{0} is online · {1}", server, players));
            }
            catch (Exception e) when (Web.IsProblem(e) || e is OperationCanceledException || e is InvalidOperationException || e is FormatException
                                      || e is InvalidCastException || e is OverflowException || e is KeyNotFoundException || e is System.Text.Json.JsonException)
            {
                ShowServer("Warn", Loc.T("Can't reach {0}. Check your internet connection.", server));
            }
            finally
            {
                m_checkingServer = false;
            }
        }

        void ShowServer(string colour, string text)
        {
            ServerDot.Fill = Brush(colour);
            ServerText.Text = text;
        }

        void SignUp_Click(object sender, RoutedEventArgs e) => Platform.OpenUrl($"https://{ServerAddress}/signup");

        void MyAccount_Click(object sender, RoutedEventArgs e) => Platform.OpenUrl($"https://{ServerAddress}/account");

        void Website_Click(object sender, RoutedEventArgs e) => Platform.OpenUrl($"https://{ServerAddress}/");

        // ---- Tray, closing and quitting -------------------------------------------

        void CreateTray()
        {
            if (!Platform.HasTray)
                return;
            NativeMenu menu = new NativeMenu();
            m_trayOpen = new NativeMenuItem(Loc.T("Open launcher"));
            m_trayOpen.Click += (s, e) => ShowFromTray();
            m_trayQuit = new NativeMenuItem(Loc.T("Quit"));
            m_trayQuit.Click += (s, e) => QuitFromTray();
            menu.Items.Add(m_trayOpen);
            menu.Items.Add(m_trayQuit);
            m_tray = new TrayIcon
            {
                Icon = new WindowIcon(AssetLoader.Open(new Uri("avares://WildCardsLauncher/art/icon.ico"))),
                ToolTipText = Loc.T("Wild Cards of Azeroth"),
                Menu = menu,
                IsVisible = true,
            };
            m_tray.Clicked += (s, e) => ShowFromTray();
            TrayIcon.SetIcons(Application.Current, new TrayIcons { m_tray });
        }

        public void ShowFromTray()
        {
            if (m_shuttingDown || m_closed)
                return;
            Show();
            if (WindowState == WindowState.Minimized)
                WindowState = WindowState.Normal;
            Activate();
            _ = CheckServerAsync();
        }

        void TuckAway()
        {
            if (Platform.HasTray)
                Hide();
            else
                WindowState = WindowState.Minimized;
        }

        async void QuitFromTray()
        {
            if (m_state == LauncherState.Playing || m_state == LauncherState.Starting)
            {
                ShowFromTray();
                await Dialog.TellAsync(this, Loc.T("Close the game first. The launcher carries the game's connection to the server until then."));
                return;
            }
            m_quitting = true;
            Close();
        }

        async void OnClosing(object sender, WindowClosingEventArgs e)
        {
            if (m_shuttingDown)
                return;
            if (m_quitting)
            {
                Shutdown();
                return;
            }
            if (m_state == LauncherState.Starting || m_state == LauncherState.Playing)
            {
                e.Cancel = true;
                TuckAway();
                return;
            }
            if (m_state == LauncherState.Installing)
            {
                e.Cancel = true;
                if (m_askingToClose)
                    return;
                m_askingToClose = true;
                bool stop = await Dialog.AskAsync(this, Loc.T("Stop installing? The launcher carries on where it stopped next time."));
                m_askingToClose = false;
                if (!stop)
                    return;
                m_installCancel?.Cancel();
                m_quitting = true;
                Close();
                return;
            }
            Shutdown();
        }

        void Shutdown()
        {
            if (m_shuttingDown)
                return;
            m_shuttingDown = true;
            try
            {
                m_lobby?.Stop();
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                LauncherLog.Write(m_folder, "Stopping the link to the server: " + e.Message);
            }
            m_lobby = null;
            m_updateTimer.Stop();
            m_serverTimer.Stop();
            if (m_tray != null)
            {
                m_tray.IsVisible = false;
                m_tray.Dispose();
                m_tray = null;
            }
            if (Application.Current.ApplicationLifetime is Avalonia.Controls.ApplicationLifetimes.IClassicDesktopStyleApplicationLifetime desktop)
                desktop.Shutdown();
        }

        // ---- State ----------------------------------------------------------------

        void RefreshState()
        {
            GameVersion installed = m_folder.InstalledVersion;
            InstalledText.Text = installed != null ? Loc.T("{0} installed", installed.PatchName) : Loc.T("Not installed");

            if (m_state == LauncherState.Starting || m_state == LauncherState.Playing || m_state == LauncherState.Installing)
                return;

            WowFolderItem.IsVisible = !m_folder.IsDevelopmentTree && (m_folder.WowIsSeparate || !m_folder.HasClient);
            if (!m_folder.HasClient)
            {
                SetState(LauncherState.Missing, Loc.T("Can't find World of Warcraft"), Loc.T("Choose your World of Warcraft 1.12.1 folder, the one with WoW.exe. Wild Cards only reads it."));
                OfferWowFolderChoice();
                return;
            }
            if (m_folder.IsDevelopmentTree)
            {
                ShowDevelopmentState();
                return;
            }
            if (!IsInstalled())
            {
                if (!Installer.IsStockClient(m_folder))
                {
                    SetState(LauncherState.Missing, Loc.T("This client can't be used"), Loc.T("Wild Cards of Azeroth needs the English World of Warcraft 1.12.1 (build 5875) WoW.exe."));
                    OfferWowFolderChoice();
                }
                else if (m_installer.IsComplete)
                    SetState(LauncherState.NotInstalled, Loc.T("Some game files are missing"), Loc.T("press Repair to put them back"));
                else if (m_installer.CompletedSteps.Count > 0)
                    SetState(LauncherState.NotInstalled, Loc.T("The install isn't finished"), Loc.T("press Continue to carry on where it stopped"));
                else
                    SetState(LauncherState.NotInstalled, Loc.T("Ready to install"), Loc.T("the install takes a few minutes"));
                return;
            }
            if (m_latest?.Version != null && (m_latest.Version.IsNewerThan(installed) || m_installer.ChangedPackages(m_latest).Count > 0))
            {
                string size = m_latest.DownloadSize > 0 ? $"{m_latest.DownloadSize / 1048576.0:0.0} MB · " : "";
                string note = m_installer.HasOldWorld
                    ? Loc.T("the world this PC ran is backed up, then removed")
                    : Loc.T("your characters live on the server and stay as they are");
                SetState(LauncherState.UpdateAvailable, Loc.T("{0} is ready", m_latest.Version.PatchName), size + note);
                return;
            }
            SetState(LauncherState.Ready, Loc.T("Ready to play"), Loc.T("Log in with the account you signed up for on the website."));
        }

        // A development checkout (play.bat's folder) is built, not installed: Play uses the
        // client built there. The launcher never installs, updates or repairs over it.
        void ShowDevelopmentState()
        {
            if (!File.Exists(m_folder.GameExe))
                SetState(LauncherState.Missing, Loc.T("Build the game first"), Loc.T("This folder is a source checkout: build the client (see BUILDING.md)."));
            else
                SetState(LauncherState.Ready, Loc.T("Ready to play"), Loc.T("from the source checkout"));
        }

        // No usable World of Warcraft found: the main button picks the folder.
        void OfferWowFolderChoice()
        {
            if (m_folder.IsDevelopmentTree)
                return;
            PrimaryButton.Content = Loc.T("Choose folder…");
            PrimaryButton.IsEnabled = true;
        }

        // The game can live in a folder of its own; it reads World of Warcraft 1.12.1 from
        // wherever that is (GameFolder.WowRoot).
        async Task ChooseWowFolderAsync()
        {
            if (m_folder.IsDevelopmentTree || (m_state != LauncherState.Missing && m_state != LauncherState.NotInstalled && m_state != LauncherState.Ready && m_state != LauncherState.UpdateAvailable))
                return;
            IStorageFolder start = m_folder.WowRoot != null ? await StorageProvider.TryGetFolderFromPathAsync(m_folder.WowRoot) : null;
            IReadOnlyList<IStorageFolder> picked = await StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions
            {
                Title = Loc.T("Choose your World of Warcraft 1.12.1 folder"),
                AllowMultiple = false,
                SuggestedStartLocation = start,
            });
            string path = picked.Count > 0 ? picked[0].TryGetLocalPath() : null;
            if (string.IsNullOrEmpty(path))
                return;
            string problem = m_folder.UseWowFolder(path);
            if (problem != null)
            {
                ShowProblem(Loc.T("That folder can't be used"), problem);
                return;
            }
            LauncherLog.Write(m_folder, "World of Warcraft folder: " + m_folder.WowRoot);
            ClientFonts.Load(m_folder);
            UseClientFonts();
            RefreshState();
        }

        async void WowFolderItem_Click(object sender, RoutedEventArgs e) => await ChooseWowFolderAsync();

        bool IsInstalled()
        {
            if (m_folder.IsDevelopmentTree)
                return false;
            if (m_folder.InstalledVersion == null || !File.Exists(m_folder.GameExe))
                return false;
            bool installedByLauncher = File.Exists(Path.Combine(m_folder.LauncherData, "install-steps.txt"));
            return !installedByLauncher || m_installer.IsComplete;
        }

        void ShowProgress(bool visible) => Progress.Opacity = visible ? 1 : 0;

        void SetState(LauncherState state, string status, string detail)
        {
            m_state = state;
            StatusText.Text = status;
            StatusText.Foreground = Brush(state == LauncherState.Missing ? "Problem" : "Text");
            StatusDetail.Text = string.IsNullOrEmpty(detail) ? "" : detail;
            bool busy = state == LauncherState.Starting || state == LauncherState.Installing;
            Progress.IsIndeterminate = busy;
            Progress.Value = 0;
            ShowProgress(busy);
            switch (state)
            {
                case LauncherState.Missing:
                    PrimaryButton.Content = Loc.T("Install");
                    PrimaryButton.IsEnabled = false;
                    break;
                case LauncherState.NotInstalled:
                    PrimaryButton.Content = m_installer.IsComplete ? Loc.T("Repair") : m_installer.CompletedSteps.Count > 0 ? Loc.T("Continue") : Loc.T("Install");
                    PrimaryButton.IsEnabled = true;
                    break;
                case LauncherState.Installing:
                    PrimaryButton.Content = m_repairing ? Loc.T("Repairing…") : m_updating ? Loc.T("Updating…") : Loc.T("Installing…");
                    PrimaryButton.IsEnabled = false;
                    break;
                case LauncherState.UpdateAvailable:
                    PrimaryButton.Content = Loc.T("Update");
                    PrimaryButton.IsEnabled = true;
                    break;
                case LauncherState.Starting:
                    PrimaryButton.Content = Loc.T("Starting…");
                    PrimaryButton.IsEnabled = false;
                    break;
                case LauncherState.Playing:
                    PrimaryButton.Content = Loc.T("Playing");
                    PrimaryButton.IsEnabled = false;
                    break;
                default:
                    PrimaryButton.Content = Loc.T("Play");
                    PrimaryButton.IsEnabled = true;
                    break;
            }
        }

        void ShowProblem(string status, string detail)
        {
            LauncherLog.Write(m_folder, $"{status}: {detail}");
            StatusText.Text = status;
            StatusText.Foreground = Brush("Problem");
            StatusDetail.Text = detail;
            Progress.IsIndeterminate = false;
            Progress.Value = 0;
            ShowProgress(false);
        }

        async Task CheckForUpdatesAsync(bool userAsked)
        {
            try
            {
                string server = ServerAddress;
                m_latest = await m_updates.FetchAsync();
                if (await RefreshLauncherFirstAsync(m_latest))
                    return;
                ShowNotes(m_latest.Notes);
                RefreshState();
                if (userAsked && m_state == LauncherState.Ready)
                    StatusDetail.Text = Loc.T("up to date");
                if (ServerAddress != server)
                    _ = CheckServerAsync();
            }
            catch (Exception e) when (Web.IsProblem(e) || e is IOException || e is InvalidOperationException || e is ArgumentException || e is KeyNotFoundException || e is InvalidCastException || e is System.Text.Json.JsonException)
            {
                if (m_latest == null)
                    ShowNotes(null);
                if (userAsked)
                    ShowProblem(Loc.T("Couldn't check for updates"), Web.Describe(e));
            }
        }

        async Task<bool> RefreshLauncherFirstAsync(Manifest manifest)
        {
            if (!IsInstalled() || (m_state != LauncherState.Ready && m_state != LauncherState.UpdateAvailable) || m_game.IsRunning || !m_installer.LauncherOutdated(manifest))
                return false;
            m_updating = true;
            SetState(LauncherState.Installing, Loc.T("Updating the launcher"), "");
            try
            {
                await m_installer.RefreshLauncherAsync(manifest, CancellationToken.None);
            }
            catch
            {
                m_updating = false;
                m_state = LauncherState.Ready;
                RefreshState();
                throw;
            }
            RestartLauncher();
            return true;
        }

        // ---- Patch notes (the drawer) ---------------------------------------------

        void NotesButton_Click(object sender, RoutedEventArgs e) => SetNotesOpen(!NotesDrawer.Classes.Contains("open"));

        void CloseNotes_Click(object sender, RoutedEventArgs e) => SetNotesOpen(false);

        void SetNotesOpen(bool open)
        {
            NotesDrawer.Classes.Set("open", open);
            if (open && m_state != LauncherState.Installing && m_notes.Count > 0 && m_settings.NotesSeen != m_notes[0].Version.Full)
            {
                m_settings.NotesSeen = m_notes[0].Version.Full;
                m_settings.Save();
            }
            ShowNotesDot();
        }

        // A dot on Patch notes while the newest version's notes haven't been opened.
        void ShowNotesDot() => NotesDot.IsVisible = m_notes.Count > 0 && m_settings.NotesSeen != m_notes[0].Version.Full;

        void ShowNotes(List<ReleaseNote> notes)
        {
            if (notes == null || notes.Count == 0)
                notes = m_updates.LocalNotes();
            m_notes = notes.OrderByDescending(n => n.Version).ToList();
            m_notePage = 0;
            if (m_state != LauncherState.Installing)
                ShowNotePage();
            ShowNotesDot();
        }

        void ShowNotePage()
        {
            NotesPanel.Children.Clear();
            NotesScroll.Offset = default;
            NotesPanel.Children.Add(Kicker(Loc.T("PATCH NOTES")));
            if (m_notes.Count == 0)
            {
                NotesPager.IsVisible = false;
                NotesPanel.Children.Add(Paragraph(Loc.T("Patch notes appear here once the launcher can reach GitHub."), Brush("Muted")));
                return;
            }
            ReleaseNote note = m_notes[m_notePage];
            NotesPanel.Children.Add(new TextBlock
            {
                Text = note.Version.PatchName,
                FontSize = 22,
                FontWeight = FontWeight.Bold,
                FontFamily = ClientFonts.Title,
                Foreground = Brush("GoldText"),
                Margin = new Thickness(0, 4, 0, 10),
            });
            foreach (string line in note.Text.Split('\n').Select(l => l.TrimEnd('\r')).Where(l => l.Trim().Length > 0))
                NotesPanel.Children.Add(NoteLine(line));
            ShowNotePager();
        }

        void ShowNotePager()
        {
            NotesPager.IsVisible = m_notes.Count > 1;
            OlderNotes.IsEnabled = m_notePage < m_notes.Count - 1;
            NewerNotes.IsEnabled = m_notePage > 0;
            NotePageText.Text = Loc.T("{0} of {1}", m_notePage + 1, m_notes.Count);
        }

        void OlderNotes_Click(object sender, RoutedEventArgs e)
        {
            if (m_notePage >= m_notes.Count - 1)
                return;
            m_notePage++;
            ShowNotePage();
        }

        void NewerNotes_Click(object sender, RoutedEventArgs e)
        {
            if (m_notePage <= 0)
                return;
            m_notePage--;
            ShowNotePage();
        }

        Control NoteLine(string line)
        {
            IBrush colour = Brush("Text");
            string trimmed = line.TrimStart();
            if (trimmed.StartsWith("#### "))
                return NoteSubheading(trimmed.Substring(5).Trim());
            if (trimmed.StartsWith("### "))
                return NoteHeading(trimmed.Substring(4).Trim());
            if (!trimmed.StartsWith("- "))
                return NoteText(trimmed, colour);
            Grid row = new Grid { Margin = new Thickness(0, 0, 0, 6), ColumnDefinitions = new ColumnDefinitions("16,*") };
            row.Children.Add(new TextBlock { Text = "◆", Foreground = Brush("Gold"), FontSize = 8, Margin = new Thickness(0, 5, 0, 0) });
            TextBlock text = NoteText(trimmed.Substring(2), colour);
            text.Margin = new Thickness(0);
            Grid.SetColumn(text, 1);
            row.Children.Add(text);
            return row;
        }

        TextBlock NoteText(string text, IBrush colour)
        {
            TextBlock block = Paragraph("", colour);
            block.Inlines = new InlineCollection();
            bool afterOldValue = false;
            int at = 0;
            while (at < text.Length)
            {
                int strike = text.IndexOf("~~", at, StringComparison.Ordinal);
                int bold = text.IndexOf("**", at, StringComparison.Ordinal);
                int next = strike < 0 ? bold : bold < 0 ? strike : Math.Min(strike, bold);
                int close = next < 0 ? -1 : text.IndexOf(text.Substring(next, 2), next + 2, StringComparison.Ordinal);
                if (close < 0)
                {
                    block.Inlines.Add(new Run(text.Substring(at)));
                    break;
                }
                string between = text.Substring(at, next - at);
                if (between.Length > 0)
                    block.Inlines.Add(new Run(between));
                string inner = text.Substring(next + 2, close - next - 2);
                if (next == strike)
                {
                    block.Inlines.Add(new Run(inner) { Foreground = Brush("NoteOldValue") });
                    afterOldValue = true;
                }
                else
                {
                    bool isNewValue = afterOldValue && between.Trim().Length <= 2;
                    block.Inlines.Add(new Run(inner) { FontWeight = FontWeight.SemiBold, Foreground = isNewValue ? Brush("NoteNewValue") : colour });
                    afterOldValue = false;
                }
                at = close + 2;
            }
            return block;
        }

        TextBlock NoteHeading(string text)
        {
            return new TextBlock
            {
                Text = text.ToUpperInvariant(),
                FontSize = 13,
                FontWeight = FontWeight.Bold,
                Foreground = Brush("Accent"),
                Margin = new Thickness(0, 12, 0, 6),
            };
        }

        TextBlock NoteSubheading(string text)
        {
            return new TextBlock
            {
                Text = text.ToUpperInvariant(),
                FontSize = 11,
                FontWeight = FontWeight.Bold,
                Foreground = Brush("Text"),
                Margin = new Thickness(0, 6, 0, 4),
            };
        }

        static TextBlock Paragraph(string text, IBrush colour)
        {
            return new TextBlock { Text = text, Foreground = colour, FontSize = 13, LineHeight = 19, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 8) };
        }

        TextBlock Kicker(string text) => new TextBlock { Text = text, FontSize = 11, FontWeight = FontWeight.Bold, Foreground = Brush("Accent") };

        TextBlock CardTitle(string text) => new TextBlock
        {
            Text = text,
            FontSize = 18,
            FontWeight = FontWeight.Bold,
            Foreground = Brush("Text"),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 4, 0, 8),
        };

        void AddChecklist(string[] steps, int current)
        {
            for (int i = 0; i < steps.Length; i++)
            {
                bool done = i < current;
                bool now = i == current;
                NotesPanel.Children.Add(new TextBlock
                {
                    Text = (done ? "✓  " : now ? "◆  " : "·  ") + Loc.T(steps[i]),
                    FontSize = 12.5,
                    FontWeight = now ? FontWeight.SemiBold : FontWeight.Normal,
                    Foreground = Brush(now ? "Accent" : done ? "Text" : "Muted"),
                    Opacity = done || now ? 1 : 0.6,
                    Margin = new Thickness(0, i == 0 ? 6 : 2, 0, 2),
                });
            }
        }

        void ShowInstallCard(int current)
        {
            NotesPanel.Children.Clear();
            NotesPager.IsVisible = false;
            NotesPanel.Children.Add(Kicker(Loc.T("FIRST INSTALL")));
            NotesPanel.Children.Add(CardTitle(Loc.T("Setting up Wild Cards of Azeroth")));
            IBrush text = Brush("Text");
            NotesPanel.Children.Add(Paragraph(Loc.T("The launcher downloads the game and builds its card icons from your own World of Warcraft files. You can close it and come back; it carries on where it stopped."), text));
            NotesPanel.Children.Add(Paragraph(Loc.T("Meanwhile, sign up on the server's website. Once you're let in, press Play and log in with that account."), text));
            AddChecklist(Installer.Steps, current);
            SetNotesOpen(true);
        }

        void ShowStepsCard(string kicker, string title, string explanation, string[] steps, int current)
        {
            NotesPanel.Children.Clear();
            NotesPager.IsVisible = false;
            NotesPanel.Children.Add(Kicker(kicker));
            NotesPanel.Children.Add(CardTitle(title));
            NotesPanel.Children.Add(Paragraph(explanation, Brush("Text")));
            AddChecklist(steps, current);
            SetNotesOpen(true);
        }

        void ShowRepairCard(int current, string explanation) =>
            ShowStepsCard(Loc.T("REPAIR"), Loc.T("Repairing Wild Cards of Azeroth"), explanation, Installer.RepairSteps, current);

        void ShowStepProgress(InstallProgress p)
        {
            StatusText.Text = Loc.T(Installer.InProgress(p.Step));
            StatusDetail.Text = string.IsNullOrEmpty(p.Detail) ? "" : Loc.T(p.Detail);
            Progress.IsIndeterminate = p.Fraction < 0;
            if (p.Fraction >= 0)
                Progress.Value = p.Fraction;
        }

        // ---- Install, update, repair ------------------------------------------------

        async void PrimaryButton_Click(object sender, RoutedEventArgs e)
        {
            if (m_state == LauncherState.UpdateAvailable)
            {
                await UpdateAsync();
                return;
            }
            if (m_state == LauncherState.Ready)
                await PlayAsync();
            else if (m_state == LauncherState.NotInstalled && m_installer.IsComplete)
                await RepairAsync(false);
            else if (m_state == LauncherState.NotInstalled)
                await InstallAsync();
            else if (m_state == LauncherState.Missing && !m_folder.IsDevelopmentTree)
                await ChooseWowFolderAsync();
        }

        async Task InstallAsync()
        {
            m_installCancel = new CancellationTokenSource();
            SetState(LauncherState.Installing, Loc.T("Getting ready"), "");
            ShowInstallCard(0);
            IProgress<InstallProgress> progress = new Progress<InstallProgress>(p =>
            {
                if (m_state != LauncherState.Installing)
                    return;
                ShowInstallCard(Array.IndexOf(Installer.Steps, p.Step));
                ShowStepProgress(p);
            });
            try
            {
                m_latest = await m_updates.FetchAsync();
                if (await m_installer.RefreshLauncherBeforeResumingAsync(m_latest, m_installCancel.Token))
                {
                    RestartLauncher();
                    return;
                }
                await m_installer.InstallAsync(m_latest, progress, m_installCancel.Token);
                m_state = LauncherState.Ready;
                ShowNotes(m_latest.Notes);
                SetNotesOpen(false);
                RefreshState();
                _ = CheckServerAsync();
            }
            catch (OperationCanceledException)
            {
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                m_state = LauncherState.NotInstalled;
                RefreshState();
                ShowProblem(Loc.T("The install stopped"), e.Message);
            }
        }

        async Task UpdateAsync()
        {
            if (m_game.IsRunning)
            {
                ShowProblem(Loc.T("Close the game first"), Loc.T("the update replaces files the game has open"));
                return;
            }
            Manifest manifest = m_latest;
            m_installCancel = new CancellationTokenSource();
            m_updating = true;
            string[] steps = m_installer.UpdateSteps;
            bool fromOldWorld = m_installer.HasOldWorld;
            string title = Loc.T("Updating to {0}", manifest.Version.PatchName);
            string explanation = fromOldWorld
                ? Loc.T("Wild Cards now plays on the Wild Cards server. The world this PC ran until now is backed up (its characters and accounts) and then removed to free the space. You can close the launcher and come back; it carries on where it stopped.")
                : Loc.T("Your characters live on the server and stay as they are. You can close the launcher and come back; it carries on where it stopped.");
            SetState(LauncherState.Installing, Loc.T("Getting ready"), "");
            ShowStepsCard(Loc.T("UPDATE"), title, explanation, steps, 0);
            IProgress<InstallProgress> progress = new Progress<InstallProgress>(p =>
            {
                if (m_state != LauncherState.Installing)
                    return;
                ShowStepsCard(Loc.T("UPDATE"), title, explanation, steps, Array.IndexOf(steps, p.Step));
                ShowStepProgress(p);
            });
            try
            {
                bool launcherChanged = await m_installer.UpdateAsync(manifest, progress, m_installCancel.Token);
                if (m_installer.OldWorldBackup != null)
                    await Dialog.TellAsync(this, Loc.T("Wild Cards now plays on the Wild Cards server. The characters and accounts of the world this PC ran are backed up in:\n\n{0}\n\nSign up on the server's website, then press Play and log in with that account.", m_installer.OldWorldBackup));
                if (launcherChanged)
                {
                    RestartLauncher();
                    return;
                }
                m_updating = false;
                m_state = LauncherState.Ready;
                ShowNotes(manifest.Notes);
                SetNotesOpen(false);
                RefreshState();
                StatusDetail.Text = Loc.T("updated to {0}", manifest.Version.PatchName);
            }
            catch (OperationCanceledException)
            {
                m_updating = false;
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                m_updating = false;
                m_state = LauncherState.Ready;
                RefreshState();
                ShowProblem(Loc.T("The update stopped"), e.Message);
            }
        }

        async Task RepairAsync(bool thorough)
        {
            if (m_game.IsRunning)
            {
                ShowProblem(Loc.T("Close the game first"), Loc.T("the repair replaces files the game has open"));
                return;
            }
            m_installCancel = new CancellationTokenSource();
            m_repairing = true;
            string explanation = thorough ? FullRepairText : QuickRepairText;
            SetState(LauncherState.Installing, Loc.T("Getting ready"), "");
            ShowRepairCard(0, explanation);
            IProgress<InstallProgress> progress = new Progress<InstallProgress>(p =>
            {
                if (m_state != LauncherState.Installing)
                    return;
                ShowRepairCard(Array.IndexOf(Installer.RepairSteps, p.Step), explanation);
                ShowStepProgress(p);
            });
            try
            {
                Manifest manifest = await LatestManifestAsync();
                await m_installer.RepairAsync(manifest, thorough, progress, m_installCancel.Token);
                m_repairing = false;
                m_state = LauncherState.Ready;
                ShowNotes(manifest.Notes);
                SetNotesOpen(false);
                RefreshState();
                if (m_state == LauncherState.Ready)
                    StatusDetail.Text = Loc.T("the game is repaired");
            }
            catch (OperationCanceledException)
            {
                m_repairing = false;
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                m_repairing = false;
                m_state = LauncherState.Ready;
                RefreshState();
                ShowProblem(Loc.T("The repair stopped"), e.Message);
            }
        }

        async Task<Manifest> LatestManifestAsync()
        {
            try
            {
                return m_latest = await m_updates.FetchAsync();
            }
            catch (Exception e) when (m_latest != null && (Web.IsProblem(e) || e is IOException))
            {
                return m_latest;
            }
        }

        void RestartLauncher()
        {
            string exe = Environment.ProcessPath;
            string current = Path.Combine(Path.GetDirectoryName(exe), Installer.LauncherFileName);
            if (File.Exists(current))
                exe = current;
            ProcessStartInfo restart = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe) };
            if (UpdateCheck.LocalSource != null)
            {
                restart.ArgumentList.Add("--source");
                restart.ArgumentList.Add(UpdateCheck.LocalSource);
            }
            try
            {
                Process.Start(restart)?.Dispose();
            }
            catch (System.ComponentModel.Win32Exception error)
            {
                LauncherLog.Write(m_folder, "Restart: " + error.Message);
                _ = Dialog.TellAsync(this, Loc.T("Windows didn't let the launcher restart itself. Close the launcher and open it again to finish the update."));
                return;
            }
            m_quitting = true;
            if (m_tray != null)
                m_tray.IsVisible = false;
            // Posted: a launcher updated from a local folder gets here while the
            // window is first shown, before Avalonia's main loop runs, and shutting
            // down then crashes the lifetime.
            Dispatcher.UIThread.Post(Shutdown);
        }

        // ---- Play ---------------------------------------------------------------------

        async Task PlayAsync()
        {
            SetState(LauncherState.Starting, Loc.T("Starting"), "");
            try
            {
                await RepairBeforePlayAsync();
                if (m_lobby == null)
                    throw new InvalidOperationException(Loc.T("The launcher's link to the server didn't start. Close the launcher and open it again."));
                m_game.Server = ServerAddress;
                m_game.Prepare();
                StatusDetail.Text = Loc.T("Starting the game");
                await m_game.StartAsync(CancellationToken.None);
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                m_state = LauncherState.Ready;
                RefreshState();
                ShowProblem(Loc.T("The game couldn't start"), e.Message);
                return;
            }
            await WatchRunningGameAsync();
        }

        async Task RepairBeforePlayAsync()
        {
            if (m_latest == null)
                return;
            bool checking = true;
            bool repairing = false;
            IProgress<InstallProgress> progress = new Progress<InstallProgress>(p =>
            {
                if (!checking || m_state != LauncherState.Starting)
                    return;
                repairing |= p.Fixing;
                if (!repairing)
                {
                    StatusDetail.Text = Loc.T(Installer.InProgress(p.Step));
                    return;
                }
                ShowRepairCard(Array.IndexOf(Installer.RepairSteps, p.Step), QuickRepairText);
                ShowStepProgress(p);
            });
            bool repaired = await m_installer.RepairAsync(m_latest, false, progress, CancellationToken.None);
            checking = false;
            if (!repaired)
                return;
            ShowNotes(m_latest.Notes);
            SetNotesOpen(false);
            SetState(LauncherState.Starting, Loc.T("Starting"), "");
        }

        async Task WatchRunningGameAsync()
        {
            SetState(LauncherState.Playing, Loc.T("Playing"), Loc.T("the launcher carries the game's connection to the server until you close the game"));
            SetNotesOpen(false);
            if (m_settings.KeepInTray)
                TuckAway();
            Task<bool> windowWatch = SwitchToDirectX12WhenNoWindowAsync();
            await m_game.WaitForAllToCloseAsync(CancellationToken.None);
            bool hungBeforeWindow = await windowWatch;
            m_lobby?.Join.Leave();
            ShowFromTray();
            m_state = LauncherState.Ready;
            RefreshState();
            if (hungBeforeWindow)
            {
                await PlayAsync();
                return;
            }
            await SwitchToDirectX12AfterDriverCrashAsync();
        }

        static readonly TimeSpan NoWindowLimit = TimeSpan.FromSeconds(60);

        async Task<bool> SwitchToDirectX12WhenNoWindowAsync()
        {
            if (m_settings.UseDirectX12 || !Platform.IsWindows)
                return false;
            if (await m_game.OpensWindowOrClosesWithinAsync(NoWindowLimit))
                return false;
            m_game.StopStartedGame();
            m_settings.UseDirectX12 = true;
            m_settings.Save();
            m_game.UseDirectX12 = true;
            LauncherLog.Write(m_folder, "The game opened no window within a minute on Vulkan; stopped it and started it again on DirectX 12.");
            return true;
        }

        async Task SwitchToDirectX12AfterDriverCrashAsync()
        {
            if (m_settings.UseDirectX12 || !CrashReports.GameCrashedInVulkanDriver(m_folder, m_game.LaunchedAt))
                return;
            m_settings.UseDirectX12 = true;
            m_settings.Save();
            m_game.UseDirectX12 = true;
            LauncherLog.Write(m_folder, "The game crashed in the graphics driver's Vulkan module; switched the game to DirectX 12.");
            await Dialog.TellAsync(this, Loc.T("The game crashed inside your graphics driver. It will use DirectX 12 from now on, so press Play to try again.\n\nUpdating your graphics driver may also fix it."));
        }

        // ---- Links and the settings menu ------------------------------------------

        async void CheckForUpdates_Click(object sender, RoutedEventArgs e)
        {
            if (m_state == LauncherState.Ready || m_state == LauncherState.UpdateAvailable || m_state == LauncherState.Missing)
                StatusDetail.Text = Loc.T("checking…");
            await CheckForUpdatesAsync(true);
        }

        void OpenGameFolder_Click(object sender, RoutedEventArgs e) => Platform.OpenFolder(m_folder.Root);

        void OpenAddOns_Click(object sender, RoutedEventArgs e)
        {
            Directory.CreateDirectory(m_folder.ClientAddOns);
            Platform.OpenFolder(m_folder.ClientAddOns);
        }

        void OpenLogs_Click(object sender, RoutedEventArgs e)
        {
            string logs = Path.GetDirectoryName(m_folder.ClientLog);
            Directory.CreateDirectory(logs);
            Platform.OpenFolder(logs);
        }

        void ReportBug_Click(object sender, RoutedEventArgs e)
        {
            if (SaveLogs() && NewIssueUrl.Length > 0)
                Platform.OpenUrl(NewIssueUrl);
        }

        void SaveLogs_Click(object sender, RoutedEventArgs e) => SaveLogs();

        bool SaveLogs()
        {
            try
            {
                Platform.ShowFile(LogBundle.Save(m_folder));
                return true;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                ShowProblem(Loc.T("The logs couldn't be saved"), e.Message);
                return false;
            }
        }

        void ShowLanguage() => LanguageButton.Content = GameConfig.LanguageName(GameConfig.ReadLanguage(m_folder));

        void ToggleMenu(ContextMenu menu, Control target, Action fill)
        {
            if (menu.IsOpen)
            {
                menu.Close();
                return;
            }
            if (m_menuClosedAt.TryGetValue(menu, out DateTime closed) && DateTime.UtcNow - closed < MenuReclickWindow)
                return;
            fill?.Invoke();
            menu.Open(target);
        }

        void WatchMenuClosing(params ContextMenu[] menus)
        {
            foreach (ContextMenu menu in menus)
                menu.Closed += (sender, e) => m_menuClosedAt[menu] = DateTime.UtcNow;
        }

        void LanguageButton_Click(object sender, RoutedEventArgs e) => ToggleMenu(LanguageMenu, LanguageButton, () =>
        {
            string current = GameConfig.ReadLanguage(m_folder);
            LanguageMenu.ItemsSource = GameConfig.Languages.Select(language => LanguageItem(language.Code, language.Name, current)).ToList();
        });

        MenuItem LanguageItem(string code, string name, string current)
        {
            MenuItem item = new MenuItem { Header = name, ToggleType = MenuItemToggleType.Radio, IsChecked = code == current };
            item.Click += (sender, e) =>
            {
                GameConfig.WriteLanguage(m_folder, code);
                ShowLanguage();
                ChangeLanguage(code);
            };
            return item;
        }

        void ChangeLanguage(string code)
        {
            Loc.Use(code);
            Loc.Apply(this);
            if (m_tray != null)
            {
                m_trayOpen.Header = Loc.T("Open launcher");
                m_trayQuit.Header = Loc.T("Quit");
                m_tray.ToolTipText = Loc.T("Wild Cards of Azeroth");
            }
            if (m_state != LauncherState.Installing)
                ShowNotePage();
            RefreshState();
            ServerText.Text = "";
            _ = CheckServerAsync();
        }

        void MoreButton_Click(object sender, RoutedEventArgs e) => ToggleMenu(OptionsMenu, MoreButton, null);

        void OptionsMenu_Opened(object sender, RoutedEventArgs e)
        {
            TrayItem.IsVisible = Platform.HasTray;
            TrayItem.IsChecked = m_settings.KeepInTray;
            RepairItem.IsVisible = !m_folder.IsDevelopmentTree;
            RepairItem.IsEnabled = m_state == LauncherState.Ready || m_state == LauncherState.UpdateAvailable || (m_state == LauncherState.NotInstalled && m_installer.IsComplete);
        }

        async void RepairItem_Click(object sender, RoutedEventArgs e)
        {
            string question = Loc.T("Repair checks every game file and downloads the ones that are missing or damaged. It takes a minute or two. Your characters live on the server and aren't touched.\n\nRepair the game now?");
            if (await Dialog.AskAsync(this, question))
                await RepairAsync(true);
        }

        void TrayItem_Click(object sender, RoutedEventArgs e)
        {
            m_settings.KeepInTray = TrayItem.IsChecked;
            m_settings.Save();
        }
    }
}

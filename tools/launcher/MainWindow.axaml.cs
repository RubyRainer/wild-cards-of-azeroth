using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using Avalonia.Platform.Storage;
using Avalonia.Threading;

namespace HordesOfAzeroth.Launcher
{
    public partial class MainWindow : Window
    {
        // Wild Cards has no Discord or donation page: empty links open nothing (the
        // buttons are hidden). Bug reports go to the GitHub repository's issues.
        static string NewIssueUrl => string.IsNullOrEmpty(UpdateCheck.Repository) ? "" : $"https://github.com/{UpdateCheck.Repository}/issues/new?template=bug_report.md";
        const string DiscordUrl = "";
        const string CoffeeUrl = "";
        static readonly TimeSpan UpdateInterval = TimeSpan.FromMinutes(15);
        static readonly TimeSpan BoardRefreshInterval = TimeSpan.FromMinutes(15);
        static string FullRepairText => Loc.T("The launcher checks every game file, puts back the ones that are missing or damaged and reloads the world. Your characters and unlocks are backed up first and stay as they are.");
        static string QuickRepairText => Loc.T("Some game files were missing or damaged, so the launcher puts them back. Your characters and unlocks stay as they are.");

        enum LauncherState { Missing, NotInstalled, Installing, Ready, UpdateAvailable, Starting, Playing, Stopping }

        readonly GameFolder m_folder = GameFolder.Find();
        readonly LocalServer m_server;
        readonly GameClient m_game;
        readonly UpdateCheck m_updates;
        readonly LauncherSettings m_settings;
        readonly Installer m_installer;
        readonly NavBuilder m_nav;
        readonly AccountSync m_accountSync;
        readonly SaveBackups m_saves;
        Accounts m_accounts;
        string m_busyButton;
        static readonly TimeSpan MenuReclickWindow = TimeSpan.FromMilliseconds(300);
        readonly Dictionary<ContextMenu, DateTime> m_menuClosedAt = new Dictionary<ContextMenu, DateTime>();
        CancellationTokenSource m_background;
        NavProgress m_backgroundProgress;
        readonly DispatcherTimer m_updateTimer = new DispatcherTimer();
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
        CancellationTokenSource m_installCancel;
        bool m_updating;
        bool m_repairing;
        WildCards.Agent.LobbyService m_lobby;

        public MainWindow()
        {
            InitializeComponent();
            Loc.Use(GameConfig.ReadLanguage(m_folder));
            Loc.Apply(this);
            m_server = new LocalServer(m_folder);
            m_game = new GameClient(m_folder);
            m_updates = new UpdateCheck(m_folder);
            m_settings = LauncherSettings.Load(m_folder);
            m_game.UseDirectX12 = m_settings.UseDirectX12;
            m_installer = new Installer(m_folder, m_server);
            m_nav = new NavBuilder(m_folder);
            m_accounts = Accounts.Load(m_folder);
            m_accountSync = new AccountSync(m_server, m_folder);
            m_saves = new SaveBackups(m_folder, m_server, m_installer, m_settings);
            StartLobby();
            SetUpServerMode();
            StartHiddenForServer();
            WatchMenuClosing(AccountMenu, LanguageMenu, OptionsMenu);
            Opened += OnOpened;
            Closing += OnClosing;
            Closed += (s, e) => m_closed = true;
            Program.LaunchRequested += startServer => Dispatcher.UIThread.Post(() => OnLaunchRequested(startServer));
        }

        IBrush Brush(string key) => (IBrush)Application.Current.FindResource(key);

        async void OnOpened(object sender, EventArgs e)
        {
            // Avalonia raises Opened every time the window is shown again from the tray: the
            // launcher sets itself up once (else a server started at sign-in hid its window
            // again at once, and each showing added another update check).
            if (m_setUp)
            {
                RefreshState();
                return;
            }
            m_setUp = true;
            Installer.RemoveOldLauncher();
            ClientFonts.Load(m_folder);
            TitleText.FontFamily = ClientFonts.Title;
            Tagline.FontFamily = ClientFonts.Body;
            LoadArt();
            ShowLanguage();
            ShowAccount();
            CreateTray();
            HideAfterServerStart();

            m_latest = m_updates.LoadCached();
            ShowNotes(m_latest?.Notes);
            RefreshState();
            if (m_settings.ServerMode || Program.StartedForServer)
                await StartServerModeAsync(false);
            if (ServerOnly)
                return;

            m_updateTimer.Interval = UpdateInterval;
            m_updateTimer.Tick += async (s, a) => await CheckForUpdatesAsync(false);
            m_updateTimer.Start();
            await CheckForUpdatesAsync(false);

            await AskAboutRunDataAsync();
            await ShareRunsAsync();
            await OfferCrashReportAsync();

            if (m_game.IsRunning)
                await WatchRunningGameAsync();
            else
                StartBackgroundBuild();
        }

        async Task AskAboutRunDataAsync()
        {
            if (m_settings.RunDataAsked || !RunUpload.IsConfigured)
                return;
            string question = Loc.T("Wild Cards of Azeroth is in early access. Can the launcher send data about your runs to help balance the game?\n\n"
                + "After each run it sends your build, picks, boss times and how the run ended, with a random id for this install. No names, chat or files. "
                + "You can turn it off any time in the … menu.");
            m_settings.SendRunData = await Dialog.AskAsync(this, question);
            m_settings.RunDataAsked = true;
            m_settings.Save();
        }

        async Task DownloadLeaderboardAsync()
        {
            if (!RunUpload.IsConfigured)
                return;
            bool reached = false;
            try
            {
                string board = await RunUpload.GetBoardAsync(m_settings.InstallId);
                if (board.Length <= Leaderboard.MaxBytes)
                {
                    Leaderboard.SaveServerBoard(m_folder, board);
                    m_settings.BoardSyncedAt = Leaderboard.SyncStamp();
                    m_settings.Save();
                    reached = true;
                }
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || Web.IsProblem(e))
            {
                LauncherLog.Write(m_folder, "Leaderboard: " + (e.InnerException != null ? e.Message + " (" + e.InnerException.Message + ")" : e.Message));
            }
            try
            {
                Leaderboard.Write(m_folder, m_settings, reached, RunRecords.Pending(RunRecords.Outbox(m_folder)).Count());
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                LauncherLog.Write(m_folder, "Leaderboard: " + e.Message);
            }
        }

        async Task OfferCrashReportAsync()
        {
            DateTime since = new DateTime(m_settings.CrashCheckedAt, DateTimeKind.Utc);
            bool firstCheck = m_settings.CrashCheckedAt == 0;
            m_settings.CrashCheckedAt = DateTime.UtcNow.Ticks;
            m_settings.Save();
            if (firstCheck || !m_settings.AskToSendCrashes || !RunUpload.IsConfigured)
                return;
            List<string> crashed = CrashReports.CrashedSince(m_folder, since);
            if (crashed.Count == 0)
                return;
            string what = string.Join(Loc.T(" and "), crashed.Select(name => Loc.T(name)));
            string question = Loc.T("{0} crashed last time. Send a crash report to the developer?\n\n"
                + "It holds the game's server and client logs, your character names and your game settings. You'll get a reference to put in your bug report.", char.ToUpperInvariant(what[0]) + what.Substring(1));
            if (!await Dialog.AskAsync(this, question))
                return;
            try
            {
                string reference = await CrashReports.SendAsync(m_folder, crashed);
                await Dialog.TellAsync(this, Loc.T("Your crash report was sent. Reference: {0}\n\nPut this reference in your bug report on GitHub or Discord.", reference));
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || Web.IsProblem(e))
            {
                LauncherLog.Write(m_folder, "Crash report: " + e.Message);
                ShowProblem(Loc.T("The crash report couldn't be sent"), Loc.T("Use Report a bug to save your logs and attach them to your bug report."));
            }
        }

        async Task ShareRunsAsync()
        {
            try
            {
                long offset = m_settings.RunLogOffset;
                long next = await Task.Run(() => ServerLogTrim.Trim(m_folder, RunRecords.Collect(m_folder, m_settings, offset)));
                m_settings.RunLogOffset = next;
                m_settings.Save();
                await RunUpload.SendRunsAsync(m_folder);
                await DownloadLeaderboardAsync();
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || Web.IsProblem(e))
            {
                LauncherLog.Write(m_folder, "Run data: " + e.Message);
            }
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

        void CreateTray()
        {
            if (!Platform.HasTray)
                return;
            NativeMenu menu = new NativeMenu();
            m_trayOpen = new NativeMenuItem(Loc.T("Open launcher"));
            m_trayOpen.Click += (s, e) => ShowFromTray();
            m_trayQuit = new NativeMenuItem(Loc.T("Quit"));
            m_trayQuit.Click += (s, e) => QuitFromTray();
            AddServerTrayItems(menu);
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
                await Dialog.TellAsync(this, Loc.T("Close the game first. The launcher keeps the game's server running until then."));
                return;
            }
            if (m_serverRunning)
            {
                ShowFromTray();
                int online = m_lobby?.Host.ConnectedCount ?? 0;
                string question = online > 0
                    ? Loc.T("Quit and stop the server? {0} friends are playing on it and will be sent home.", online)
                    : Loc.T("Quit and stop the server? Friends can't join until you start it again.");
                if (!await Dialog.AskAsync(this, question))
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
            if (m_serverRunning)
            {
                // The server keeps running in the tray; Quit there stops it.
                e.Cancel = true;
                TuckAway();
                return;
            }
            if (m_state == LauncherState.Starting || m_state == LauncherState.Playing || m_state == LauncherState.Stopping)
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

        // The Wild Cards lobby (hosting your world, joining friends') runs inside
        // the launcher; the client reaches it on 127.0.0.1 with this session's secret.
        void StartLobby()
        {
            try
            {
                m_lobby = new WildCards.Agent.LobbyService(new WildCards.Agent.AgentOptions
                {
                    Root = m_folder.Root,
                    DbPort = DatabasePorts.Saved(m_folder),
                    Secret = DevelopmentSecret() ?? WildCards.Agent.LobbyService.NewSecret(),
                    ApiPortFallback = true,
                });
                m_lobby.Start();
                m_game.LobbySecret = m_lobby.Secret;
                m_game.LobbyPort = m_lobby.ApiPort;
            }
            catch (Exception error)
            {
                m_lobby = null;
                LauncherLog.Write(m_folder, "Hosting and joining are off this session: " + error.Message);
            }
        }

        void Shutdown()
        {
            if (m_shuttingDown)
                return;
            m_shuttingDown = true;
            m_serverWatch.Stop();
            try
            {
                WildCards.Agent.LobbyService lobby = m_lobby;
                if (lobby != null)
                    Task.Run(() => lobby.StopAsync()).Wait(TimeSpan.FromSeconds(10));
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                LauncherLog.Write(m_folder, "Stopping the lobby: " + e.Message);
            }
            if (m_serverRunning && !m_game.IsRunning)
            {
                // Server mode kept the world running; it stops with the launcher.
                try
                {
                    Task.Run(() => m_server.StopAsync()).Wait(TimeSpan.FromSeconds(60));
                }
                catch (Exception e) when (!(e is OutOfMemoryException))
                {
                    LauncherLog.Write(m_folder, "Stopping the server: " + e.Message);
                }
            }
            m_serverRunning = false;
            m_lobby = null;
            m_updateTimer.Stop();
            m_background?.Cancel();
            if (m_tray != null)
            {
                m_tray.IsVisible = false;
                m_tray.Dispose();
                m_tray = null;
            }
            if (Application.Current.ApplicationLifetime is Avalonia.Controls.ApplicationLifetimes.IClassicDesktopStyleApplicationLifetime desktop)
                desktop.Shutdown();
        }

        void RefreshState()
        {
            GameVersion installed = m_folder.InstalledVersion;
            InstalledText.Text = installed != null ? Loc.T("{0} installed", installed.PatchName) : Loc.T("Not installed");

            if (m_state == LauncherState.Starting || m_state == LauncherState.Playing || m_state == LauncherState.Stopping || m_state == LauncherState.Installing)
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
                    SetState(LauncherState.NotInstalled, Loc.T("Ready to install"), Loc.T("the first install takes a few minutes"));
                return;
            }
            if (m_latest?.Version != null && (m_latest.Version.IsNewerThan(installed) || m_installer.ChangedPackages(m_latest).Count > 0))
            {
                string size = m_latest.DownloadSize > 0 ? $"{m_latest.DownloadSize / 1048576.0:0.0} MB · " : "";
                SetState(LauncherState.UpdateAvailable, Loc.T("{0} is ready", m_latest.Version.PatchName), size + Loc.T("your characters and unlocks stay"));
                return;
            }
            SetState(LauncherState.Ready, Loc.T("Ready to play"), "");
            ShowBackgroundProgress();
        }

        // A development checkout (play.bat's folder, and a server run from it) is built, not
        // installed: Play uses the client and server built there, on the world its server runs.
        // The launcher never installs, updates or builds over it.
        void ShowDevelopmentState()
        {
            if (!File.Exists(m_folder.GameExe) || !File.Exists(Path.Combine(m_folder.ServerRun, Platform.Exe("mangosd"))))
                SetState(LauncherState.Missing, Loc.T("Build the game first"), Loc.T("This folder is a source checkout: build the client and the server (see BUILDING.md)."));
            else
                SetState(LauncherState.Ready, Loc.T("Ready to play"), m_serverRunning ? Loc.T("on your server, {0}", ServerAddress) : Loc.T("from the source checkout"));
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
            TitleText.FontFamily = ClientFonts.Title;
            Tagline.FontFamily = ClientFonts.Body;
            RefreshState();
        }

        async void WowFolderItem_Click(object sender, RoutedEventArgs e) => await ChooseWowFolderAsync();

        bool IsInstalled()
        {
            if (m_folder.IsDevelopmentTree)
                return false;
            if (m_folder.InstalledVersion == null || !File.Exists(m_folder.GameExe) || !File.Exists(Path.Combine(m_folder.ServerRun, Platform.Exe("mangosd"))))
                return false;
            bool installedByLauncher = File.Exists(Path.Combine(m_folder.LauncherData, "install-steps.txt"));
            if (installedByLauncher && !m_installer.IsComplete)
                return false;
            // Wild Cards: monster paths (navmeshes) only make monsters walk around
            // obstacles; the world plays without them, so they never hold up Play
            // and are all built in the background (StartBackgroundBuild).
            return true;
        }

        void ShowProgress(bool visible) => Progress.Opacity = visible ? 1 : 0;

        void SetState(LauncherState state, string status, string detail)
        {
            m_state = state;
            StatusText.Text = status;
            StatusText.Foreground = Brush(state == LauncherState.Missing ? "Problem" : "Text");
            StatusDetail.Text = string.IsNullOrEmpty(detail) ? "" : detail;
            StatusDot.IsVisible = state == LauncherState.Ready || state == LauncherState.Playing;
            bool busy = state == LauncherState.Starting || state == LauncherState.Stopping || state == LauncherState.Installing;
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
                    PrimaryButton.Content = m_busyButton ?? (m_repairing ? Loc.T("Repairing…") : m_updating ? Loc.T("Updating…") : Loc.T("Installing…"));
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
                case LauncherState.Stopping:
                    PrimaryButton.Content = Loc.T("Closing…");
                    PrimaryButton.IsEnabled = false;
                    break;
                default:
                    PrimaryButton.Content = Loc.T("Play");
                    PrimaryButton.IsEnabled = true;
                    break;
            }
            AccountButton.IsEnabled = !busy && state != LauncherState.Playing;
        }

        void ShowProblem(string status, string detail)
        {
            LauncherLog.Write(m_folder, $"{status}: {detail}");
            StatusText.Text = status;
            StatusText.Foreground = Brush("Problem");
            StatusDetail.Text = detail;
            StatusDot.IsVisible = false;
            Progress.IsIndeterminate = false;
            Progress.Value = 0;
            ShowProgress(false);
        }

        async Task CheckForUpdatesAsync(bool userAsked)
        {
            try
            {
                m_latest = await m_updates.FetchAsync();
                if (await RefreshLauncherFirstAsync(m_latest))
                    return;
                m_updates.PublishLatestVersion(m_latest);
                ShowNotes(m_latest.Notes);
                RefreshState();
                if (userAsked && m_state == LauncherState.Ready)
                    StatusDetail.Text = Loc.T("up to date");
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

        void ShowNotes(List<ReleaseNote> notes)
        {
            if (notes == null || notes.Count == 0)
                notes = m_updates.LocalNotes();
            m_notes = notes.OrderByDescending(n => n.Version).ToList();
            m_notePage = 0;
            ShowNotePage();
        }

        void ShowNotePage()
        {
            NotesPanel.Children.Clear();
            NotesScroll.Offset = default;
            NotesPanel.Children.Add(new TextBlock
            {
                Text = Loc.T("PATCH NOTES"),
                FontSize = 11,
                FontWeight = FontWeight.Bold,
                Foreground = Brush("Accent"),
            });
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
                FontSize = 20,
                FontWeight = FontWeight.Bold,
                Foreground = Brush("Text"),
                Margin = new Thickness(0, 4, 0, 8),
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
            row.Children.Add(new TextBlock { Text = "•", Foreground = colour, FontSize = 13 });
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
                FontSize = 14,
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
            m_background?.Cancel();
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
                if (m_latest.NavGroups.Count > 0)
                {
                    ShowInstallCard(Installer.Steps.Length);
                    await GetInstallPathsAsync(m_latest, m_installCancel.Token);
                }
                m_updates.PublishLatestVersion(m_latest);
                m_state = LauncherState.Ready;
                ShowNotes(m_latest.Notes);
                RefreshState();
                StartBackgroundBuild();
            }
            catch (OperationCanceledException)
            {
                await m_server.StopAsync();
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                await m_server.StopAsync();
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
            m_background?.Cancel();
            m_installCancel = new CancellationTokenSource();
            m_updating = true;
            string title = Loc.T("Updating to {0}", manifest.Version.PatchName);
            string explanation = Loc.T("Your characters and unlocks are backed up first and stay as they are. You can close the launcher and come back; it carries on where it stopped.");
            SetState(LauncherState.Installing, Loc.T("Getting ready"), "");
            ShowStepsCard(Loc.T("UPDATE"), title, explanation, Installer.UpdateSteps, 0);
            IProgress<InstallProgress> progress = new Progress<InstallProgress>(p =>
            {
                if (m_state != LauncherState.Installing)
                    return;
                ShowStepsCard(Loc.T("UPDATE"), title, explanation, Installer.UpdateSteps, Array.IndexOf(Installer.UpdateSteps, p.Step));
                ShowStepProgress(p);
            });
            try
            {
                bool launcherChanged = await m_installer.UpdateAsync(manifest, progress, m_installCancel.Token);
                await GetInstallPathsAsync(manifest, m_installCancel.Token);
                m_updates.PublishLatestVersion(manifest);
                if (launcherChanged)
                {
                    RestartLauncher();
                    return;
                }
                m_updating = false;
                m_state = LauncherState.Ready;
                ShowNotes(manifest.Notes);
                RefreshState();
                StatusDetail.Text = Loc.T("updated to {0}", manifest.Version.PatchName);
                StartBackgroundBuild();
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
            m_background?.Cancel();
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
                await m_server.StopAsync();
                Manifest manifest = await LatestManifestAsync();
                await m_installer.RepairAsync(manifest, thorough, progress, m_installCancel.Token);
                await m_server.StopAsync();
                await GetInstallPathsAsync(manifest, m_installCancel.Token);
                m_updates.PublishLatestVersion(manifest);
                m_repairing = false;
                m_state = LauncherState.Ready;
                ShowNotes(manifest.Notes);
                RefreshState();
                if (m_state == LauncherState.Ready)
                    StatusDetail.Text = Loc.T("the game is repaired");
                StartBackgroundBuild();
            }
            catch (OperationCanceledException)
            {
                m_repairing = false;
                await m_server.StopAsync();
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                m_repairing = false;
                await m_server.StopAsync();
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
            Shutdown();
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
                    Text = (done ? "✓  " : now ? "▸  " : "·  ") + Loc.T(steps[i]),
                    FontSize = 12.5,
                    FontWeight = now ? FontWeight.SemiBold : FontWeight.Normal,
                    Foreground = Brush(now ? "Text" : "Muted"),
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
            bool paths = current >= Installer.Steps.Length;
            NotesPanel.Children.Add(CardTitle(paths ? Loc.T("Teaching monsters to find their way") : Loc.T("Setting up Wild Cards of Azeroth")));
            IBrush text = Brush("Text");
            if (paths)
            {
                NotesPanel.Children.Add(Paragraph(Loc.T("Every zone gets a map of where creatures can walk, climb and fit, so monsters chase you around trees, up ramps and through doorways instead of running into walls."), text));
                if (m_latest != null && m_latest.NavGroups.All(g => g.Download != null))
                {
                    NotesPanel.Children.Add(Paragraph(Loc.T("They come ready-made, a {0} MB download for every zone.", m_latest.NavGroups.Sum(g => g.Download.Size) / 1048576), text));
                }
                else
                {
                    NotesPanel.Children.Add(Paragraph(Loc.T("It's worked out from your own game files, one 533-yard square at a time. Westfall, The Barrens and Duskwood come first; the harder zones finish in the background while you play."), text));
                    NotesPanel.Children.Add(Paragraph(Loc.T("This is heavy work and only happens once. Your processor can sit at 100% and your fans may spin up until it's done. To use fewer cores, open the ••• menu next to Play and choose Monster path build speed."), text));
                }
            }
            else
            {
                NotesPanel.Children.Add(Paragraph(Loc.T("The launcher builds everything from your own World of Warcraft files. You can close it and come back; it carries on where it stopped."), text));
                NotesPanel.Children.Add(Paragraph(Loc.T("Afterwards it works out monster paths in the background while you play, so monsters walk around walls and trees. You can play right away; turn it off in the ••• menu next to Play."), text));
            }
            AddChecklist(Installer.Steps, current);
        }

        void ShowStepsCard(string kicker, string title, string explanation, string[] steps, int current)
        {
            NotesPanel.Children.Clear();
            NotesPager.IsVisible = false;
            NotesPanel.Children.Add(Kicker(kicker));
            NotesPanel.Children.Add(CardTitle(title));
            NotesPanel.Children.Add(Paragraph(explanation, Brush("Text")));
            AddChecklist(steps, current);
        }

        async Task AskBuildSpeedOnceAsync()
        {
            if (!m_settings.BuildSpeedChosen)
                await BuildSpeedWindow.AskAsync(this, m_settings);
        }

        async Task GetInstallPathsAsync(Manifest manifest, CancellationToken cancel)
        {
            List<NavGroup> downloads = manifest.NavGroups.Where(g => g.Download != null && !m_nav.IsGroupBuilt(g)).ToList();
            long total = downloads.Sum(g => g.Download.Size);
            long finished = 0;
            foreach (NavGroup group in downloads)
            {
                StatusText.Text = Loc.T("Downloading monster paths");
                long before = finished;
                try
                {
                    await DownloadPathsAsync(group, new Progress<long>(bytes =>
                    {
                        if (m_state == LauncherState.Installing)
                            ShowPathDownloadProgress(before + bytes, total);
                    }), cancel);
                }
                catch (Exception e) when (IsDownloadProblem(e))
                {
                }
                finished += group.Download.Size;
            }
            // Wild Cards: nothing is built here; StartBackgroundBuild builds every
            // group once the game is installed.
            NavGroup first = manifest.NavGroups.FirstOrDefault();
            if (first == null || first.Download == null || m_nav.IsGroupBuilt(first))
                return;
            await AskBuildSpeedOnceAsync();
            StatusText.Text = first.Download != null
                ? Loc.T("The download didn't work, so the launcher builds the monster paths for {0}", first.Name)
                : Loc.T("Building monster paths: {0}", first.Name);
            UseInstallBuildSpeed();
            await m_nav.BuildGroupAsync(first, new Progress<NavProgress>(n =>
            {
                if (m_state == LauncherState.Installing)
                    ShowInstallBuildProgress(n);
            }), cancel);
        }

        async Task DownloadPathsAsync(NavGroup group, IProgress<long> progress, CancellationToken cancel)
        {
            string zip = await m_installer.FetchAsync(group.Download.Url, group.Download.Sha256, progress.Report, cancel);
            await Task.Run(() => m_nav.InstallDownloaded(group, zip), cancel);
            File.Delete(zip);
        }

        static bool IsDownloadProblem(Exception e) => e is InvalidOperationException || e is InvalidDataException || e is IOException || e is UnauthorizedAccessException;

        void ShowPathDownloadProgress(long bytes, long total)
        {
            Progress.IsIndeterminate = false;
            Progress.Value = total > 0 ? (double)bytes / total : 0;
            StatusDetail.Text = Loc.T("{0:0.0} of {1:0.0} MB", bytes / 1048576.0, total / 1048576.0);
        }

        void UseInstallBuildSpeed()
        {
            m_nav.Priority = ProcessPriorityClass.BelowNormal;
            m_nav.Workers = () => LauncherSettings.Workers(m_settings.InstallCores);
            m_nav.Paused = () => false;
        }

        void ShowInstallBuildProgress(NavProgress n)
        {
            Progress.IsIndeterminate = false;
            Progress.Value = n.Total > 0 ? (double)n.Done / n.Total : 0;
            StatusDetail.Text = Loc.T("{0} of {1} areas on {2}. High CPU use is expected and only happens once.", n.Done, n.Total, CoresText(m_settings.InstallCores));
        }

        static string CoresText(CoreShare share)
        {
            int cores = LauncherSettings.Workers(share);
            return cores == 1 ? Loc.T("1 core") : Loc.T("{0} cores", cores);
        }

        async void StartBackgroundBuild()
        {
            if (m_latest == null || !IsInstalled() || (m_background != null && !m_background.IsCancellationRequested))
                return;
            List<NavGroup> pending = m_latest.NavGroups.Where(g => !m_nav.IsGroupBuilt(g)).ToList();
            if (pending.Count == 0)
                return;
            m_background = new CancellationTokenSource();
            CancellationToken cancel = m_background.Token;
            if (IsVisible && pending.Any(g => g.Download == null))
                await AskBuildSpeedOnceAsync();
            m_nav.Priority = ProcessPriorityClass.BelowNormal;
            m_nav.Workers = () => LauncherSettings.Workers(m_settings.BackgroundCores);
            m_nav.Paused = () => !m_settings.BuildWhilePlaying && m_game.IsRunning;
            IProgress<NavProgress> progress = new Progress<NavProgress>(n =>
            {
                m_backgroundProgress = n;
                ShowBackgroundProgress();
            });
            _ = Task.Run(async () =>
            {
                try
                {
                    foreach (NavGroup group in pending)
                        await GetBackgroundPathsAsync(group, progress, cancel);
                }
                catch (OperationCanceledException)
                {
                }
                catch (InvalidOperationException)
                {
                }
                Dispatcher.UIThread.Post(() =>
                {
                    m_backgroundProgress = null;
                    ShowBackgroundProgress();
                });
            });
        }

        async Task GetBackgroundPathsAsync(NavGroup group, IProgress<NavProgress> progress, CancellationToken cancel)
        {
            if (group.Download != null)
            {
                int total = (int)Math.Max(1, group.Download.Size / 1048576);
                try
                {
                    await DownloadPathsAsync(group, new Progress<long>(bytes => progress.Report(new NavProgress
                    {
                        Group = group.Name,
                        Done = (int)Math.Min(total - 1, bytes / 1048576),
                        Total = total,
                        Downloading = true,
                    })), cancel);
                    return;
                }
                catch (Exception e) when (IsDownloadProblem(e))
                {
                }
            }
            await m_nav.BuildGroupAsync(group, progress, cancel);
        }

        void ShowBackgroundProgress()
        {
            if (m_state != LauncherState.Ready && m_state != LauncherState.Playing)
                return;
            NavProgress n = m_backgroundProgress;
            if (n == null || n.Done >= n.Total)
            {
                if (m_state == LauncherState.Ready)
                {
                    StatusDetail.Text = "";
                    Progress.Value = 0;
                    ShowProgress(false);
                }
                return;
            }
            StatusDetail.Text = n.Downloading
                ? Loc.T("{0}: downloading monster paths in the background, {1} of {2} MB", n.Group, n.Done, n.Total)
                : Loc.T("{0}: building monster paths in the background, {1} of {2} areas on {3}", n.Group, n.Done, n.Total, CoresText(m_settings.BackgroundCores));
            Progress.IsIndeterminate = false;
            Progress.Value = (double)n.Done / n.Total;
            ShowProgress(true);
        }

        async Task PlayAsync()
        {
            SetState(LauncherState.Starting, Loc.T("Starting"), "");
            Progress<string> progress = new Progress<string>(step => StatusDetail.Text = step);
            try
            {
                await RepairBeforePlayAsync();
                m_game.Prepare(m_accounts.Selected);
                await StartServerAsync(progress);
                await m_accountSync.PrepareAsync(m_accounts);
                StatusDetail.Text = Loc.T("Starting the game");
                await m_game.StartAsync(CancellationToken.None);
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                if (!m_serverRunning)
                    await m_server.StopAsync();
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
            SetState(LauncherState.Starting, Loc.T("Starting"), "");
        }

        async Task StartServerAsync(IProgress<string> progress)
        {
            try
            {
                await m_server.StartAsync(progress, CancellationToken.None);
            }
            catch (WorldDatabaseException) when (!m_folder.IsDevelopmentTree)
            {
                StatusText.Text = Loc.T("Reloading the world");
                StatusDetail.Text = Loc.T("the world database didn't match the server (about a minute)");
                ShowRepairCard(Installer.RepairSteps.Length - 1, QuickRepairText);
                await m_installer.ReloadWorldAsync(new Progress<InstallProgress>(_ => { }), CancellationToken.None);
                ShowNotes(m_latest?.Notes);
                SetState(LauncherState.Starting, Loc.T("Starting"), "");
                await m_server.StartAsync(progress, CancellationToken.None);
            }
        }

        // The game closed: stop hosting (friends in your world are sent home, the
        // router port closes) and forget a friend's world we had joined.
        async Task LeaveCoopGamesAsync()
        {
            if (m_lobby == null)
                return;
            try
            {
                if (!m_lobby.Host.ServerMode)
                    await m_lobby.Host.CloseAsync().WaitAsync(TimeSpan.FromSeconds(10));
                m_lobby.Join.Leave();
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                LauncherLog.Write(m_folder, "Lobby: closing on game exit failed: " + e.Message);
            }
        }

        async Task WatchRunningGameAsync()
        {
            SetState(LauncherState.Playing, Loc.T("Playing"), m_serverRunning
                ? Loc.T("your server keeps running when you close the game")
                : Loc.T("the game's server stops when you close the game"));
            if (m_settings.KeepInTray)
                TuckAway();
            bool hungBeforeWindow;
            using (CancellationTokenSource playing = new CancellationTokenSource())
            {
                Task boardRefresh = RefreshBoardWhilePlayingAsync(playing.Token);
                Task<bool> windowWatch = SwitchToDirectX12WhenNoWindowAsync();
                await m_game.WaitForAllToCloseAsync(CancellationToken.None);
                playing.Cancel();
                await boardRefresh;
                hungBeforeWindow = await windowWatch;
            }
            ShowFromTray();
            SetState(LauncherState.Stopping, Loc.T("Closing"), m_serverRunning ? Loc.T("your server keeps running") : Loc.T("saving and stopping the game's server"));
            await LeaveCoopGamesAsync();
            await CountCharactersAsync();
            try
            {
                if (!m_serverRunning)
                    await m_server.StopAsync();
            }
            catch (Exception error) when (error is ObjectDisposedException || error is IOException || error is System.ComponentModel.Win32Exception)
            {
                LauncherLog.Write(m_folder, "Stopping the server: " + error.Message);
            }
            finally
            {
                m_state = LauncherState.Ready;
                RefreshState();
            }
            if (hungBeforeWindow)
            {
                await PlayAsync();
                return;
            }
            await SwitchToDirectX12AfterDriverCrashAsync();
            await ShareRunsAsync();
            await OfferCrashReportAsync();
        }

        async Task RefreshBoardWhilePlayingAsync(CancellationToken stop)
        {
            while (true)
            {
                try
                {
                    await Task.Delay(BoardRefreshInterval, stop);
                }
                catch (OperationCanceledException)
                {
                    return;
                }
                try
                {
                    long offset = m_settings.RunLogOffset;
                    m_settings.RunLogOffset = await Task.Run(() => RunRecords.Collect(m_folder, m_settings, offset));
                    m_settings.Save();
                    await RunUpload.SendRunsAsync(m_folder);
                    await DownloadLeaderboardAsync();
                }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || Web.IsProblem(e))
                {
                    LauncherLog.Write(m_folder, "Run data: " + e.Message);
                }
            }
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
            Directory.CreateDirectory(m_folder.ServerLogs);
            Platform.OpenFolder(m_folder.ServerLogs);
        }

        async void ReportBug_Click(object sender, RoutedEventArgs e)
        {
            if (RunUpload.IsConfigured && await Dialog.AskAsync(this, Loc.T("Send your logs to the developer with this bug report?\n\nThey hold the game's server and client logs, your character names and your game settings. You'll get a reference to put in your report.")))
            {
                await SendLogsAsync();
                return;
            }
            if (SaveLogs())
                Platform.OpenUrl(NewIssueUrl);
        }

        async Task SendLogsAsync()
        {
            string zip = null;
            try
            {
                zip = LogBundle.Save(m_folder);
                string reference = await RunUpload.SendReportAsync(zip);
                await Dialog.TellAsync(this, Loc.T("Your logs were sent. Reference: {0}\n\nPut this reference in your bug report on GitHub or Discord.", reference));
                Platform.OpenUrl(NewIssueUrl);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || Web.IsProblem(e))
            {
                ShowProblem(Loc.T("The logs couldn't be sent"), zip == null ? e.Message : Loc.T("They were saved on your desktop instead. Attach that file to your bug report."));
                if (zip != null)
                    Platform.ShowFile(zip);
            }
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

        void Discord_Click(object sender, RoutedEventArgs e) => Platform.OpenUrl(DiscordUrl);

        void Coffee_Click(object sender, RoutedEventArgs e) => Platform.OpenUrl(CoffeeUrl);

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
                ShowServerState();
            }
            if (m_state != LauncherState.Installing)
                ShowNotePage();
            RefreshState();
        }

        void MoreButton_Click(object sender, RoutedEventArgs e) => ToggleMenu(OptionsMenu, MoreButton, null);

        void OptionsMenu_Opened(object sender, RoutedEventArgs e)
        {
            ShowServerMenuItems();
            TrayItem.IsVisible = Platform.HasTray;
            TrayItem.IsChecked = m_settings.KeepInTray;
            BuildItem.IsChecked = m_settings.BuildWhilePlaying;
            RunDataItem.IsChecked = m_settings.SendRunData;
            CrashReportItem.IsChecked = m_settings.AskToSendCrashes;
            bool idle = m_state == LauncherState.Ready || m_state == LauncherState.UpdateAvailable || (m_state == LauncherState.NotInstalled && m_installer.IsComplete);
            BackupItem.IsEnabled = idle && m_server.DatabaseExists;
            RestoreItem.IsEnabled = idle && m_server.DatabaseExists;
            DateTime? last = m_saves.LastBackupTime;
            ToolTip.SetTip(RestoreItem, last == null ? Loc.T("Puts back the save data from a backup file.") : Loc.T("Puts back the save data from a backup file. Last backup: {0}.", last.Value.ToString(Loc.T("d MMMM, HH:mm"), CultureInfo.InvariantCulture)));
            RepairItem.IsVisible = !m_folder.IsDevelopmentTree;
            RepairItem.IsEnabled = m_state == LauncherState.Ready || m_state == LauncherState.UpdateAvailable || (m_state == LauncherState.NotInstalled && m_installer.IsComplete);
        }

        async void RepairItem_Click(object sender, RoutedEventArgs e)
        {
            string question = Loc.T("Repair checks every game file, downloads the ones that are missing or damaged and reloads the world. It takes a minute or two. Your characters and unlocks are backed up first and stay as they are.\n\nRepair the game now?");
            if (await Dialog.AskAsync(this, question))
                await RepairAsync(true);
        }

        void BuildItem_Click(object sender, RoutedEventArgs e)
        {
            m_settings.BuildWhilePlaying = BuildItem.IsChecked;
            m_settings.Save();
        }

        async void BuildSpeedItem_Click(object sender, RoutedEventArgs e) => await BuildSpeedWindow.AskAsync(this, m_settings);

        void TrayItem_Click(object sender, RoutedEventArgs e)
        {
            m_settings.KeepInTray = TrayItem.IsChecked;
            m_settings.Save();
        }

        void RunDataItem_Click(object sender, RoutedEventArgs e)
        {
            m_settings.SendRunData = RunDataItem.IsChecked;
            m_settings.RunDataAsked = true;
            if (!m_settings.SendRunData)
                m_settings.ShowOnLeaderboard = false;
            m_settings.Save();
        }

        void CrashReportItem_Click(object sender, RoutedEventArgs e)
        {
            m_settings.AskToSendCrashes = CrashReportItem.IsChecked;
            m_settings.Save();
        }

        static readonly string[] BadgeColours = { "#F0C060", "#7CCF5A", "#8FB8F0", "#E58FB4", "#C79BF2", "#F29A6B" };

        IBrush BadgeBrush(Account account)
        {
            int index = Math.Max(0, m_accounts.All.ToList().IndexOf(account));
            return new SolidColorBrush(Color.Parse(BadgeColours[index % BadgeColours.Length]));
        }

        void ShowAccount()
        {
            Account account = m_accounts.Selected;
            AccountName.Text = account.Name;
            AccountInitial.Text = account.Initial;
            AccountBadge.Background = BadgeBrush(account);
        }

        void AccountButton_Click(object sender, RoutedEventArgs e) => ToggleMenu(AccountMenu, AccountButton, FillAccountMenu);

        void FillAccountMenu()
        {
            List<Control> items = new List<Control>
            {
                new MenuItem { Header = new TextBlock { Text = Loc.T("PLAY AS"), FontSize = 11, FontWeight = FontWeight.Bold, Foreground = Brush("Accent") }, IsHitTestVisible = false },
            };
            items.AddRange(m_accounts.All.Select(AccountItem));
            items.Add(new Separator());
            items.Add(MenuAction(Loc.T("Add an account…"), AddAccountAsync));
            items.Add(MenuAction(Loc.T("Rename {0}…", m_accounts.Selected.Name), RenameAccountAsync));
            MenuItem delete = MenuAction(Loc.T("Delete {0}…", m_accounts.Selected.Name), DeleteAccountAsync);
            delete.IsEnabled = m_accounts.All.Count > 1;
            items.Add(delete);
            AccountMenu.ItemsSource = items;
        }

        MenuItem AccountItem(Account account)
        {
            string detail = account.Characters < 0 ? null : account.Characters == 0 ? Loc.T("no characters yet") : account.Characters == 1 ? Loc.T("1 character") : Loc.T("{0} characters", account.Characters);
            Border badge = new Border
            {
                Width = 20,
                Height = 20,
                CornerRadius = new CornerRadius(10),
                Background = BadgeBrush(account),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = account.Initial,
                    FontSize = 10,
                    FontWeight = FontWeight.Bold,
                    Foreground = new SolidColorBrush(Color.Parse("#1A0F0D")),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                },
            };
            StackPanel text = new StackPanel
            {
                Children =
                {
                    new TextBlock { Text = account.Name, FontSize = 13 },
                    new TextBlock { Text = detail, FontSize = 11, Foreground = Brush("Muted"), IsVisible = detail != null },
                },
            };
            MenuItem item = new MenuItem
            {
                Header = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 9, Children = { badge, text } },
                ToggleType = MenuItemToggleType.Radio,
                IsChecked = account == m_accounts.Selected,
            };
            item.Click += (sender, e) =>
            {
                m_accounts.Select(account);
                ShowAccount();
            };
            return item;
        }

        static MenuItem MenuAction(string header, Func<Task> action)
        {
            MenuItem item = new MenuItem { Header = header };
            item.Click += async (sender, e) => await action();
            return item;
        }

        async Task<string> AskAccountNameAsync(string question, string initial, string confirm, Account renaming)
        {
            while (true)
            {
                string answer = await Dialog.AskTextAsync(this, question, initial, confirm, 20);
                if (answer == null)
                    return null;
                string name = Accounts.CleanName(answer);
                if (name.Length > 0 && !m_accounts.NameTaken(name, renaming))
                    return name;
                await Dialog.TellAsync(this, name.Length == 0 ? Loc.T("Give the account a name.") : Loc.T("There is already an account called {0}.", name));
                initial = name;
            }
        }

        async Task AddAccountAsync()
        {
            string name = await AskAccountNameAsync(Loc.T("Name the new account. It starts with no characters, gold or unlocks."), "", Loc.T("Add"), null);
            if (name == null)
                return;
            m_accounts.Add(name);
            ShowAccount();
        }

        async Task RenameAccountAsync()
        {
            Account account = m_accounts.Selected;
            string name = await AskAccountNameAsync(Loc.T("Rename this account. Only its name in the launcher changes."), account.Name, Loc.T("Rename"), account);
            if (name == null)
                return;
            m_accounts.Rename(account, name);
            ShowAccount();
        }

        async Task DeleteAccountAsync()
        {
            Account account = m_accounts.Selected;
            string question = Loc.T("Delete the account {0}?\n\nIts characters, gold and unlocks are deleted the next time you press Play. Back up your save data first if you might want them back.", account.Name);
            if (!await Dialog.ConfirmAsync(this, question, Loc.T("Delete")))
                return;
            m_accounts.Delete(account);
            ShowAccount();
        }

        async Task CountCharactersAsync()
        {
            try
            {
                await m_accountSync.CountCharactersAsync(m_accounts);
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                LauncherLog.Write(m_folder, "The character counts couldn't be read: " + e.Message);
            }
        }

        async void BackupItem_Click(object sender, RoutedEventArgs e)
        {
            string zip = await RunSaveTaskAsync(Loc.T("Backing up…"), Loc.T("Backing up your save data"), Loc.T("The backup couldn't be saved"),
                () => m_saves.BackUpAsync("", CancellationToken.None));
            if (zip == null)
                return;
            StatusDetail.Text = Loc.T("saved {0}", Path.GetFileName(zip));
            Platform.ShowFile(zip);
        }

        async void RestoreItem_Click(object sender, RoutedEventArgs e)
        {
            string zip = await PickBackupAsync();
            if (zip == null)
                return;
            string question = Loc.T("Restore {0}?\n\nEvery account's characters, gold, unlocks and settings go back to how they were in that backup. The launcher backs up how things are now first.", Path.GetFileName(zip));
            if (!await Dialog.ConfirmAsync(this, question, Loc.T("Restore")))
                return;
            string restored = await RunSaveTaskAsync(Loc.T("Restoring…"), Loc.T("Restoring your save data"), Loc.T("The backup couldn't be restored"), async () =>
            {
                await m_saves.RestoreAsync(zip, CancellationToken.None);
                return zip;
            });
            if (restored == null)
                return;
            m_accounts = Accounts.Load(m_folder);
            ShowAccount();
            StatusDetail.Text = Loc.T("restored {0}", Path.GetFileName(zip));
        }

        async Task<string> PickBackupAsync()
        {
            Directory.CreateDirectory(m_saves.Folder);
            IReadOnlyList<IStorageFile> files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
            {
                Title = Loc.T("Choose a save backup"),
                AllowMultiple = false,
                SuggestedStartLocation = await StorageProvider.TryGetFolderFromPathAsync(m_saves.Folder),
                FileTypeFilter = new[] { new FilePickerFileType(Loc.T("Save backups")) { Patterns = new[] { "*.zip" } } },
            });
            return files.Count > 0 ? files[0].TryGetLocalPath() : null;
        }

        async Task<string> RunSaveTaskAsync(string button, string status, string problem, Func<Task<string>> work)
        {
            m_busyButton = button;
            SetState(LauncherState.Installing, status, "");
            string result = null;
            string failure = null;
            try
            {
                result = await work();
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                failure = e.Message;
            }
            await m_server.StopAsync();
            m_busyButton = null;
            m_state = LauncherState.Ready;
            RefreshState();
            if (failure != null)
                ShowProblem(problem, failure);
            return result;
        }
    }
}

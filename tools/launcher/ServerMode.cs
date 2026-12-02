using System;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using Avalonia.Controls;
using Avalonia.Interactivity;
using Avalonia.Threading;
using WildCards.Agent;

namespace HordesOfAzeroth.Launcher
{
    // Server mode: this PC runs the world as a server at a web address (a
    // Cloudflare Tunnel set up by tools\setup-server.ps1). The world, its
    // website and the tunnel run from the tray, from Windows sign-in if you like,
    // and keep running when you close the game. Friends sign up on the website
    // and join with the address; you let them in on the admin page.
    public partial class MainWindow
    {
        static readonly TimeSpan ServerWatchInterval = TimeSpan.FromSeconds(30);
        const string StartupValue = "WildCardsOfAzerothServer";

        readonly DispatcherTimer m_serverWatch = new DispatcherTimer();
        bool m_serverRunning;
        bool m_serverBusy;
        NativeMenuItem m_trayServerStatus;
        NativeMenuItem m_trayServerToggle;
        NativeMenuItem m_trayAdmin;
        NativeMenuItem m_traySite;
        NativeMenuItem m_trayStartup;

        AgentOptions TunnelOptions => new AgentOptions { Root = m_folder.Root };

        // A development checkout run with --server: the launcher starts as the
        // server's tray icon and skips the update checks and background builds
        // (the checkout is built, not installed). Its window, from the tray or the
        // desktop icon, plays on that server (ShowDevelopmentState).
        bool ServerOnly => Program.StartedForServer && m_folder.IsDevelopmentTree;

        // Another launcher was started while this one runs (it exits): a plain start
        // opens this window; --server (the desktop icon) starts the server if it's
        // stopped, else opens this window.
        async void OnLaunchRequested(bool startServer)
        {
            if (startServer && !m_serverRunning && !m_serverBusy && ServerSetUp)
            {
                await StartServerModeAsync(true);
                return;
            }
            ShowFromTray();
        }

        bool CanRunServer =>
            m_state == LauncherState.Ready || m_state == LauncherState.UpdateAvailable || m_state == LauncherState.Playing
            || (m_folder.IsDevelopmentTree && System.IO.File.Exists(System.IO.Path.Combine(m_folder.ServerRun, Platform.Exe("mangosd"))));

        bool ServerSetUp => m_lobby != null && LobbyCloudflared.IsSetUp(TunnelOptions);

        string ServerAddress => LobbyCloudflared.ConfiguredAddress(TunnelOptions) ?? "";

        void AddServerTrayItems(NativeMenu menu)
        {
            if (!ServerSetUp)
                return;
            m_trayServerStatus = new NativeMenuItem(Loc.T("Server: stopped")) { IsEnabled = false };
            m_trayAdmin = new NativeMenuItem(Loc.T("Open admin page"));
            m_trayAdmin.Click += (s, e) => OpenAdminPage();
            m_traySite = new NativeMenuItem(Loc.T("Open the website"));
            m_traySite.Click += (s, e) => OpenUrl("https://" + ServerAddress);
            m_trayServerToggle = new NativeMenuItem(Loc.T("Start the server"));
            m_trayServerToggle.Click += async (s, e) =>
            {
                if (m_serverRunning)
                    await AskToStopServerAsync();
                else
                    await StartServerModeAsync(true);
            };
            m_trayStartup = new NativeMenuItem(Loc.T("Start the server when I sign in to Windows"))
            {
                ToggleType = NativeMenuItemToggleType.CheckBox,
                IsChecked = m_settings.ServerAtStartup,
                IsVisible = OperatingSystem.IsWindows(),
            };
            m_trayStartup.Click += (s, e) =>
            {
                m_settings.ServerAtStartup = !m_settings.ServerAtStartup;
                m_settings.Save();
                SetStartAtSignIn(m_settings.ServerAtStartup);
                m_trayStartup.IsChecked = m_settings.ServerAtStartup;
            };
            menu.Items.Add(m_trayServerStatus);
            menu.Items.Add(m_trayAdmin);
            menu.Items.Add(m_traySite);
            menu.Items.Add(m_trayServerToggle);
            menu.Items.Add(m_trayStartup);
            menu.Items.Add(new NativeMenuItemSeparator());
            ShowServerState();
        }

        void ShowServerState()
        {
            if (m_trayServerStatus == null)
                return;
            int online = m_lobby?.Host.ConnectedCount ?? 0;
            int waiting = m_lobby?.Server?.PendingCount ?? 0;
            string tunnel = m_lobby?.Tunnel == null ? "" : m_lobby.Tunnel.Connected ? "" : Loc.T(" (connecting to Cloudflare)");
            m_trayServerStatus.Header = m_serverRunning
                ? Loc.T("Server: {0}, {1} online", ServerAddress, online) + tunnel + (waiting > 0 ? Loc.T(", {0} waiting to get in", waiting) : "")
                : Loc.T("Server: stopped");
            m_trayServerToggle.Header = m_serverRunning ? Loc.T("Stop the server") : Loc.T("Start the server");
            m_trayAdmin.IsEnabled = m_serverRunning;
            m_traySite.IsEnabled = m_serverRunning;
            if (m_tray != null)
                m_tray.ToolTipText = m_serverRunning ? Loc.T("Wild Cards server: {0} online", online) : Loc.T("Wild Cards of Azeroth");
        }

        // Starts the world, the website and the tunnel. Quietly retried by the
        // watch timer if the world isn't installed or busy yet.
        async Task StartServerModeAsync(bool tell)
        {
            if (m_serverRunning || m_serverBusy || !ServerSetUp)
                return;
            if (!CanRunServer)
            {
                if (tell)
                    await Dialog.TellAsync(this, Loc.T("The server can start once the game is installed and up to date."));
                return;
            }
            m_serverBusy = true;
            try
            {
                LauncherLog.Write(m_folder, "Server mode: starting " + ServerAddress);
                // The quick check Play makes first: an update run by an older launcher can leave the
                // database without what this version needs (0.5.0's class realm characters, say).
                if (m_latest != null && !m_game.IsRunning)
                    await m_installer.RepairAsync(m_latest, false, new Progress<InstallProgress>(_ => { }), CancellationToken.None);
                await StartServerAsync(new Progress<string>(_ => { }));
                await m_lobby.StartServerAsync(ServerAddress);
                m_serverRunning = true;
                m_serverWatch.Start();
                LauncherLog.Write(m_folder, "Server mode: running");
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                LauncherLog.Write(m_folder, "Server mode: couldn't start: " + e.Message);
                if (!m_game.IsRunning)
                    await m_server.StopAsync();
                if (tell)
                {
                    ShowFromTray();
                    ShowProblem(Loc.T("The server couldn't start"), e.Message);
                }
            }
            finally
            {
                m_serverBusy = false;
                ShowServerState();
                RefreshState();
            }
        }

        async Task StopServerModeAsync()
        {
            if (!m_serverRunning)
                return;
            m_serverBusy = true;
            m_serverWatch.Stop();
            try
            {
                await m_lobby.StopServerAsync();
                if (!m_game.IsRunning)
                    await m_server.StopAsync();
                LauncherLog.Write(m_folder, "Server mode: stopped");
            }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                LauncherLog.Write(m_folder, "Server mode: stopping: " + e.Message);
            }
            finally
            {
                m_serverRunning = false;
                m_serverBusy = false;
                ShowServerState();
                RefreshState();
            }
        }

        async Task AskToStopServerAsync()
        {
            int online = m_lobby?.Host.ConnectedCount ?? 0;
            ShowFromTray();
            string question = online > 0
                ? Loc.T("Stop the server? {0} friends are playing on it and will be sent home.", online)
                : Loc.T("Stop the server? Friends can't join until you start it again.");
            if (await Dialog.AskAsync(this, question))
                await StopServerModeAsync();
        }

        // Every 30 seconds: start the world again if it stopped (a crash), and
        // keep the tray's count up to date.
        async void ServerWatchTick(object sender, EventArgs e)
        {
            ShowServerState();
            if (!m_serverRunning || m_serverBusy)
                return;
            if (!CanRunServer || m_server.IsRunning)
                return;
            m_serverBusy = true;
            try
            {
                LauncherLog.Write(m_folder, "Server mode: the world stopped; starting it again");
                await StartServerAsync(new Progress<string>(_ => { }));
            }
            catch (Exception error) when (!(error is OutOfMemoryException))
            {
                LauncherLog.Write(m_folder, "Server mode: couldn't start the world again: " + error.Message);
            }
            finally
            {
                m_serverBusy = false;
            }
        }

        void SetUpServerMode()
        {
            m_serverWatch.Interval = ServerWatchInterval;
            m_serverWatch.Tick += ServerWatchTick;
        }

        void OpenAdminPage()
        {
            if (m_lobby?.Server == null)
                return;
            OpenUrl(m_lobby.Server.NewAdminLink());
        }

        // In a development checkout the launcher's lobby uses play.bat's secret
        // (server\run\lobby\agent-secret.txt), so a game it starts talks to the
        // tray's lobby.
        string DevelopmentSecret()
        {
            if (!m_folder.IsDevelopmentTree)
                return null;
            try
            {
                string path = System.IO.Path.Combine(m_folder.ServerRun, "lobby", "agent-secret.txt");
                string secret = System.IO.File.Exists(path) ? System.IO.File.ReadAllText(path).Trim() : "";
                if (secret.Length == 32 && System.Linq.Enumerable.All(secret, Uri.IsHexDigit))
                    return secret;
                secret = LobbyService.NewSecret();
                System.IO.Directory.CreateDirectory(System.IO.Path.GetDirectoryName(path));
                System.IO.File.WriteAllText(path, secret);
                return secret;
            }
            catch (Exception)
            {
                return null;
            }
        }

        static void OpenUrl(string url)
        {
            try
            {
                Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
            }
            catch (Exception)
            {
            }
        }

        // ---- The … menu ------------------------------------------------------------------

        void ShowServerMenuItems()
        {
            bool setUp = ServerSetUp;
            ServerItem.IsVisible = setUp;
            StartupItem.IsVisible = setUp && OperatingSystem.IsWindows();
            AdminItem.IsVisible = setUp;
            if (!setUp)
                return;
            ServerItem.Header = Loc.T("Run my world as a server ({0})", ServerAddress);
            ServerItem.IsChecked = m_settings.ServerMode || m_serverRunning;
            StartupItem.IsChecked = m_settings.ServerAtStartup;
            if (m_trayStartup != null)
                m_trayStartup.IsChecked = m_settings.ServerAtStartup;
            AdminItem.IsEnabled = m_serverRunning;
        }

        async void ServerItem_Click(object sender, RoutedEventArgs e)
        {
            m_settings.ServerMode = ServerItem.IsChecked;
            m_settings.Save();
            if (m_settings.ServerMode)
                await StartServerModeAsync(true);
            else
                await StopServerModeAsync();
        }

        void StartupItem_Click(object sender, RoutedEventArgs e)
        {
            m_settings.ServerAtStartup = StartupItem.IsChecked;
            m_settings.Save();
            SetStartAtSignIn(m_settings.ServerAtStartup);
            if (m_trayStartup != null)
                m_trayStartup.IsChecked = m_settings.ServerAtStartup;
        }

        void AdminItem_Click(object sender, RoutedEventArgs e) => OpenAdminPage();

        // The launcher starts in the tray (with --server) when you sign in to Windows.
        void SetStartAtSignIn(bool on)
        {
            if (!OperatingSystem.IsWindows())
                return;
            try
            {
                using Microsoft.Win32.RegistryKey run = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true);
                if (run == null)
                    return;
                if (on && Environment.ProcessPath != null)
                    run.SetValue(StartupValue, $"\"{Environment.ProcessPath}\" --server");
                else
                    run.DeleteValue(StartupValue, false);
            }
            catch (Exception error)
            {
                LauncherLog.Write(m_folder, "Server mode: couldn't change start at sign-in: " + error.Message);
            }
        }

        // Started at sign-in: the window stays in the tray.
        void StartHiddenForServer()
        {
            if (!Program.StartedForServer)
                return;
            ShowInTaskbar = false;
            WindowState = WindowState.Minimized;
        }

        void HideAfterServerStart()
        {
            if (!Program.StartedForServer)
                return;
            Hide();
            ShowInTaskbar = true;
            WindowState = WindowState.Normal;
        }
    }
}

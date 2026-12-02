using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;

namespace HordesOfAzeroth.Launcher
{
    // Wild Cards 0.5 ran a world on every PC (server\: MariaDB, the login server and
    // two world servers). From 0.6 everyone plays on the Wild Cards server, so the
    // update backs up that old world's characters and accounts and deletes server\
    // to free the space. Remove this in a later version.
    sealed class OldWorld
    {
        // What the 0.5 config package put in config\ for the server.
        static readonly string[] OldConfigFiles =
        {
            "mangosd.overrides.conf", "mangosd-classes.overrides.conf", "realmd.overrides.conf",
            "mariadb.ini", "create-databases.sql", "navtiles.json",
        };
        static readonly string[] OldLauncherFiles = { "database-port.txt", "accounts.ini" };
        static readonly string[] Programs = { "mangosd", "realmd", "mariadbd" };
        static readonly string[] Databases = { "characters", "characters2", "realmd" };
        const string StartupValue = "WildCardsOfAzerothServer";

        readonly GameFolder m_folder;

        public OldWorld(GameFolder folder)
        {
            m_folder = folder;
        }

        string Server => m_folder.Server;
        string MariaDb => Path.Combine(Server, "mariadb");
        string MariaDbData => Path.Combine(Server, "mariadb-data");
        string MariaDbProgram(string name) => Path.Combine(MariaDb, "bin", Platform.Exe(name));
        string Backups => Path.Combine(m_folder.LauncherData, "backups");

        // Only an installed game's own world: never a source checkout (the Wild Cards
        // server's world lives in one) or a world set up to run as a server.
        public bool Exists =>
            !m_folder.IsDevelopmentTree
            && Directory.Exists(Server)
            && !File.Exists(Path.Combine(Server, "run", "cloudflared", "config.yml"))
            && !File.Exists(Path.Combine(Server, "run", "lobby", "server.json"));

        bool HasDatabase => Directory.Exists(Path.Combine(MariaDbData, "mysql")) && File.Exists(MariaDbProgram("mariadbd"));

        // Backs up the characters and accounts (when there is a database), then deletes
        // server\ and the old server settings. Returns the backup's folder, or null.
        public async Task<string> RetireAsync(Action<string> report, CancellationToken cancel)
        {
            if (!Exists)
                return null;
            report(Loc.T("stopping the old world"));
            await StopOwnServersAsync();
            string backup = null;
            if (HasDatabase)
            {
                report(Loc.T("backing up your characters and accounts"));
                backup = await BackUpAsync(cancel);
            }
            report(Loc.T("removing the old world"));
            if (!await Folders.DeleteAsync(Server, cancel))
                LauncherLog.Write(m_folder, "The old world's folder couldn't all be removed yet: " + Server);
            foreach (string file in OldConfigFiles.Select(name => Path.Combine(m_folder.Config, name))
                         .Concat(OldLauncherFiles.Select(name => Path.Combine(m_folder.LauncherData, name))))
                TryDeleteFile(file);
            if (Directory.Exists(m_folder.Config) && !Directory.EnumerateFileSystemEntries(m_folder.Config).Any())
                Folders.TryDelete(m_folder.Config);
            LauncherLog.Write(m_folder, backup != null ? "Old world backed up to " + backup + " and removed." : "Old world removed (it had no database).");
            return backup;
        }

        // 0.5's server mode started the launcher at Windows sign-in with --server. That
        // value is only removed when it starts a Wild Cards launcher: the Wild Cards
        // Server app uses the same name.
        public static void ForgetServerAtSignIn()
        {
            if (!OperatingSystem.IsWindows())
                return;
            try
            {
                using Microsoft.Win32.RegistryKey run = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true);
                if (run?.GetValue(StartupValue) is string command
                    && command.IndexOf("WildCardsLauncher", StringComparison.OrdinalIgnoreCase) >= 0
                    && command.IndexOf("--server", StringComparison.OrdinalIgnoreCase) >= 0)
                    run.DeleteValue(StartupValue, false);
            }
            catch (Exception e) when (e is UnauthorizedAccessException || e is System.Security.SecurityException || e is IOException)
            {
            }
        }

        async Task<string> BackUpAsync(CancellationToken cancel)
        {
            int port = FreePort();
            string tempTablespace = Path.Combine(MariaDbData, "ibtmp1");
            TryDeleteFile(tempTablespace);
            string config = Path.Combine(m_folder.Config, "mariadb.ini");
            List<string> arguments = new List<string>
            {
                File.Exists(config) ? $"\"--defaults-file={config}\"" : "--no-defaults",
                $"\"--basedir={MariaDb}\"",
                $"\"--datadir={MariaDbData}\"",
                $"--port={port}",
                "--bind-address=127.0.0.1",
                "--skip-ssl",
                "--innodb-buffer-pool-size=128M",
            };
            using Process database = Start(MariaDbProgram("mariadbd"), arguments);
            try
            {
                await WaitForPortAsync(port, database, cancel);
                string[] login = { "-h", "127.0.0.1", "-P", port.ToString(), "-u", "root", "-proot", "--skip-ssl" };
                string listed = await RunAsync(MariaDbProgram("mariadb"), login.Concat(new[] { "-N", "-B", "-e", "\"SHOW DATABASES\"" }), cancel);
                HashSet<string> present = new HashSet<string>(listed.Split('\n').Select(l => l.Trim()), StringComparer.OrdinalIgnoreCase);
                string[] dump = Databases.Where(present.Contains).ToArray();
                if (dump.Length == 0)
                    return null;
                string folder = Path.Combine(Backups, $"{DateTime.Now:yyyy-MM-dd HHmmss} old local world");
                Directory.CreateDirectory(folder);
                string file = Path.Combine(folder, "characters and accounts.sql");
                await RunAsync(MariaDbProgram("mariadb-dump"),
                    login.Concat(new[] { "--single-transaction", $"\"--result-file={file}\"", "--databases" }).Concat(dump), cancel);
                if (!File.Exists(file) || new FileInfo(file).Length == 0)
                    throw new InvalidOperationException(Loc.T("The old world's characters couldn't be backed up."));
                return folder;
            }
            finally
            {
                if (!database.HasExited)
                {
                    try
                    {
                        string[] login = { "-h", "127.0.0.1", "-P", port.ToString(), "-u", "root", "-proot", "--skip-ssl", "shutdown" };
                        await RunAsync(MariaDbProgram("mariadb-admin"), login, CancellationToken.None);
                    }
                    catch (Exception error) when (error is InvalidOperationException || error is TimeoutException || error is System.ComponentModel.Win32Exception)
                    {
                        LauncherLog.Write(m_folder, "Old world database shutdown: " + error.Message);
                    }
                }
                if (!database.WaitForExit(30000))
                {
                    try { database.Kill(); } catch (InvalidOperationException) { }
                    database.WaitForExit(10000);
                }
            }
        }

        // Its own world servers and database, should any still run (the update
        // happens with the game closed, so normally none do).
        async Task StopOwnServersAsync()
        {
            foreach (string name in Programs)
                foreach (Process process in OwnProcesses(name))
                    using (process)
                    {
                        try
                        {
                            process.Kill();
                            await process.WaitForExitAsync().WaitAsync(TimeSpan.FromSeconds(30));
                        }
                        catch (Exception e) when (e is InvalidOperationException || e is System.ComponentModel.Win32Exception || e is TimeoutException)
                        {
                            LauncherLog.Write(m_folder, $"Stopping the old {name}: {e.Message}");
                        }
                    }
        }

        IEnumerable<Process> OwnProcesses(string name)
        {
            string root = Path.GetFullPath(Server).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
            foreach (Process process in Process.GetProcessesByName(name))
            {
                string path = null;
                try
                {
                    path = process.MainModule?.FileName;
                }
                catch (Exception e) when (e is System.ComponentModel.Win32Exception || e is InvalidOperationException)
                {
                }
                if (path != null && path.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                    yield return process;
                else
                    process.Dispose();
            }
        }

        // A port nothing else uses, never 3306 or 3307 (another MySQL, and the Wild
        // Cards server's own database on a PC that runs it).
        static int FreePort()
        {
            for (int attempt = 0; attempt < 10; attempt++)
            {
                TcpListener listener = new TcpListener(IPAddress.Loopback, 0);
                listener.Start();
                int port = ((IPEndPoint)listener.LocalEndpoint).Port;
                listener.Stop();
                if (port != 3306 && port != 3307)
                    return port;
            }
            throw new InvalidOperationException(Loc.T("No free port was found for the old world's database."));
        }

        Process Start(string exe, IEnumerable<string> arguments)
        {
            if (!File.Exists(exe))
                throw new FileNotFoundException(Loc.T("{0} is missing.", Path.GetFileName(exe)), exe);
            return Process.Start(new ProcessStartInfo(exe, string.Join(" ", arguments))
            {
                WorkingDirectory = MariaDb,
                UseShellExecute = false,
                CreateNoWindow = true,
            });
        }

        static async Task WaitForPortAsync(int port, Process process, CancellationToken cancel)
        {
            Stopwatch clock = Stopwatch.StartNew();
            while (clock.Elapsed < TimeSpan.FromSeconds(90))
            {
                if (process.HasExited)
                    throw new InvalidOperationException(Loc.T("The old world's database stopped while starting (code {0}).", process.ExitCode));
                using (TcpClient client = new TcpClient())
                {
                    try
                    {
                        await client.ConnectAsync(IPAddress.Loopback, port, cancel);
                        return;
                    }
                    catch (SocketException)
                    {
                    }
                }
                await Task.Delay(500, cancel);
            }
            throw new InvalidOperationException(Loc.T("The old world's database didn't start."));
        }

        async Task<string> RunAsync(string exe, IEnumerable<string> arguments, CancellationToken cancel)
        {
            ProcessStartInfo info = new ProcessStartInfo(exe, string.Join(" ", arguments))
            {
                WorkingDirectory = MariaDb,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            using Process process = Process.Start(info);
            Task<string> output = process.StandardOutput.ReadToEndAsync();
            Task<string> errors = process.StandardError.ReadToEndAsync();
            await process.WaitForExitAsync(cancel).WaitAsync(TimeSpan.FromMinutes(10), cancel);
            string text = await output;
            string problem = (await errors).Trim();
            if (process.ExitCode != 0)
            {
                LauncherLog.Write(m_folder, $"{Path.GetFileName(exe)} failed ({process.ExitCode}): {problem}");
                throw new InvalidOperationException(Loc.T("{0} failed: {1}", Path.GetFileName(exe), problem.Split('\n').FirstOrDefault()?.Trim() ?? ""));
            }
            return text;
        }

        static void TryDeleteFile(string path)
        {
            try
            {
                if (File.Exists(path))
                {
                    File.SetAttributes(path, FileAttributes.Normal);
                    File.Delete(path);
                }
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
            }
        }
    }
}

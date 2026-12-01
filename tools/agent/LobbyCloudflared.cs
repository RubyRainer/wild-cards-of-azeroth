using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // The server's Cloudflare Tunnel: runs Cloudflare's cloudflared from
    // server\run\cloudflared with its config.yml (tools\setup-server.ps1 makes
    // both), and starts it again if it stops. Its output goes to
    // server\logs\Cloudflared.log.
    sealed class LobbyCloudflared : IDisposable
    {
        static readonly TimeSpan RestartWait = TimeSpan.FromSeconds(10);

        readonly string m_exe;
        readonly string m_config;
        readonly string m_logPath;
        readonly CancellationTokenSource m_stop = new CancellationTokenSource();
        Process m_process;

        public LobbyCloudflared(AgentOptions options)
        {
            m_exe = Path.Combine(options.CloudflaredFolder, "cloudflared.exe");
            m_config = Path.Combine(options.CloudflaredFolder, "config.yml");
            m_logPath = Path.Combine(options.Root, "server", "logs", "Cloudflared.log");
        }

        // Connected to Cloudflare (at least one tunnel connection registered).
        public bool Connected { get; private set; }
        public string Problem { get; private set; }

        public static bool IsSetUp(AgentOptions options) =>
            File.Exists(Path.Combine(options.CloudflaredFolder, "cloudflared.exe")) && File.Exists(Path.Combine(options.CloudflaredFolder, "config.yml"));

        // The web address in config.yml (its first "hostname:"), or null.
        public static string ConfiguredAddress(AgentOptions options)
        {
            string config = Path.Combine(options.CloudflaredFolder, "config.yml");
            if (!File.Exists(config))
                return null;
            string line = File.ReadAllLines(config).Select(l => l.Trim().TrimStart('-').Trim())
                .FirstOrDefault(l => l.StartsWith("hostname:", StringComparison.OrdinalIgnoreCase));
            return line?.Substring("hostname:".Length).Trim().Trim('"', '\'');
        }

        public void Start()
        {
            if (!File.Exists(m_exe) || !File.Exists(m_config))
            {
                Problem = "The Cloudflare Tunnel isn't set up (run tools\\setup-server.ps1).";
                Log.Write(Problem);
                return;
            }
            _ = KeepRunningAsync();
        }

        async Task KeepRunningAsync()
        {
            while (!m_stop.IsCancellationRequested)
            {
                try
                {
                    await RunOnceAsync();
                }
                catch (Exception error)
                {
                    Problem = "The Cloudflare Tunnel couldn't start: " + error.Message;
                    Log.Write(Problem);
                }
                Connected = false;
                if (m_stop.IsCancellationRequested)
                    return;
                try
                {
                    await Task.Delay(RestartWait, m_stop.Token);
                }
                catch (OperationCanceledException)
                {
                    return;
                }
            }
        }

        async Task RunOnceAsync()
        {
            ProcessStartInfo info = new ProcessStartInfo(m_exe)
            {
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                WorkingDirectory = Path.GetDirectoryName(m_exe),
            };
            foreach (string argument in new[] { "tunnel", "--no-autoupdate", "--config", m_config, "run" })
                info.ArgumentList.Add(argument);
            Directory.CreateDirectory(Path.GetDirectoryName(m_logPath));
            using Process process = Process.Start(info);
            m_process = process;
            Log.Write($"Cloudflare Tunnel started (pid {process.Id})");
            process.OutputDataReceived += (_, e) => Note(e.Data);
            process.ErrorDataReceived += (_, e) => Note(e.Data);
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();
            using (m_stop.Token.Register(() => Kill(process)))
                await process.WaitForExitAsync();
            m_process = null;
            if (!m_stop.IsCancellationRequested)
                Log.Write($"Cloudflare Tunnel stopped (exit code {process.ExitCode}); starting it again shortly");
        }

        void Note(string line)
        {
            if (string.IsNullOrEmpty(line))
                return;
            if (line.Contains("Registered tunnel connection"))
            {
                if (!Connected)
                    Log.Write("Cloudflare Tunnel connected");
                Connected = true;
                Problem = null;
            }
            else if (line.Contains(" ERR "))
                Problem = line.Length > 200 ? line.Substring(0, 200) : line;
            try
            {
                File.AppendAllText(m_logPath, line + Environment.NewLine);
            }
            catch (IOException)
            {
            }
        }

        static void Kill(Process process)
        {
            try
            {
                if (!process.HasExited)
                    process.Kill(true);
            }
            catch (Exception)
            {
            }
        }

        public void Dispose()
        {
            m_stop.Cancel();
            Process process = m_process;
            if (process != null)
                Kill(process);
        }
    }
}

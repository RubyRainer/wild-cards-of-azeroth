using System;
using System.IO;
using System.Security.Cryptography;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // The lobby as one piece: the host side, the join side and the local API.
    // The standalone agent (Program.cs) and the launcher both run it.
    sealed class LobbyService
    {
        readonly AgentOptions m_options;
        readonly LobbyAgent m_agent;

        public LobbyHost Host { get; }
        public LobbyJoin Join { get; }

        public LobbyService(AgentOptions options)
        {
            m_options = options;
            Log.Open(Path.Combine(options.Root, "server", "logs", "Agent.log"));
            Host = new LobbyHost(options);
            Join = new LobbyJoin(options);
            m_agent = new LobbyAgent(options, Host, Join);
        }

        public string Secret => m_options.Secret;
        public int ApiPort => m_options.ApiPort;

        public void Start()
        {
            Log.Write($"Wild Cards lobby starting: API 127.0.0.1:{m_options.ApiPort}, gate port {m_options.GatePort}, database port {m_options.DbPort}");
            m_agent.Start();
        }

        public async Task StopAsync()
        {
            await Host.CloseAsync();
            m_agent.Dispose();
            Log.Write("Wild Cards lobby stopped");
        }

        public static string NewSecret() => Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();
    }

    sealed class AgentOptions
    {
        public string Root;
        public int ApiPort = 3727;
        public int GatePort = 3725;
        public int DbPort = 3307;
        public string Secret = "";
        public string LobbyDir;

        public string MariaDbClient => Path.Combine(Root, "server", "mariadb", "bin", "mariadb.exe");
        public string LobbyFolder => LobbyDir ?? Path.Combine(Root, "server", "run", "lobby");

        public static AgentOptions Parse(string[] args)
        {
            AgentOptions options = new AgentOptions { Secret = Environment.GetEnvironmentVariable("WC_AGENT_SECRET") ?? "" };
            for (int i = 0; i < args.Length; i++)
            {
                string value = i + 1 < args.Length ? args[i + 1] : null;
                switch (args[i])
                {
                    case "--root": options.Root = value; i++; break;
                    case "--port": options.ApiPort = int.Parse(value); i++; break;
                    case "--gate": options.GatePort = int.Parse(value); i++; break;
                    case "--db-port": options.DbPort = int.Parse(value); i++; break;
                    case "--secret": options.Secret = value; i++; break;
                    case "--lobby-dir": options.LobbyDir = value; i++; break;   // a second agent on one PC (testing)
                    default: return null;
                }
            }
            if (string.IsNullOrEmpty(options.Root) || !Directory.Exists(options.Root))
                return null;
            options.Root = Path.GetFullPath(options.Root);
            return options;
        }
    }

    static class Log
    {
        static readonly object s_lock = new object();
        static string s_path;

        public static void Open(string path)
        {
            s_path = path;
            Directory.CreateDirectory(Path.GetDirectoryName(path));
        }

        public static void Write(string line)
        {
            string text = $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {line}";
            lock (s_lock)
            {
                Console.WriteLine(text);
                if (s_path != null)
                {
                    try { File.AppendAllText(s_path, text + Environment.NewLine); }
                    catch (IOException) { }
                }
            }
        }
    }
}

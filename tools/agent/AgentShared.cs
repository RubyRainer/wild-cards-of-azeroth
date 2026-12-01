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

        // The world as a server (server mode): its website and its tunnel.
        public LobbyServer Server { get; private set; }
        public LobbyCloudflared Tunnel { get; private set; }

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
            m_agent.Start();
            Log.Write($"Wild Cards lobby started: API 127.0.0.1:{m_options.ApiPort}, gate port {m_options.GatePort}, database port {m_options.DbPort}");
        }

        // Runs this world as a server at a web address: the website, the gate
        // (always open) and the Cloudflare Tunnel that brings friends in.
        public async Task StartServerAsync(string address)
        {
            if (Server != null)
                return;
            if (Host.Hosting)
                await Host.CloseAsync();
            LobbyServer server = new LobbyServer(m_options, Host, address);
            await server.StartAsync(m_options.WebPort);
            Server = server;
            Tunnel = new LobbyCloudflared(m_options);
            Tunnel.Start();
        }

        public async Task StopServerAsync()
        {
            Tunnel?.Dispose();
            Tunnel = null;
            Server?.Dispose();
            Server = null;
            await Host.CloseAsync(true);
        }

        public async Task StopAsync()
        {
            await StopServerAsync();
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
        public string ServerAddress;            // --server play.example.com: run as a server
        public int WebPort = LobbyServer.DefaultPort;
        public bool ApiPortFallback;            // another API port if ApiPort is taken (the launcher)

        public string MariaDbClient => Path.Combine(Root, "server", "mariadb", "bin", "mariadb.exe");
        public string LobbyFolder => LobbyDir ?? Path.Combine(Root, "server", "run", "lobby");
        public string CloudflaredFolder => Path.Combine(Root, "server", "run", "cloudflared");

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
                    case "--server": options.ServerAddress = value; i++; break;
                    case "--web-port": options.WebPort = int.Parse(value); i++; break;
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

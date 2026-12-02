using System;
using System.IO;
using System.Security.Cryptography;

namespace WildCards.Agent
{
    // The local agent as one piece: logging in to the server (LobbyJoin, with
    // its tunnel) and the local API the game calls (LobbyAgent). The launcher
    // runs it while you play; the standalone agent (Program.cs) is for
    // development.
    sealed class LobbyService
    {
        readonly AgentOptions m_options;
        readonly LobbyAgent m_agent;

        public LobbyJoin Join { get; }

        public LobbyService(AgentOptions options)
        {
            m_options = options;
            Log.Open(options.LogFile);
            Join = new LobbyJoin();
            m_agent = new LobbyAgent(options, Join);
        }

        public string Secret => m_options.Secret;
        public int ApiPort => m_options.ApiPort;

        public void Start()
        {
            m_agent.Start();
            Log.Write($"Wild Cards agent started: API 127.0.0.1:{m_options.ApiPort}");
        }

        public void Stop()
        {
            Join.Leave();
            m_agent.Dispose();
            Log.Write("Wild Cards agent stopped");
        }

        public static string NewSecret() => Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();
    }

    sealed class AgentOptions
    {
        public int ApiPort = 3727;
        public string Secret = "";
        public string LogFile;
        public bool ApiPortFallback { get; set; }   // another API port if ApiPort is taken (the launcher)

        public static AgentOptions Parse(string[] args)
        {
            AgentOptions options = new AgentOptions { Secret = Environment.GetEnvironmentVariable("WC_AGENT_SECRET") ?? "" };
            for (int i = 0; i < args.Length; i++)
            {
                string value = i + 1 < args.Length ? args[i + 1] : null;
                switch (args[i])
                {
                    case "--port": options.ApiPort = int.Parse(value); i++; break;
                    case "--secret": options.Secret = value; i++; break;
                    case "--log": options.LogFile = value; i++; break;
                    default: return null;
                }
            }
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
            if (path != null)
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

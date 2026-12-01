using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Sockets;
using System.Text.Json;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // Joining a friend's world: the friend's end of the handshake in LobbyHost.
    // Returns what the client needs to log in through the host's gate.
    sealed class LobbyJoin
    {
        static readonly TimeSpan ConnectTimeout = TimeSpan.FromSeconds(8);
        static readonly TimeSpan AnswerTimeout = TimeSpan.FromSeconds(20);

        readonly string m_identityPath;

        public string JoinedAddress { get; private set; }
        public string JoinedLobby { get; private set; }

        public LobbyJoin(AgentOptions options)
        {
            m_identityPath = Environment.GetEnvironmentVariable("WC_IDENTITY_FILE");
            if (string.IsNullOrEmpty(m_identityPath))
                m_identityPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WildCards", "identity.key");
        }

        // joined <gate address> <token> <account> <password> <lobby name> [server]
        public async Task<string> JoinAsync(string code, string password, string name, string account = "")
        {
            // A web address (play.example.com): a Wild Cards server behind a
            // Cloudflare Tunnel, joined with an account. Anything else is a lobby
            // code or host:port, joined straight to the host's gate.
            string server = ServerAddress(code);
            if (server != null)
            {
                ServerInfo info = await FetchServerInfoAsync(server);
                if (info != null)
                    return await JoinServerAsync(server, info, account, password, name);
            }

            if (!LobbyCode.TryDecode(code, out string host, out int port, out byte[] fingerprint, out string problem))
                throw new InvalidOperationException(problem);
            m_tunnel?.Dispose();
            m_tunnel = null;

            using TcpClient client = new TcpClient { NoDelay = true };
            using (CancellationTokenSource timeout = new CancellationTokenSource(ConnectTimeout))
            {
                try
                {
                    await client.ConnectAsync(host, port, timeout.Token);
                }
                catch (Exception)
                {
                    throw new InvalidOperationException("Couldn't reach your friend's world. Check the code, and that they are hosting.");
                }
            }
            NetworkStream stream = client.GetStream();
            await LobbyGate.WriteAsync(stream, "WCA1 HELLO\n");

            string line = await LobbyGate.ReadLineAsync(stream, AnswerTimeout);
            if (line == null)
                throw new InvalidOperationException("Your friend's world didn't answer.");
            if (line.StartsWith("WCA1 NO"))
                throw new InvalidOperationException(line.Length > 8 ? line.Substring(8) : "Your friend's world refused you.");
            string[] parts = line.Split(' ', 7);
            if (parts.Length < 6 || parts[0] != "WCA1" || parts[1] != "CHALLENGE")
                throw new InvalidOperationException("That address isn't a Wild Cards world.");
            string nonce = parts[2];
            byte[] hostId = Convert.FromHexString(parts[3]);
            bool needsPassword = parts[4] == "1";
            string lobbyName = parts.Length > 6 ? parts[6] : "";

            if (fingerprint != null && !SHA256.HashData(hostId).Take(3).SequenceEqual(fingerprint))
                throw new InvalidOperationException("That code belongs to a different world than the one at its address. Ask your friend for a new code.");
            if (needsPassword && string.IsNullOrEmpty(password))
                throw new InvalidOperationException("This world has a lobby password. Ask your friend for it.");

            string identity = Convert.ToHexString(HMACSHA256.HashData(Secret(), hostId).Take(16).ToArray());
            string proof = needsPassword
                ? Convert.ToHexString(HMACSHA256.HashData(Encoding.UTF8.GetBytes(password), Encoding.ASCII.GetBytes(nonce + identity)))
                : "-";
            string cleanName = new string((name ?? "").Where(char.IsLetterOrDigit).Take(24).ToArray());
            await LobbyGate.WriteAsync(stream, $"WCA1 JOIN {identity} {proof} {(cleanName.Length > 0 ? cleanName : "Friend")}\n");

            line = await LobbyGate.ReadLineAsync(stream, AnswerTimeout);
            if (line == null)
                throw new InvalidOperationException("Your friend's world didn't answer.");
            if (line.StartsWith("WCA1 NO"))
                throw new InvalidOperationException(line.Length > 8 ? line.Substring(8) : "Your friend's world refused you.");
            parts = line.Split(' ');
            if (parts.Length != 5 || parts[0] != "WCA1" || parts[1] != "WELCOME")
                throw new InvalidOperationException("Your friend's world sent a broken answer.");

            JoinedAddress = host.Contains(':') ? $"[{host}]:{port}" : $"{host}:{port}";
            JoinedLobby = lobbyName;
            Log.Write($"Joined {lobbyName} at {JoinedAddress} as {parts[3]}");
            return $"joined\t{JoinedAddress}\t{parts[2]}\t{parts[3]}\t{parts[4]}\t{lobbyName}\n";
        }

        public void Leave()
        {
            if (JoinedAddress != null)
                Log.Write($"Left {JoinedLobby}");
            JoinedAddress = null;
            JoinedLobby = null;
            m_tunnel?.Dispose();
            m_tunnel = null;
        }

        // ---- Servers (a web address and an account) -----------------------------------

        sealed class ServerInfo
        {
            public string Name = "";
            public string Game = "/game-link";
            public string SignUp = "/signup";
        }

        static readonly HttpClient s_web = new HttpClient { Timeout = TimeSpan.FromSeconds(12) };
        LobbyTunnel m_tunnel;

        // "play.example.com", "https://play.example.com/": the host name; null
        // for lobby codes, IP addresses and host:port.
        static string ServerAddress(string code)
        {
            string text = (code ?? "").Trim().ToLowerInvariant();
            if (text.StartsWith("https://"))
                text = text.Substring(8);
            else if (text.StartsWith("http://"))
                text = text.Substring(7);
            text = text.TrimEnd('/');
            if (text.Length < 4 || text.Length > 200 || text.Contains(':') || text.Contains('/'))
                return null;
            string[] labels = text.Split('.');
            if (labels.Length < 2 || labels.Any(l => l.Length == 0 || l.Length > 63 || !l.All(c => (c >= 'a' && c <= 'z') || char.IsAsciiDigit(c) || c == '-')))
                return null;
            if (!labels[^1].Any(c => c >= 'a' && c <= 'z'))
                return null;   // an IPv4 address
            return text;
        }

        // The server's /wildcards.json, or null when the address isn't a Wild
        // Cards server (then it's tried as a host name for a lobby gate).
        static async Task<ServerInfo> FetchServerInfoAsync(string server)
        {
            HttpResponseMessage response;
            try
            {
                response = await s_web.GetAsync($"https://{server}/wildcards.json");
            }
            catch (Exception)
            {
                return null;
            }
            using (response)
            {
                // Cloudflare answers for a server whose PC is off (502, 530...).
                if ((int)response.StatusCode >= 500 && response.Headers.Server.ToString().Contains("cloudflare", StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException($"The server at {server} isn't running right now. Try again later.");
                if (!response.IsSuccessStatusCode)
                    return null;
                try
                {
                    using JsonDocument json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
                    JsonElement root = json.RootElement;
                    if (!root.TryGetProperty("wildcards", out JsonElement version) || version.GetInt32() != 1)
                        return null;
                    ServerInfo info = new ServerInfo();
                    if (root.TryGetProperty("name", out JsonElement name))
                        info.Name = new string((name.GetString() ?? "").Where(c => !char.IsControl(c)).Take(40).ToArray());
                    if (root.TryGetProperty("game", out JsonElement game) && SafePath(game.GetString()))
                        info.Game = game.GetString();
                    if (root.TryGetProperty("signup", out JsonElement signUp) && SafePath(signUp.GetString()))
                        info.SignUp = signUp.GetString();
                    if (info.Name.Length == 0)
                        info.Name = server;
                    return info;
                }
                catch (Exception)
                {
                    return null;
                }
            }
        }

        static bool SafePath(string path) =>
            path != null && path.Length > 1 && path.Length < 60 && path[0] == '/' && path.All(c => (c >= 'a' && c <= 'z') || char.IsAsciiDigit(c) || c == '/' || c == '-');

        async Task<string> JoinServerAsync(string server, ServerInfo info, string account, string password, string name)
        {
            account = (account ?? "").Trim().ToUpperInvariant();
            if (account.Length == 0 || string.IsNullOrEmpty(password))
                throw new InvalidOperationException($"{info.Name} is a server: enter your account name and password. No account yet? Click Sign up.");
            if (!LobbyAccounts.ValidName(account))
                throw new InvalidOperationException("Account names are 3 to 16 letters and numbers.");

            HttpResponseMessage response;
            try
            {
                response = await s_web.PostAsync($"https://{server}/api/join", new FormUrlEncodedContent(new Dictionary<string, string>
                {
                    ["account"] = account,
                    ["password"] = password,
                    ["name"] = name ?? "",
                }));
            }
            catch (Exception)
            {
                throw new InvalidOperationException($"Couldn't reach {server}. Check your internet connection.");
            }
            string answer;
            using (response)
                answer = (await response.Content.ReadAsStringAsync()).Trim();
            string[] parts = answer.Split('\t');
            if (parts.Length >= 2 && parts[0] == "no")
                throw new InvalidOperationException(parts[1]);
            if (parts.Length < 4 || parts[0] != "ok" || !parts[1].All(Uri.IsHexDigit) || !LobbyAccounts.ValidName(parts[2]))
                throw new InvalidOperationException($"{server} sent a broken answer.");

            Uri link = new Uri($"wss://{server}{info.Game}");
            if (!await LobbyTunnel.ReachableAsync(link))
                throw new InvalidOperationException($"{server} let you in, but its game link didn't answer. Try again in a minute.");
            m_tunnel?.Dispose();
            m_tunnel = new LobbyTunnel(link);
            int port = m_tunnel.Start();

            string world = new string(parts[3].Where(c => !char.IsControl(c)).Take(40).ToArray());
            JoinedAddress = $"127.0.0.1:{port}";
            JoinedLobby = world.Length > 0 ? world : info.Name;
            Log.Write($"Joined the server {server} as {parts[2]}");
            // The game ignores case in passwords; its login expects capitals.
            return $"joined\t{JoinedAddress}\t{parts[1]}\t{parts[2]}\t{password.ToUpperInvariant()}\t{JoinedLobby}\tserver\n";
        }

        // The Join tab's Sign up button: the server's sign-up page in the browser.
        public async Task<string> OpenSignUpAsync(string code)
        {
            string server = ServerAddress(code);
            if (server == null)
                throw new InvalidOperationException("Type the server's address first (like play.example.com).");
            ServerInfo info = await FetchServerInfoAsync(server);
            if (info == null)
                throw new InvalidOperationException($"{server} isn't a Wild Cards server.");
            Process.Start(new ProcessStartInfo($"https://{server}{info.SignUp}") { UseShellExecute = true });
            return "ok\n";
        }

        // This PC's secret: friends' worlds see only HMACs of it.
        byte[] Secret()
        {
            try
            {
                if (File.Exists(m_identityPath))
                {
                    byte[] stored = Convert.FromHexString(File.ReadAllText(m_identityPath).Trim());
                    if (stored.Length == 32)
                        return stored;
                }
            }
            catch (Exception)
            {
            }
            byte[] secret = RandomNumberGenerator.GetBytes(32);
            Directory.CreateDirectory(Path.GetDirectoryName(m_identityPath));
            File.WriteAllText(m_identityPath, Convert.ToHexString(secret));
            return secret;
        }
    }
}

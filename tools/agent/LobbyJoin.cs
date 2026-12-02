using System;
using System.Collections.Generic;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // Logging in to a Wild Cards server (a web address, like play.example.com,
    // behind a Cloudflare Tunnel): the server checks the account and password
    // and issues a gate pass, and LobbyTunnel brings the game's connections to
    // the server's /game-link. Returns what the client needs to log in.
    sealed class LobbyJoin
    {
        static readonly HttpClient s_web = new HttpClient { Timeout = TimeSpan.FromSeconds(12) };

        LobbyTunnel m_tunnel;

        public string JoinedAddress { get; private set; }
        public string JoinedServer { get; private set; }

        sealed class ServerInfo
        {
            public string Name = "";
            public string Game = "/game-link";
        }

        // joined <gate address> <token> <account> <password> <server name> server
        public async Task<string> JoinAsync(string address, string account, string password)
        {
            string server = ServerAddress(address);
            if (server == null)
                throw new InvalidOperationException("The launcher has no server address. Reinstall Wild Cards of Azeroth.");
            account = (account ?? "").Trim().ToUpperInvariant();
            if (account.Length == 0 || string.IsNullOrEmpty(password))
                throw new InvalidOperationException("Enter your account name and password. No account yet? Sign up on the server's website.");
            if (!ValidName(account))
                throw new InvalidOperationException("Account names are 3 to 16 letters and numbers.");

            ServerInfo info = await FetchServerInfoAsync(server);
            HttpResponseMessage response;
            try
            {
                response = await s_web.PostAsync($"https://{server}/api/join", new FormUrlEncodedContent(new Dictionary<string, string>
                {
                    ["account"] = account,
                    ["password"] = password,
                    ["name"] = "",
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
            if (parts.Length < 4 || parts[0] != "ok" || !parts[1].All(Uri.IsHexDigit) || !ValidName(parts[2]))
                throw new InvalidOperationException($"{server} sent a broken answer.");

            Uri link = new Uri($"wss://{server}{info.Game}");
            if (!await LobbyTunnel.ReachableAsync(link))
                throw new InvalidOperationException($"{server} let you in, but its game link didn't answer. Try again in a minute.");
            m_tunnel?.Dispose();
            m_tunnel = new LobbyTunnel(link);
            int port = m_tunnel.Start();

            string world = new string(parts[3].Where(c => !char.IsControl(c)).Take(40).ToArray());
            JoinedAddress = $"127.0.0.1:{port}";
            JoinedServer = world.Length > 0 ? world : info.Name;
            Log.Write($"Logged in to {server} as {parts[2]}");
            // The game ignores case in passwords; its login expects capitals.
            return $"joined\t{JoinedAddress}\t{parts[1]}\t{parts[2]}\t{password.ToUpperInvariant()}\t{JoinedServer}\tserver\n";
        }

        public void Leave()
        {
            if (JoinedAddress != null)
                Log.Write($"Left {JoinedServer}");
            JoinedAddress = null;
            JoinedServer = null;
            m_tunnel?.Dispose();
            m_tunnel = null;
        }

        // Account names: 3 to 16 letters and numbers (the server's rule too).
        static bool ValidName(string name) =>
            name != null && name.Length >= 3 && name.Length <= 16 && name.All(c => char.IsAsciiLetterOrDigit(c));

        // "play.example.com", "https://play.example.com/": the host name, or null.
        public static string ServerAddress(string text)
        {
            text = (text ?? "").Trim().ToLowerInvariant();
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

        // The server's /wildcards.json.
        static async Task<ServerInfo> FetchServerInfoAsync(string server)
        {
            HttpResponseMessage response;
            try
            {
                response = await s_web.GetAsync($"https://{server}/wildcards.json");
            }
            catch (Exception)
            {
                throw new InvalidOperationException($"Couldn't reach {server}. Check your internet connection.");
            }
            using (response)
            {
                // Cloudflare answers for a server whose PC is off (502, 530...).
                if ((int)response.StatusCode >= 500)
                    throw new InvalidOperationException($"The server at {server} isn't running right now. Try again later.");
                if (!response.IsSuccessStatusCode)
                    throw new InvalidOperationException($"{server} isn't a Wild Cards server.");
                try
                {
                    using JsonDocument json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
                    JsonElement root = json.RootElement;
                    if (!root.TryGetProperty("wildcards", out JsonElement version) || version.GetInt32() != 1)
                        throw new InvalidOperationException($"{server} isn't a Wild Cards server.");
                    ServerInfo info = new ServerInfo();
                    if (root.TryGetProperty("name", out JsonElement name))
                        info.Name = new string((name.GetString() ?? "").Where(c => !char.IsControl(c)).Take(40).ToArray());
                    if (root.TryGetProperty("game", out JsonElement game) && SafePath(game.GetString()))
                        info.Game = game.GetString();
                    if (info.Name.Length == 0)
                        info.Name = server;
                    return info;
                }
                catch (Exception error) when (error is JsonException || error is FormatException || error is KeyNotFoundException)
                {
                    throw new InvalidOperationException($"{server} isn't a Wild Cards server.");
                }
            }
        }

        static bool SafePath(string path) =>
            path != null && path.Length > 1 && path.Length < 60 && path[0] == '/' && path.All(c => (c >= 'a' && c <= 'z') || char.IsAsciiDigit(c) || c == '/' || c == '-');
    }
}

using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // The local API the client calls (crates/wildcards/src/lobby.rs): plain
    // HTTP/1.0 on 127.0.0.1, answers as tab-separated lines. Every call must
    // carry the launch secret in X-WC-Secret, and calls from a browser (any
    // Origin header) are refused, so a web page can't host or join for you.
    //
    //   GET  /status                       state <idle|hosting|joined> [<lobby> <address>]
    //   GET  /host                         LobbyHost.Describe lines
    //   POST /host/open    password max name
    //   POST /host/close
    //   POST /host/kick    id
    //   POST /host/ban     id      /host/unban id
    //   POST /host/cohost  id on
    //   POST /join         code password name     -> joined <address> <token> <user> <password> <lobby>
    //   POST /join/leave
    sealed class LobbyAgent : IDisposable
    {
        const int RequestLimit = 16 * 1024;
        static readonly TimeSpan RequestTimeout = TimeSpan.FromSeconds(10);

        readonly AgentOptions m_options;
        readonly LobbyHost m_host;
        readonly LobbyJoin m_join;
        readonly CancellationTokenSource m_stop = new CancellationTokenSource();
        TcpListener m_listener;

        public LobbyAgent(AgentOptions options, LobbyHost host, LobbyJoin join)
        {
            m_options = options;
            m_host = host;
            m_join = join;
        }

        public void Start()
        {
            m_listener = new TcpListener(IPAddress.Loopback, m_options.ApiPort);
            m_listener.Start();
            _ = AcceptLoopAsync();
        }

        public void Dispose()
        {
            m_stop.Cancel();
            m_listener?.Stop();
        }

        async Task AcceptLoopAsync()
        {
            while (!m_stop.IsCancellationRequested)
            {
                TcpClient client;
                try
                {
                    client = await m_listener.AcceptTcpClientAsync(m_stop.Token);
                }
                catch (Exception) when (m_stop.IsCancellationRequested)
                {
                    return;
                }
                catch (SocketException)
                {
                    continue;
                }
                _ = HandleAsync(client);
            }
        }

        async Task HandleAsync(TcpClient client)
        {
            using (client)
            {
                NetworkStream stream = client.GetStream();
                (int status, string body) answer;
                try
                {
                    Request request = await ReadRequestAsync(stream);
                    if (request == null)
                        answer = (400, "Bad request.");
                    else if (request.Headers.ContainsKey("origin"))
                        answer = (403, "Not from a browser.");
                    else if (m_options.Secret.Length > 0 && (!request.Headers.TryGetValue("x-wc-secret", out string secret) || secret != m_options.Secret))
                        answer = (403, "Wrong agent secret.");
                    else
                        answer = await RouteAsync(request);
                }
                catch (InvalidOperationException error)
                {
                    answer = (400, error.Message);
                }
                catch (Exception error)
                {
                    Log.Write($"API error: {error}");
                    answer = (500, "Something went wrong: " + error.Message);
                }
                await WriteResponseAsync(stream, answer.status, answer.body);
            }
        }

        async Task<(int, string)> RouteAsync(Request request)
        {
            Dictionary<string, string> p = request.Fields;
            string Field(string name) => p.TryGetValue(name, out string value) ? value : "";

            switch (request.Method + " " + request.Path)
            {
                case "GET /status":
                    if (m_join.JoinedAddress != null)
                        return (200, $"state\tjoined\t{m_join.JoinedLobby}\t{m_join.JoinedAddress}\n");
                    return (200, $"state\t{(m_host.Hosting ? "hosting" : "idle")}\n");
                case "GET /host":
                    return (200, await m_host.DescribeAsync());
                case "POST /host/open":
                    if (m_join.JoinedAddress != null)
                        throw new InvalidOperationException("Leave your friend's world before hosting your own.");
                    return (200, await m_host.OpenAsync(Field("password"), int.TryParse(Field("max"), out int max) ? max : 0, Field("name")));
                case "POST /host/close":
                    await m_host.CloseAsync();
                    return (200, await m_host.DescribeAsync());
                case "POST /host/kick":
                    return (200, await m_host.KickAsync(Field("id")));
                case "POST /host/ban":
                    return (200, await m_host.BanAsync(Field("id"), true));
                case "POST /host/unban":
                    return (200, await m_host.BanAsync(Field("id"), false));
                case "POST /host/cohost":
                    return (200, await m_host.CoHostAsync(Field("id"), Field("on") == "1"));
                case "POST /join":
                    if (m_host.Hosting)
                        throw new InvalidOperationException("Stop hosting before joining a friend's world.");
                    return (200, await m_join.JoinAsync(Field("code"), Field("password"), Field("name")));
                case "POST /join/leave":
                    m_join.Leave();
                    return (200, "state\tidle\n");
                default:
                    return (404, "No such call.");
            }
        }

        sealed class Request
        {
            public string Method;
            public string Path;
            public Dictionary<string, string> Headers = new Dictionary<string, string>();
            public Dictionary<string, string> Fields = new Dictionary<string, string>();
        }

        static async Task<Request> ReadRequestAsync(NetworkStream stream)
        {
            using CancellationTokenSource timeout = new CancellationTokenSource(RequestTimeout);
            List<byte> raw = new List<byte>();
            byte[] buffer = new byte[4096];
            int headerEnd = -1;
            while (headerEnd < 0)
            {
                int read = await stream.ReadAsync(buffer, timeout.Token);
                if (read == 0 || raw.Count + read > RequestLimit)
                    return null;
                raw.AddRange(buffer.Take(read));
                headerEnd = IndexOf(raw, "\r\n\r\n"u8.ToArray());
            }
            string head = Encoding.ASCII.GetString(raw.Take(headerEnd).ToArray());
            string[] lines = head.Split("\r\n");
            string[] first = lines[0].Split(' ');
            if (first.Length < 2)
                return null;
            Request request = new Request { Method = first[0].ToUpperInvariant() };
            string target = first[1];
            int query = target.IndexOf('?');
            request.Path = query < 0 ? target : target.Substring(0, query);
            if (query >= 0)
                ParseForm(target.Substring(query + 1), request.Fields);
            foreach (string line in lines.Skip(1))
            {
                int colon = line.IndexOf(':');
                if (colon > 0)
                    request.Headers[line.Substring(0, colon).Trim().ToLowerInvariant()] = line.Substring(colon + 1).Trim();
            }
            int length = request.Headers.TryGetValue("content-length", out string lengthText) && int.TryParse(lengthText, out int n) ? n : 0;
            if (length < 0 || length > RequestLimit)
                return null;
            List<byte> body = raw.Skip(headerEnd + 4).ToList();
            while (body.Count < length)
            {
                int read = await stream.ReadAsync(buffer, timeout.Token);
                if (read == 0)
                    return null;
                body.AddRange(buffer.Take(read));
            }
            ParseForm(Encoding.UTF8.GetString(body.Take(length).ToArray()), request.Fields);
            return request;
        }

        static void ParseForm(string text, Dictionary<string, string> fields)
        {
            foreach (string pair in text.Split('&', StringSplitOptions.RemoveEmptyEntries))
            {
                int equals = pair.IndexOf('=');
                string key = WebUtility.UrlDecode(equals < 0 ? pair : pair.Substring(0, equals));
                string value = equals < 0 ? "" : WebUtility.UrlDecode(pair.Substring(equals + 1));
                fields[key] = value;
            }
        }

        static int IndexOf(List<byte> haystack, byte[] needle)
        {
            for (int i = 0; i <= haystack.Count - needle.Length; i++)
            {
                bool match = true;
                for (int j = 0; j < needle.Length && match; j++)
                    match = haystack[i + j] == needle[j];
                if (match)
                    return i;
            }
            return -1;
        }

        static async Task WriteResponseAsync(NetworkStream stream, int status, string body)
        {
            byte[] content = Encoding.UTF8.GetBytes(body ?? "");
            string reason = status switch { 200 => "OK", 400 => "Bad Request", 403 => "Forbidden", 404 => "Not Found", _ => "Error" };
            string head = $"HTTP/1.0 {status} {reason}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {content.Length}\r\nConnection: close\r\n\r\n";
            try
            {
                await stream.WriteAsync(Encoding.ASCII.GetBytes(head));
                await stream.WriteAsync(content);
            }
            catch (Exception)
            {
            }
        }
    }
}

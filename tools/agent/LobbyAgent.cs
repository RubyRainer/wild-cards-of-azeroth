using System;
using System.Net;
using System.Net.Sockets;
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
    //   POST /host/cohost  id on [tabs]
    //   POST /join         code password name [account]  -> joined <address> <token> <user> <password> <lobby>
    //   POST /join/leave
    //   POST /join/signup  code                -> opens a server's sign-up page in the browser
    sealed class LobbyAgent : IDisposable
    {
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

        // The launcher's lobby moves to another port when its usual one is taken
        // (a development agent left running, say); it tells the client which.
        public void Start()
        {
            int first = m_options.ApiPort;
            int tries = m_options.ApiPortFallback ? 20 : 1;
            for (int i = 0; i < tries; i++)
            {
                int port = i == 0 ? first : first + 10 + i;
                TcpListener listener = new TcpListener(IPAddress.Loopback, port);
                try
                {
                    listener.Start();
                }
                catch (SocketException) when (i + 1 < tries)
                {
                    continue;
                }
                m_listener = listener;
                m_options.ApiPort = port;
                break;
            }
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
                    LobbyHttp.Request request = await LobbyHttp.ReadRequestAsync(stream, ((IPEndPoint)client.Client.RemoteEndPoint).Address);
                    if (request == null)
                        answer = (400, "Bad request.");
                    else if (request.Headers.ContainsKey("origin"))
                        answer = (403, "Not from a browser.");
                    else if (m_options.Secret.Length > 0 && request.Header("x-wc-secret") != m_options.Secret)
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
                await LobbyHttp.WriteResponseAsync(stream, LobbyHttp.Response.Text(answer.status, answer.body));
            }
        }

        async Task<(int, string)> RouteAsync(LobbyHttp.Request request)
        {
            string Field(string name) => request.Field(name);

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
                    return (200, await m_host.CoHostAsync(Field("id"), Field("on") == "1", request.Fields.ContainsKey("tabs") ? Field("tabs") : null));
                case "POST /join":
                    if (m_host.Hosting && !m_host.ServerMode)
                        throw new InvalidOperationException("Stop hosting before joining a friend's world.");
                    return (200, await m_join.JoinAsync(Field("code"), Field("password"), Field("name"), Field("account")));
                case "POST /join/leave":
                    m_join.Leave();
                    return (200, "state\tidle\n");
                case "POST /join/signup":
                    return (200, await m_join.OpenSignUpAsync(Field("code")));
                default:
                    return (404, "No such call.");
            }
        }
    }
}

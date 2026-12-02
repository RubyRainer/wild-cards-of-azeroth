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
    // Origin header) are refused, so a web page can't log in for you.
    //
    //   GET  /status                       state <idle|joined> [<server name> <address>]
    //   POST /join         code account password  -> joined <address> <token> <user> <password> <server name> server
    //   POST /join/leave
    //
    // code is the server's web address (the launcher's WC_SERVER); the game's
    // login screen calls /join when you press Login (lobby.rs GLUE_HOOKS).
    sealed class LobbyAgent : IDisposable
    {
        readonly AgentOptions m_options;
        readonly LobbyJoin m_join;
        readonly CancellationTokenSource m_stop = new CancellationTokenSource();
        TcpListener m_listener;

        public LobbyAgent(AgentOptions options, LobbyJoin join)
        {
            m_options = options;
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
                        return (200, $"state\tjoined\t{m_join.JoinedServer}\t{m_join.JoinedAddress}\n");
                    return (200, "state\tidle\n");
                case "POST /join":
                    return (200, await m_join.JoinAsync(Field("code"), Field("account"), Field("password")));
                case "POST /join/leave":
                    m_join.Leave();
                    return (200, "state\tidle\n");
                default:
                    return (404, "No such call.");
            }
        }
    }
}

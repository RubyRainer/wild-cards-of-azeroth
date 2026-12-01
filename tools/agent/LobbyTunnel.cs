using System;
using System.Net;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // Joining a server that sits behind a Cloudflare Tunnel: the game can't talk
    // to Cloudflare itself, so this listens on 127.0.0.1 and carries each of the
    // client's connections (login, then world) as a websocket to
    // wss://<server>/game-link, which the server's tunnel turns back into a
    // connection to its gate. Same as `cloudflared access tcp`, with nothing to
    // install.
    sealed class LobbyTunnel : IDisposable
    {
        static readonly TimeSpan ConnectTimeout = TimeSpan.FromSeconds(15);
        static readonly TimeSpan KeepAlive = TimeSpan.FromSeconds(20);

        readonly Uri m_target;
        readonly CancellationTokenSource m_stop = new CancellationTokenSource();
        TcpListener m_listener;

        public LobbyTunnel(Uri target)
        {
            m_target = target;
        }

        public int Port { get; private set; }

        public int Start()
        {
            m_listener = new TcpListener(IPAddress.Loopback, 0);
            m_listener.Start();
            Port = ((IPEndPoint)m_listener.LocalEndpoint).Port;
            _ = AcceptLoopAsync();
            Log.Write($"Tunnel to {m_target} on 127.0.0.1:{Port}");
            return Port;
        }

        public void Dispose()
        {
            m_stop.Cancel();
            m_listener?.Stop();
        }

        // A quick check that the server's game link answers (before the client
        // logs out of its own world to join).
        public static async Task<bool> ReachableAsync(Uri target)
        {
            using ClientWebSocket socket = NewSocket();
            using CancellationTokenSource timeout = new CancellationTokenSource(ConnectTimeout);
            try
            {
                await socket.ConnectAsync(target, timeout.Token);
                await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "", timeout.Token);
                return true;
            }
            catch (Exception)
            {
                return false;
            }
        }

        static ClientWebSocket NewSocket()
        {
            ClientWebSocket socket = new ClientWebSocket();
            socket.Options.KeepAliveInterval = KeepAlive;
            socket.Options.SetRequestHeader("User-Agent", "WildCardsAgent");
            return socket;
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
                _ = CarryAsync(client);
            }
        }

        async Task CarryAsync(TcpClient client)
        {
            using (client)
            using (ClientWebSocket socket = NewSocket())
            using (CancellationTokenSource done = CancellationTokenSource.CreateLinkedTokenSource(m_stop.Token))
            {
                client.NoDelay = true;
                try
                {
                    using (CancellationTokenSource timeout = CancellationTokenSource.CreateLinkedTokenSource(done.Token))
                    {
                        timeout.CancelAfter(ConnectTimeout);
                        await socket.ConnectAsync(m_target, timeout.Token);
                    }
                }
                catch (Exception error)
                {
                    Log.Write($"Tunnel: couldn't reach {m_target.Host}: {error.Message}");
                    return;
                }
                NetworkStream stream = client.GetStream();
                Task up = UpAsync(stream, socket, done.Token);
                Task down = DownAsync(socket, stream, done.Token);
                await Task.WhenAny(up, down);
                done.Cancel();
                try
                {
                    if (socket.State == WebSocketState.Open)
                    {
                        using CancellationTokenSource closing = new CancellationTokenSource(TimeSpan.FromSeconds(2));
                        await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "", closing.Token);
                    }
                }
                catch (Exception)
                {
                }
            }
        }

        static async Task UpAsync(NetworkStream from, ClientWebSocket to, CancellationToken cancel)
        {
            byte[] buffer = new byte[16384];
            try
            {
                while (true)
                {
                    int read = await from.ReadAsync(buffer, cancel);
                    if (read == 0)
                        return;
                    await to.SendAsync(new ArraySegment<byte>(buffer, 0, read), WebSocketMessageType.Binary, true, cancel);
                }
            }
            catch (Exception)
            {
            }
        }

        static async Task DownAsync(ClientWebSocket from, NetworkStream to, CancellationToken cancel)
        {
            byte[] buffer = new byte[16384];
            try
            {
                while (true)
                {
                    WebSocketReceiveResult result = await from.ReceiveAsync(new ArraySegment<byte>(buffer), cancel);
                    if (result.MessageType == WebSocketMessageType.Close)
                        return;
                    if (result.Count > 0)
                        await to.WriteAsync(buffer.AsMemory(0, result.Count), cancel);
                }
            }
            catch (Exception)
            {
            }
        }
    }
}

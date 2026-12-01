using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // The one port a host opens to the internet. realmd and mangosd stay on
    // 127.0.0.1; the gate relays to them only for friends holding a pass.
    //
    //   WCA1 HELLO                  -> the join handshake (LobbyHost.HelloAsync)
    //   WCA1 <token> LOGIN|WORLD    -> WCA1 OK, then bytes relayed to realmd / mangosd
    //   WCA1 <token> WORLD2         -> the same to the class realm's mangosd (Wild Cards: Classes)
    //
    // A LOGIN relay also checks that the client logs in to the account its
    // pass was issued for, so a pass can't be used to try the host's account.
    // Ten bad lines in a minute block the address for a minute.
    sealed class LobbyGate : IDisposable
    {
        const int LoginPort = 3724;
        const int WorldPort = 8085;
        const int ClassWorldPort = 8086;
        const int LineLimit = 160;
        const int MaxFailures = 10;
        const byte AuthLogonChallenge = 0x00;
        static readonly TimeSpan LineTimeout = TimeSpan.FromSeconds(8);
        static readonly TimeSpan BlockTime = TimeSpan.FromMinutes(1);

        public sealed class Pass
        {
            public string Token;
            public string User;
            public string Identity;
            public DateTime Issued = DateTime.UtcNow;
            public int Links;
            public CancellationTokenSource Cut = new CancellationTokenSource();
        }

        readonly ConcurrentDictionary<string, Pass> m_passes = new ConcurrentDictionary<string, Pass>();
        readonly ConcurrentDictionary<IPAddress, (int Count, DateTime Since)> m_failures = new ConcurrentDictionary<IPAddress, (int, DateTime)>();
        readonly CancellationTokenSource m_stop = new CancellationTokenSource();
        TcpListener m_listener;

        public Func<NetworkStream, IPAddress, Task> Hello { get; set; }

        public int Port { get; private set; }

        public void Start(int port)
        {
            m_listener = new TcpListener(IPAddress.IPv6Any, port);
            m_listener.Server.DualMode = true;
            m_listener.Start();
            Port = port;
            _ = AcceptLoopAsync();
        }

        public string Allow(string user, string identity)
        {
            // One pass per friend: a new join replaces the old one.
            foreach (Pass old in m_passes.Values.Where(p => p.Identity == identity).ToList())
                m_passes.TryRemove(old.Token, out _);
            string token = Convert.ToHexString(System.Security.Cryptography.RandomNumberGenerator.GetBytes(16));
            m_passes[token] = new Pass { Token = token, User = user, Identity = identity };
            return token;
        }

        // Drop a friend's pass and close their connections (kick, ban).
        public void Remove(string identity)
        {
            foreach (Pass pass in m_passes.Values.Where(p => p.Identity == identity).ToList())
            {
                m_passes.TryRemove(pass.Token, out _);
                pass.Cut.Cancel();
            }
        }

        public bool IsConnected(string identity) => m_passes.Values.Any(p => p.Identity == identity && Volatile.Read(ref p.Links) > 0);

        public int ConnectedCount => m_passes.Values.Count(p => Volatile.Read(ref p.Links) > 0);

        public void NoteFailure(IPAddress from)
        {
            if (IsLocal(from))
                return;
            foreach (KeyValuePair<IPAddress, (int Count, DateTime Since)> old in m_failures.Where(e => DateTime.UtcNow - e.Value.Since > BlockTime).ToList())
                m_failures.TryRemove(old.Key, out _);
            m_failures.AddOrUpdate(from, _ => (1, DateTime.UtcNow),
                (_, old) => DateTime.UtcNow - old.Since > BlockTime ? (1, DateTime.UtcNow) : (old.Count + 1, old.Since));
        }

        public void Dispose()
        {
            m_stop.Cancel();
            m_listener?.Stop();
            foreach (Pass pass in m_passes.Values)
                pass.Cut.Cancel();
            m_passes.Clear();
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
                IPAddress from = ((IPEndPoint)client.Client.RemoteEndPoint).Address;
                if (IsBlocked(from))
                    return;
                client.NoDelay = true;
                NetworkStream stream = client.GetStream();
                string line = await ReadLineAsync(stream, LineTimeout);
                if (line == "WCA1 HELLO")
                {
                    if (Hello != null)
                        await Hello(stream, from);
                    return;
                }
                if (line == "WCA1 PING")
                {
                    await WriteAsync(stream, "WCA1 PONG\n");
                    return;
                }

                string[] parts = line?.Split(' ') ?? Array.Empty<string>();
                Pass pass = parts.Length == 3 && parts[0] == "WCA1" && m_passes.TryGetValue(parts[1], out Pass found) ? found : null;
                int target = pass == null ? 0 : parts[2] switch { "LOGIN" => LoginPort, "WORLD" => WorldPort, "WORLD2" => ClassWorldPort, _ => 0 };
                if (target == 0)
                {
                    NoteFailure(from);
                    await WriteAsync(stream, "WCA1 NO\n");
                    return;
                }

                using TcpClient server = new TcpClient { NoDelay = true };
                try
                {
                    await server.ConnectAsync(IPAddress.Loopback, target);
                }
                catch (SocketException)
                {
                    await WriteAsync(stream, "WCA1 DOWN\n");
                    return;
                }
                await WriteAsync(stream, "WCA1 OK\n");
                NetworkStream inner = server.GetStream();

                if (target == LoginPort)
                {
                    byte[] challenge = await ReadLogonChallengeAsync(stream);
                    if (challenge == null || !string.Equals(ChallengeUser(challenge), pass.User, StringComparison.OrdinalIgnoreCase))
                    {
                        Log.Write($"Gate: refused a login from {from} that wasn't for its pass's account");
                        NoteFailure(from);
                        return;
                    }
                    await inner.WriteAsync(challenge);
                }

                Interlocked.Increment(ref pass.Links);
                try
                {
                    using CancellationTokenSource done = CancellationTokenSource.CreateLinkedTokenSource(m_stop.Token, pass.Cut.Token);
                    Task up = PumpAsync(stream, inner, done.Token);
                    Task down = PumpAsync(inner, stream, done.Token);
                    await Task.WhenAny(up, down);
                    done.Cancel();
                }
                finally
                {
                    Interlocked.Decrement(ref pass.Links);
                }
            }
        }

        // AUTH_LOGON_CHALLENGE: cmd (1), error (1), size (2, LE), then size bytes:
        // game (4), version (3), build (2), platform (4), os (4), country (4),
        // timezone (4), ip (4), name length (1), name.
        static async Task<byte[]> ReadLogonChallengeAsync(NetworkStream stream)
        {
            using CancellationTokenSource timeout = new CancellationTokenSource(LineTimeout);
            try
            {
                byte[] head = await ReadExactlyAsync(stream, 4, timeout.Token);
                if (head[0] != AuthLogonChallenge)
                    return null;
                int size = head[2] | (head[3] << 8);
                if (size < 31 || size > 512)
                    return null;
                byte[] body = await ReadExactlyAsync(stream, size, timeout.Token);
                return head.Concat(body).ToArray();
            }
            catch (Exception)
            {
                return null;
            }
        }

        static string ChallengeUser(byte[] packet)
        {
            const int nameLengthAt = 4 + 29;
            int length = packet[nameLengthAt];
            if (nameLengthAt + 1 + length > packet.Length)
                return null;
            return Encoding.ASCII.GetString(packet, nameLengthAt + 1, length);
        }

        static async Task<byte[]> ReadExactlyAsync(NetworkStream stream, int count, CancellationToken cancel)
        {
            byte[] buffer = new byte[count];
            int read = 0;
            while (read < count)
            {
                int got = await stream.ReadAsync(buffer.AsMemory(read, count - read), cancel);
                if (got == 0)
                    throw new InvalidOperationException("closed");
                read += got;
            }
            return buffer;
        }

        static async Task PumpAsync(NetworkStream from, NetworkStream to, CancellationToken cancel)
        {
            byte[] buffer = new byte[16384];
            try
            {
                while (true)
                {
                    int read = await from.ReadAsync(buffer, cancel);
                    if (read == 0)
                        return;
                    await to.WriteAsync(buffer.AsMemory(0, read), cancel);
                }
            }
            catch (Exception)
            {
            }
        }

        public static async Task<string> ReadLineAsync(NetworkStream stream, TimeSpan wait)
        {
            using CancellationTokenSource timeout = new CancellationTokenSource(wait);
            StringBuilder line = new StringBuilder();
            byte[] one = new byte[1];
            try
            {
                while (line.Length < LineLimit)
                {
                    int read = await stream.ReadAsync(one, timeout.Token);
                    if (read == 0 || one[0] == (byte)'\n')
                        return line.ToString().TrimEnd('\r');
                    line.Append((char)one[0]);
                }
            }
            catch (Exception)
            {
            }
            return null;
        }

        public static async Task WriteAsync(NetworkStream stream, string text)
        {
            try
            {
                await stream.WriteAsync(Encoding.UTF8.GetBytes(text));
            }
            catch (Exception)
            {
            }
        }

        static bool IsLocal(IPAddress from) => IPAddress.IsLoopback(from.IsIPv4MappedToIPv6 ? from.MapToIPv4() : from);

        bool IsBlocked(IPAddress from) =>
            !IsLocal(from) && m_failures.TryGetValue(from, out var failures) && failures.Count >= MaxFailures && DateTime.UtcNow - failures.Since < BlockTime;
    }
}

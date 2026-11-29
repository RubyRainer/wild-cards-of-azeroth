using System;
using System.IO;
using System.Linq;
using System.Net.Sockets;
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

        // joined <gate address> <token> <account> <password> <lobby name>
        public async Task<string> JoinAsync(string code, string password, string name)
        {
            if (!LobbyCode.TryDecode(code, out string host, out int port, out byte[] fingerprint, out string problem))
                throw new InvalidOperationException(problem);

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

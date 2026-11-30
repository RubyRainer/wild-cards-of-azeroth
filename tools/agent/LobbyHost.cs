using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // Hosting this PC's world: opens the gate (and the router port), makes the
    // lobby codes, answers friends' join handshakes, and keeps the guest list,
    // bans and co-hosts in server\run\lobby\lobby.json.
    //
    // Join handshake, on the gate (LobbyJoin is the other end):
    //   friend: WCA1 HELLO
    //   host:   WCA1 CHALLENGE <nonce> <host id> <password 0|1> <slots free> <lobby name>
    //   friend: WCA1 JOIN <identity> <proof or -> <character name>
    //   host:   WCA1 WELCOME <token> <account> <password>   or   WCA1 NO <reason>
    // identity = HMAC-SHA256(friend's secret, host id), so a friend has a
    // different identity at every host; proof = HMAC-SHA256(password, nonce +
    // identity), so the lobby password never crosses the wire.
    sealed class LobbyHost
    {
        public const int MaxPlayersLimit = 10;
        static readonly TimeSpan JoinLineTimeout = TimeSpan.FromSeconds(15);

        sealed class Guest
        {
            public string Name { get; set; } = "";
            public string Account { get; set; } = "";
            public bool CoHost { get; set; }
            public DateTime LastJoin { get; set; }
        }

        sealed class State
        {
            public string HostId { get; set; } = "";
            public Dictionary<string, Guest> Guests { get; set; } = new Dictionary<string, Guest>();
            public HashSet<string> Bans { get; set; } = new HashSet<string>();
            public string Password { get; set; } = "";
            public int MaxPlayers { get; set; } = MaxPlayersLimit;
        }

        readonly AgentOptions m_options;
        readonly LobbyAccounts m_accounts;
        readonly LobbyPorts m_ports = new LobbyPorts();
        readonly SemaphoreSlim m_lock = new SemaphoreSlim(1, 1);
        readonly string m_statePath;
        State m_state;
        LobbyGate m_gate;
        string m_lobbyName = "";
        readonly List<(string Kind, string Code, string Address)> m_codes = new List<(string, string, string)>();
        readonly List<string> m_notes = new List<string>();

        public LobbyHost(AgentOptions options)
        {
            m_options = options;
            m_accounts = new LobbyAccounts(new LobbyDb(options));
            m_statePath = Path.Combine(options.LobbyFolder, "lobby.json");
            m_state = LoadState();
        }

        public bool Hosting => m_gate != null;

        byte[] HostIdBytes => Convert.FromHexString(m_state.HostId);

        // ---- Hosting -------------------------------------------------------

        public async Task<string> OpenAsync(string password, int maxPlayers, string lobbyName)
        {
            await m_lock.WaitAsync();
            try
            {
                m_state.Password = password ?? "";
                m_state.MaxPlayers = Math.Clamp(maxPlayers <= 0 ? MaxPlayersLimit : maxPlayers, 2, MaxPlayersLimit);
                m_lobbyName = CleanName(lobbyName, "Wild Cards");
                SaveState();

                if (m_gate == null)
                {
                    LobbyGate gate = new LobbyGate { Hello = HelloAsync };
                    try
                    {
                        gate.Start(m_options.GatePort);
                    }
                    catch (SocketException error)
                    {
                        gate.Dispose();
                        throw new InvalidOperationException($"Couldn't open port {m_options.GatePort} for friends: {error.Message}");
                    }
                    m_gate = gate;
                    Log.Write($"Hosting on port {m_options.GatePort} (password {(m_state.Password.Length > 0 ? "set" : "none")}, up to {m_state.MaxPlayers} players)");

                    m_notes.Clear();
                    bool routerOpen = await m_ports.OpenAsync(m_options.GatePort);
                    // The router's own answer, or (UPnP off, or it wouldn't say) an online lookup,
                    // so a port forwarded by hand still gets an Internet code.
                    IPAddress publicAddress = m_ports.PublicAddress ?? await LobbyPorts.LookUpPublicAddressAsync();
                    BuildCodes(routerOpen, publicAddress);
                }
                return Describe();
            }
            finally
            {
                m_lock.Release();
            }
        }

        public async Task CloseAsync()
        {
            await m_lock.WaitAsync();
            try
            {
                if (m_gate == null)
                    return;
                m_gate.Dispose();
                m_gate = null;
                m_codes.Clear();
                m_notes.Clear();
                await m_ports.CloseAsync();
                Log.Write("Stopped hosting");
            }
            finally
            {
                m_lock.Release();
            }
        }

        void BuildCodes(bool routerOpen, IPAddress publicAddress)
        {
            m_codes.Clear();
            byte[] fingerprint = SHA256.HashData(HostIdBytes).Take(3).ToArray();
            int port = m_options.GatePort;

            foreach (NetworkInterface adapter in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (adapter.OperationalStatus != OperationalStatus.Up || adapter.NetworkInterfaceType == NetworkInterfaceType.Loopback)
                    continue;
                string description = (adapter.Description + " " + adapter.Name).ToLowerInvariant();
                bool vpn = description.Contains("tailscale") || description.Contains("zerotier");
                IPInterfaceProperties properties = adapter.GetIPProperties();
                // Only the adapter that leads to the router is the home network
                // (not VirtualBox, Hyper-V or other virtual ones).
                bool routed = properties.GatewayAddresses.Any(g => g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any));
                foreach (UnicastIPAddressInformation unicast in properties.UnicastAddresses)
                {
                    IPAddress address = unicast.Address;
                    if (address.AddressFamily != AddressFamily.InterNetwork || IsLinkLocal(address))
                        continue;
                    if (vpn)
                        m_codes.Add(("vpn", LobbyCode.Encode(address, port, fingerprint), $"{address}:{port}"));
                    else if (IsPrivate(address) && routed && !m_codes.Any(c => c.Kind == "lan"))
                        m_codes.Add(("lan", LobbyCode.Encode(address, port, fingerprint), $"{address}:{port}"));
                }
            }

            // Friends outside the home: the public address, first in the list.
            string thisPc = m_codes.Where(c => c.Kind == "lan").Select(c => c.Address.Split(':')[0]).FirstOrDefault() ?? "this PC";
            if (publicAddress != null && IsPublic(publicAddress))
            {
                m_codes.Insert(0, ("internet", LobbyCode.Encode(publicAddress, port, fingerprint), $"{publicAddress}:{port}"));
                if (!routerOpen)
                    m_notes.Add($"Your router didn't open port {port} by itself (UPnP is off). Forward TCP port {port} to {thisPc} in your router's settings, and friends can join with the Internet code.");
            }
            else if (publicAddress != null)
                m_notes.Add($"Your router's address ({publicAddress}) isn't a public one: your internet provider shares it (CGNAT), so friends outside your home can't reach you directly. Use Tailscale or ZeroTier and share the VPN code.");
            else if (!routerOpen)
                m_notes.Add(m_ports.Problem + $" Friends outside your home need TCP port {port} forwarded to this PC, or a VPN like Tailscale or ZeroTier.");

            if (m_codes.Count == 0)
                m_notes.Add("No network address was found for friends to join.");
        }

        // ---- The join handshake -------------------------------------------------

        public async Task HelloAsync(NetworkStream stream, IPAddress from)
        {
            if (m_gate == null)
            {
                await LobbyGate.WriteAsync(stream, "WCA1 NO The host isn't hosting right now.\n");
                return;
            }
            string nonce = Convert.ToHexString(RandomNumberGenerator.GetBytes(16));
            bool needsPassword = m_state.Password.Length > 0;
            int slotsFree = Math.Max(0, m_state.MaxPlayers - 1 - m_gate.ConnectedCount);
            await LobbyGate.WriteAsync(stream, $"WCA1 CHALLENGE {nonce} {m_state.HostId} {(needsPassword ? 1 : 0)} {slotsFree} {m_lobbyName}\n");

            string line = await LobbyGate.ReadLineAsync(stream, JoinLineTimeout);
            string[] parts = line?.Split(' ', 5) ?? Array.Empty<string>();
            if (parts.Length < 4 || parts[0] != "WCA1" || parts[1] != "JOIN" || !IsHex(parts[2], 32))
            {
                m_gate.NoteFailure(from);
                await LobbyGate.WriteAsync(stream, "WCA1 NO That wasn't a Wild Cards join.\n");
                return;
            }
            string identity = parts[2].ToUpperInvariant();
            string proof = parts[3];
            string name = CleanName(parts.Length > 4 ? parts[4] : "", "Friend");

            string refusal = null;
            (string User, string Password) login = default;
            await m_lock.WaitAsync();
            try
            {
                if (m_gate == null)
                    refusal = "The host stopped hosting.";
                else if (m_state.Bans.Contains(identity))
                    refusal = "The host has banned you from this world.";
                else if (needsPassword && !ProofMatches(proof, nonce, identity))
                {
                    m_gate.NoteFailure(from);
                    refusal = "Wrong lobby password.";
                }
                else if (!m_gate.IsConnected(identity) && m_gate.ConnectedCount >= m_state.MaxPlayers - 1)
                    refusal = "This world is full.";
                else
                {
                    login = await m_accounts.IssueAsync(identity);
                    if (!m_state.Guests.TryGetValue(identity, out Guest guest))
                        m_state.Guests[identity] = guest = new Guest();
                    guest.Name = name;
                    guest.Account = login.User;
                    guest.LastJoin = DateTime.UtcNow;
                    await m_accounts.SetGmLevelAsync(login.User, guest.CoHost ? 4 : 0);
                    SaveState();
                }
            }
            catch (Exception error)
            {
                refusal = "The host couldn't let you in: " + error.Message.Replace('\n', ' ');
            }
            finally
            {
                m_lock.Release();
            }

            if (refusal != null)
            {
                Log.Write($"Refused {name} from {from}: {refusal}");
                await LobbyGate.WriteAsync(stream, $"WCA1 NO {refusal}\n");
                return;
            }
            string token = m_gate.Allow(login.User, identity);
            Log.Write($"{name} joined from {from} as {login.User}");
            await LobbyGate.WriteAsync(stream, $"WCA1 WELCOME {token} {login.User} {login.Password}\n");
        }

        bool ProofMatches(string proof, string nonce, string identity)
        {
            if (!IsHex(proof, 64))
                return false;
            byte[] expected = HMACSHA256.HashData(Encoding.UTF8.GetBytes(m_state.Password), Encoding.ASCII.GetBytes(nonce + identity));
            return CryptographicOperations.FixedTimeEquals(expected, Convert.FromHexString(proof));
        }

        // ---- The host's controls ---------------------------------------------------

        public async Task<string> KickAsync(string identity)
        {
            identity = (identity ?? "").ToUpperInvariant();
            m_gate?.Remove(identity);
            Log.Write($"Kicked {NameOf(identity)}");
            return await DescribeAsync();
        }

        public async Task<string> BanAsync(string identity, bool banned)
        {
            identity = (identity ?? "").ToUpperInvariant();
            await m_lock.WaitAsync();
            try
            {
                if (banned)
                {
                    m_state.Bans.Add(identity);
                    m_gate?.Remove(identity);
                }
                else
                    m_state.Bans.Remove(identity);
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            Log.Write($"{(banned ? "Banned" : "Unbanned")} {NameOf(identity)}");
            return await DescribeAsync();
        }

        public async Task<string> CoHostAsync(string identity, bool on)
        {
            identity = (identity ?? "").ToUpperInvariant();
            await m_lock.WaitAsync();
            try
            {
                if (!m_state.Guests.TryGetValue(identity, out Guest guest))
                    throw new InvalidOperationException("That player hasn't joined this world.");
                guest.CoHost = on;
                await m_accounts.SetGmLevelAsync(guest.Account, on ? 4 : 0);
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            Log.Write($"{NameOf(identity)} is {(on ? "now a co-host" : "no longer a co-host")}");
            return await DescribeAsync();
        }

        public async Task<string> DescribeAsync()
        {
            await m_lock.WaitAsync();
            try
            {
                return Describe();
            }
            finally
            {
                m_lock.Release();
            }
        }

        // host  <hosting> <connected> <max> <password set> <lobby name>
        // code  <internet|vpn|lan> <code> <address>
        // note  <text>
        // player <identity> <name> <connected> <co-host> <banned>
        string Describe()
        {
            StringBuilder text = new StringBuilder();
            int connected = m_gate?.ConnectedCount ?? 0;
            text.Append($"host\t{(Hosting ? 1 : 0)}\t{connected}\t{m_state.MaxPlayers}\t{(m_state.Password.Length > 0 ? 1 : 0)}\t{m_lobbyName}\n");
            foreach ((string kind, string code, string address) in m_codes)
                text.Append($"code\t{kind}\t{code}\t{address}\n");
            foreach (string note in m_notes)
                text.Append($"note\t{note}\n");
            foreach (KeyValuePair<string, Guest> guest in m_state.Guests.OrderByDescending(g => g.Value.LastJoin).Take(30))
            {
                bool online = m_gate?.IsConnected(guest.Key) ?? false;
                text.Append($"player\t{guest.Key}\t{guest.Value.Name}\t{(online ? 1 : 0)}\t{(guest.Value.CoHost ? 1 : 0)}\t{(m_state.Bans.Contains(guest.Key) ? 1 : 0)}\n");
            }
            return text.ToString();
        }

        string NameOf(string identity) => m_state.Guests.TryGetValue(identity, out Guest guest) ? guest.Name : identity;

        // ---- State -------------------------------------------------------------------

        State LoadState()
        {
            State state = null;
            try
            {
                if (File.Exists(m_statePath))
                    state = JsonSerializer.Deserialize<State>(File.ReadAllText(m_statePath));
            }
            catch (Exception error)
            {
                Log.Write($"Couldn't read {m_statePath} ({error.Message}); starting a fresh lobby list");
            }
            state ??= new State();
            if (!IsHex(state.HostId, 32))
                state.HostId = Convert.ToHexString(RandomNumberGenerator.GetBytes(16));
            state.Guests = new Dictionary<string, Guest>(state.Guests ?? new Dictionary<string, Guest>(), StringComparer.OrdinalIgnoreCase);
            state.Bans = new HashSet<string>(state.Bans ?? new HashSet<string>(), StringComparer.OrdinalIgnoreCase);
            m_state = state;
            SaveState();
            return state;
        }

        void SaveState()
        {
            Directory.CreateDirectory(Path.GetDirectoryName(m_statePath));
            string temp = m_statePath + "." + Environment.ProcessId + ".tmp";
            File.WriteAllText(temp, JsonSerializer.Serialize(m_state, new JsonSerializerOptions { WriteIndented = true }));
            File.Move(temp, m_statePath, true);
        }

        // ---- Helpers --------------------------------------------------------------------

        static string CleanName(string name, string fallback)
        {
            string clean = new string((name ?? "").Where(c => char.IsLetterOrDigit(c) || c == '_').Take(24).ToArray());
            return clean.Length > 0 ? clean : fallback;
        }

        static bool IsHex(string text, int length) => text != null && text.Length == length && text.All(Uri.IsHexDigit);

        static bool IsPrivate(IPAddress address)
        {
            byte[] b = address.GetAddressBytes();
            return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168);
        }

        static bool IsLinkLocal(IPAddress address)
        {
            byte[] b = address.GetAddressBytes();
            return b[0] == 169 && b[1] == 254;
        }

        static bool IsPublic(IPAddress address)
        {
            if (address.AddressFamily != AddressFamily.InterNetwork || IPAddress.IsLoopback(address))
                return false;
            byte[] b = address.GetAddressBytes();
            bool cgnat = b[0] == 100 && b[1] >= 64 && b[1] <= 127;
            return !IsPrivate(address) && !IsLinkLocal(address) && !cgnat && b[0] != 0;
        }
    }
}

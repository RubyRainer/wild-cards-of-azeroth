using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // The world as a server at a web address (a Cloudflare Tunnel to this PC):
    //
    //   https://<address>/            the website: sign up, check your sign-up, change password
    //   https://<address>/admin       the host's page: let people in, kick, ban, co-hosts
    //   https://<address>/game-link   the game: the tunnel turns it into the gate (not served here)
    //   /wildcards.json, /api/join    what a friend's agent asks when they join (LobbyJoin)
    //
    // Only 127.0.0.1 listens; the tunnel (cloudflared) brings visitors in and names
    // them in CF-Connecting-IP. Sign-ups and the admin login are kept in
    // server\run\lobby\server.json; a sign-up's game account is made when the host
    // lets it in, with the password the player chose.
    sealed class LobbyServer : IDisposable
    {
        public const int DefaultPort = 8725;
        public const string DefaultDownload = "https://github.com/RubyRainer/wild-cards-of-azeroth/releases/latest";
        static readonly TimeSpan SessionTime = TimeSpan.FromDays(7);
        static readonly TimeSpan LinkTime = TimeSpan.FromMinutes(10);
        static readonly TimeSpan FailureWindow = TimeSpan.FromMinutes(15);
        const int MaxFailures = 8;
        const int MaxPending = 40;
        const int SignUpsPerHour = 3;
        const int AdminIterations = 120_000;
        const string CookieName = "wc_admin";

        public sealed class SignUp
        {
            public string Account { get; set; } = "";
            public string Salt { get; set; } = "";
            public string Verifier { get; set; } = "";
            public string Discord { get; set; } = "";
            public string Note { get; set; } = "";
            public string Status { get; set; } = "pending";   // pending, approved, denied
            public DateTime Created { get; set; }
            public DateTime Decided { get; set; }
        }

        public sealed class AdminLogin
        {
            public string User { get; set; } = "";
            public string Salt { get; set; } = "";
            public string Hash { get; set; } = "";
        }

        public sealed class State
        {
            public string Name { get; set; } = "Wild Cards of Azeroth";
            public int MaxPlayers { get; set; } = 20;
            public string Download { get; set; } = DefaultDownload;
            public AdminLogin Admin { get; set; }
            public List<SignUp> SignUps { get; set; } = new List<SignUp>();
        }

        sealed class Session
        {
            public DateTime Expires;
            public string Csrf;
        }

        readonly LobbyHost m_host;
        readonly string m_statePath;
        readonly SemaphoreSlim m_lock = new SemaphoreSlim(1, 1);
        readonly ConcurrentDictionary<string, Session> m_sessions = new ConcurrentDictionary<string, Session>();
        readonly ConcurrentDictionary<string, DateTime> m_links = new ConcurrentDictionary<string, DateTime>();
        readonly ConcurrentDictionary<string, List<DateTime>> m_events = new ConcurrentDictionary<string, List<DateTime>>();
        readonly CancellationTokenSource m_stop = new CancellationTokenSource();
        TcpListener m_listener;
        State m_state;

        public string Address { get; }
        public int Port { get; private set; }
        public DateTime StartedAt { get; } = DateTime.UtcNow;

        public LobbyServer(AgentOptions options, LobbyHost host, string address)
        {
            m_host = host;
            Address = address;
            m_statePath = Path.Combine(options.LobbyFolder, "server.json");
            m_state = LoadState();
        }

        public async Task StartAsync(int port)
        {
            m_listener = new TcpListener(IPAddress.Loopback, port);
            m_listener.Start();
            Port = port;
            await m_host.OpenServerAsync(Address, m_state.MaxPlayers, m_state.Name);
            Log.Write($"Website on 127.0.0.1:{port} for https://{Address}");
            _ = AcceptLoopAsync();
        }

        public void Dispose()
        {
            m_stop.Cancel();
            m_listener?.Stop();
        }

        public bool HasAdmin => m_state.Admin != null;

        public int PendingCount => m_state.SignUps.Count(s => s.Status == "pending");

        // A one-time link that signs the host in to the admin page from this PC
        // (the tray icon's "Open admin page").
        public string NewAdminLink()
        {
            foreach (KeyValuePair<string, DateTime> old in m_links.Where(l => l.Value < DateTime.UtcNow).ToList())
                m_links.TryRemove(old.Key, out _);
            string key = Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToLowerInvariant();
            m_links[key] = DateTime.UtcNow + LinkTime;
            return $"http://127.0.0.1:{Port}/admin/link?key={key}";
        }

        // ---- Serving ------------------------------------------------------------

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
                LobbyHttp.Response response;
                LobbyHttp.Request request = null;
                try
                {
                    request = await LobbyHttp.ReadRequestAsync(stream, ((IPEndPoint)client.Client.RemoteEndPoint).Address);
                    response = request == null ? LobbyHttp.Response.Text(400, "Bad request.") : await RouteAsync(request);
                }
                catch (Exception error)
                {
                    Log.Write($"Website error ({request?.Method} {request?.Path}): {error.Message}");
                    response = LobbyHttp.Response.Html(LobbySite.Message(this, "Something went wrong",
                        "The server couldn't do that just now. Try again in a minute."), 500);
                }
                response.Headers.Add(("X-Content-Type-Options", "nosniff"));
                response.Headers.Add(("Referrer-Policy", "no-referrer"));
                response.Headers.Add(("X-Frame-Options", "DENY"));
                if (response.ContentType.StartsWith("text/html"))
                {
                    response.Headers.Add(("Content-Security-Policy",
                        "default-src 'none'; style-src 'self'; img-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"));
                    response.Headers.Add(("Cache-Control", "no-store"));
                }
                await LobbyHttp.WriteResponseAsync(stream, response);
            }
        }

        async Task<LobbyHttp.Response> RouteAsync(LobbyHttp.Request request)
        {
            string route = request.Method + " " + request.Path.TrimEnd('/');
            if (route.EndsWith(' '))
                route += "/";
            switch (route)
            {
                case "GET /":
                    return LobbyHttp.Response.Html(LobbySite.Home(this, m_state, m_host.ConnectedCount));
                case "GET /site.css":
                    return Static("text/css; charset=utf-8", Encoding.UTF8.GetBytes(LobbySite.Css));
                case "GET /art/background.jpg":
                    return Background();
                case "GET /wildcards.json":
                    return Json();
                case "POST /api/join":
                    return await JoinAsync(request);
                case "GET /signup":
                    return LobbyHttp.Response.Html(LobbySite.SignUpForm(this, null, "", "", ""));
                case "POST /signup":
                    return LobbyHttp.Response.Html(await SignUpAsync(request));
                case "GET /account":
                    return LobbyHttp.Response.Html(LobbySite.AccountForm(this, null, ""));
                case "POST /account":
                    return LobbyHttp.Response.Html(await AccountAsync(request));
                case "POST /account/password":
                    return LobbyHttp.Response.Html(await ChangePasswordAsync(request));
                case "GET /admin":
                    return await AdminAsync(request, null, null);
                case "GET /admin/link":
                    return AdminLink(request);
                case "POST /admin/login":
                    return AdminSignIn(request);
            }
            if (request.Method == "POST" && request.Path.StartsWith("/admin/"))
                return await AdminActionAsync(request);
            return LobbyHttp.Response.Html(LobbySite.Message(this, "Not here", "There's no page at that address."), 404);
        }

        static LobbyHttp.Response Static(string type, byte[] body)
        {
            LobbyHttp.Response response = new LobbyHttp.Response { ContentType = type, Body = body };
            response.Headers.Add(("Cache-Control", "public, max-age=3600"));
            return response;
        }

        static byte[] s_background;

        static LobbyHttp.Response Background()
        {
            if (s_background == null)
            {
                using Stream art = Assembly.GetExecutingAssembly().GetManifestResourceStream("WildCards.background.jpg");
                if (art == null)
                    return LobbyHttp.Response.Text(404, "");
                using MemoryStream copy = new MemoryStream();
                art.CopyTo(copy);
                s_background = copy.ToArray();
            }
            return Static("image/jpeg", s_background);
        }

        LobbyHttp.Response Json()
        {
            string json = JsonSerializer.Serialize(new Dictionary<string, object>
            {
                ["wildcards"] = 1,
                ["name"] = m_state.Name,
                ["game"] = "/game-link",
                ["signup"] = "/signup",
                ["online"] = m_host.ConnectedCount,
                ["max"] = m_host.ServerMax,
            });
            LobbyHttp.Response response = new LobbyHttp.Response { ContentType = "application/json", Body = Encoding.UTF8.GetBytes(json) };
            response.Headers.Add(("Cache-Control", "no-store"));
            return response;
        }

        // ---- Friends joining from the game -----------------------------------------

        // account password name -> "ok <token> <account> <world name>" or "no <reason>"
        async Task<LobbyHttp.Response> JoinAsync(LobbyHttp.Request request)
        {
            string visitor = "pw:" + request.Visitor;
            if (TooMany(visitor, MaxFailures, FailureWindow))
                return LobbyHttp.Response.Text(200, "no\tToo many wrong passwords. Wait a few minutes and try again.\n");
            string account = request.Field("account").Trim().ToUpperInvariant();
            SignUp signUp = Find(account);
            if (signUp == null || !LobbyAccounts.PasswordMatches(account, request.Field("password"), signUp.Salt, signUp.Verifier))
            {
                Note(visitor);
                return LobbyHttp.Response.Text(200, $"no\tWrong account name or password. No account yet? Sign up at https://{Address}/signup\n");
            }
            if (signUp.Status == "pending")
                return LobbyHttp.Response.Text(200, "no\tThe host hasn't let you in yet. Check again later.\n");
            if (signUp.Status != "approved")
                return LobbyHttp.Response.Text(200, "no\tThe host turned down your sign-up.\n");
            string name = new string(request.Field("name").Where(char.IsLetter).Take(12).ToArray());
            (string token, string refusal) = await m_host.AdmitAccountAsync(account, name);
            if (refusal != null)
                return LobbyHttp.Response.Text(200, $"no\t{refusal}\n");
            return LobbyHttp.Response.Text(200, $"ok\t{token}\t{account}\t{m_state.Name}\n");
        }

        // ---- The website ----------------------------------------------------------

        async Task<string> SignUpAsync(LobbyHttp.Request request)
        {
            string account = request.Field("account").Trim();
            string password = request.Field("password");
            string discord = Tidy(request.Field("discord"), 40);
            string note = Tidy(request.Field("note"), 300);
            string Retry(string problem) => LobbySite.SignUpForm(this, problem, account, discord, note);

            if (!LobbyAccounts.ValidName(account))
                return Retry("Account names are 3 to 16 letters and numbers (no spaces).");
            if (!LobbyAccounts.ValidPassword(password))
                return Retry("Passwords are 6 to 16 characters, with no spaces.");
            if (password != request.Field("confirm"))
                return Retry("The two passwords aren't the same.");
            if (TooMany("signup:" + request.Visitor, SignUpsPerHour, TimeSpan.FromHours(1)))
                return Retry("That's a lot of sign-ups from one place. Try again in an hour.");

            account = account.ToUpperInvariant();
            await m_lock.WaitAsync();
            try
            {
                if (m_state.SignUps.Count(s => s.Status == "pending") >= MaxPending)
                    return Retry("The host has a lot of sign-ups waiting already. Try again in a few days.");
                if (Find(account) != null || await m_host.Accounts.ExistsAsync(account))
                    return Retry($"Someone already has the account name {account}. Pick another one.");
                (string salt, string verifier) = LobbyAccounts.MakeVerifier(account, password);
                m_state.SignUps.Add(new SignUp
                {
                    Account = account, Salt = salt, Verifier = verifier, Discord = discord, Note = note,
                    Created = DateTime.UtcNow,
                });
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            Note("signup:" + request.Visitor);
            Log.Write($"Sign-up: {account}{(discord.Length > 0 ? " (" + discord + ")" : "")}");
            return LobbySite.SignedUp(this, account);
        }

        async Task<string> AccountAsync(LobbyHttp.Request request)
        {
            string account = request.Field("account").Trim().ToUpperInvariant();
            (SignUp signUp, string problem) = CheckPassword(request, account, request.Field("password"));
            if (signUp == null)
                return LobbySite.AccountForm(this, problem, account);
            string characters = null;
            if (signUp.Status == "approved")
                (await m_host.Accounts.CharactersAsync(new[] { account })).TryGetValue(account, out characters);
            return LobbySite.AccountStatus(this, signUp, characters, null);
        }

        async Task<string> ChangePasswordAsync(LobbyHttp.Request request)
        {
            string account = request.Field("account").Trim().ToUpperInvariant();
            (SignUp signUp, string problem) = CheckPassword(request, account, request.Field("password"));
            if (signUp == null)
                return LobbySite.AccountForm(this, problem, account);
            string fresh = request.Field("new");
            if (!LobbyAccounts.ValidPassword(fresh))
                return LobbySite.AccountStatus(this, signUp, null, "New passwords are 6 to 16 characters, with no spaces.");
            if (fresh != request.Field("confirm"))
                return LobbySite.AccountStatus(this, signUp, null, "The two new passwords aren't the same.");
            await SetPasswordAsync(signUp, fresh);
            Log.Write($"{account} changed their password");
            return LobbySite.Message(this, "Password changed", "Use your new password from now on, on this website and in the game.");
        }

        (SignUp, string) CheckPassword(LobbyHttp.Request request, string account, string password)
        {
            string visitor = "pw:" + request.Visitor;
            if (TooMany(visitor, MaxFailures, FailureWindow))
                return (null, "Too many wrong passwords. Wait a few minutes and try again.");
            SignUp signUp = Find(account);
            if (signUp == null || !LobbyAccounts.PasswordMatches(account, password, signUp.Salt, signUp.Verifier))
            {
                Note(visitor);
                return (null, "Wrong account name or password.");
            }
            return (signUp, null);
        }

        async Task SetPasswordAsync(SignUp signUp, string password)
        {
            (string salt, string verifier) = LobbyAccounts.MakeVerifier(signUp.Account, password);
            await m_lock.WaitAsync();
            try
            {
                signUp.Salt = salt;
                signUp.Verifier = verifier;
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            if (signUp.Status == "approved")
                await m_host.Accounts.SetPasswordAsync(signUp.Account, salt, verifier);
        }

        // ---- The admin page ---------------------------------------------------------

        Session CurrentSession(LobbyHttp.Request request)
        {
            if (!request.Cookies.TryGetValue(CookieName, out string token) || !m_sessions.TryGetValue(token, out Session session))
                return null;
            if (session.Expires < DateTime.UtcNow)
            {
                m_sessions.TryRemove(token, out _);
                return null;
            }
            return session;
        }

        LobbyHttp.Response StartSession(LobbyHttp.Request request)
        {
            string token = Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToLowerInvariant();
            m_sessions[token] = new Session
            {
                Expires = DateTime.UtcNow + SessionTime,
                Csrf = Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant(),
            };
            LobbyHttp.Response response = LobbyHttp.Response.Redirect("/admin");
            response.Headers.Add(("Set-Cookie", $"{CookieName}={token}; Path=/; HttpOnly; SameSite=Strict; Max-Age={(int)SessionTime.TotalSeconds}"
                + (request.ThroughTunnel ? "; Secure" : "")));
            return response;
        }

        LobbyHttp.Response AdminLink(LobbyHttp.Request request)
        {
            string key = request.Field("key");
            if (key.Length > 0 && m_links.TryRemove(key, out DateTime expires) && expires > DateTime.UtcNow)
                return StartSession(request);
            return LobbyHttp.Response.Html(LobbySite.Message(this, "That link has expired",
                "Admin links work once, for ten minutes. Open a new one from the Wild Cards tray icon on the server PC."), 403);
        }

        LobbyHttp.Response AdminSignIn(LobbyHttp.Request request)
        {
            string visitor = "admin:" + request.Visitor;
            AdminLogin admin = m_state.Admin;
            if (TooMany(visitor, 5, FailureWindow))
                return LobbyHttp.Response.Html(LobbySite.AdminLogin(this, "Too many wrong tries. Wait a few minutes."), 429);
            if (admin == null || !string.Equals(admin.User, request.Field("user").Trim(), StringComparison.OrdinalIgnoreCase)
                || !AdminPasswordMatches(admin, request.Field("password")))
            {
                Note(visitor);
                Log.Write($"Admin page: a wrong login from {request.Visitor}");
                return LobbyHttp.Response.Html(LobbySite.AdminLogin(this, "Wrong name or password."), 403);
            }
            Log.Write($"Admin page: {admin.User} signed in");
            return StartSession(request);
        }

        async Task<LobbyHttp.Response> AdminAsync(LobbyHttp.Request request, string done, string problem)
        {
            if (CurrentSession(request) == null)
            {
                if (m_state.Admin == null)
                    return LobbyHttp.Response.Html(LobbySite.Message(this, "Admin page",
                        "The admin page isn't set up yet. On the server PC, open it from the Wild Cards tray icon (Open admin page)."));
                return LobbyHttp.Response.Html(LobbySite.AdminLogin(this, null));
            }
            return LobbyHttp.Response.Html(await DashboardAsync(request, done, problem));
        }

        async Task<string> DashboardAsync(LobbyHttp.Request request, string done, string problem)
        {
            Session session = CurrentSession(request);
            List<LobbyHost.GuestView> guests = await m_host.GuestsAsync();
            List<SignUp> signUps;
            await m_lock.WaitAsync();
            try
            {
                signUps = m_state.SignUps.ToList();
            }
            finally
            {
                m_lock.Release();
            }
            HashSet<string> online = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Dictionary<string, string> characters = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            try
            {
                online = await m_host.Accounts.OnlineAsync();
                characters = await m_host.Accounts.CharactersAsync(guests.Select(g => g.Account)
                    .Concat(signUps.Where(s => s.Status == "approved").Select(s => s.Account)));
            }
            catch (InvalidOperationException error)
            {
                problem ??= error.Message;
            }
            return LobbySite.Dashboard(this, m_state, session.Csrf, signUps, guests, online, characters, done, problem,
                m_host.ConnectedCount, m_host.ServerMax);
        }

        async Task<LobbyHttp.Response> AdminActionAsync(LobbyHttp.Request request)
        {
            Session session = CurrentSession(request);
            if (session == null)
                return LobbyHttp.Response.Redirect("/admin");
            if (!CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(session.Csrf), Encoding.ASCII.GetBytes(request.Field("csrf"))))
                return LobbyHttp.Response.Html(LobbySite.Message(this, "Try that again", "That form was out of date. Go back to the admin page and try again."), 403);

            string account = request.Field("account").Trim().ToUpperInvariant();
            string identity = request.Field("id").Trim().ToUpperInvariant();
            string done = null, problem = null;
            switch (request.Path)
            {
                case "/admin/logout":
                    m_sessions.TryRemove(request.Cookies[CookieName], out _);
                    LobbyHttp.Response bye = LobbyHttp.Response.Redirect("/");
                    bye.Headers.Add(("Set-Cookie", $"{CookieName}=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0"));
                    return bye;
                case "/admin/setup":
                    (done, problem) = SetAdmin(request.Field("user").Trim(), request.Field("password"), request.Field("confirm"));
                    break;
                case "/admin/approve":
                    (done, problem) = await ApproveAsync(account, request.Field("from").Trim().ToUpperInvariant());
                    break;
                case "/admin/deny":
                    (done, problem) = await DecideAsync(account, "denied");
                    break;
                case "/admin/forget":
                    (done, problem) = await ForgetAsync(account);
                    break;
                case "/admin/kick":
                    await m_host.KickAsync(identity);
                    done = "Kicked. They can come back in.";
                    break;
                case "/admin/ban":
                    await m_host.BanAsync(identity, true);
                    done = "Banned: they're out, and can't come back in.";
                    break;
                case "/admin/unban":
                    await m_host.BanAsync(identity, false);
                    done = "Unbanned.";
                    break;
                case "/admin/cohost":
                {
                    bool on = request.Field("on") == "1";
                    string tabs = string.Join(",", LobbyHost.AllTabs.Split(',').Where(t => request.Field("tab_" + t) == "1"));
                    await m_host.CoHostAsync(identity, on, on ? tabs : null);
                    done = on ? "Co-host saved. They see the change at their next login." : "No longer a co-host.";
                    break;
                }
                case "/admin/reset":
                {
                    SignUp signUp = Find(account);
                    if (signUp == null)
                    {
                        problem = "There's no account called " + account + ".";
                        break;
                    }
                    string password = NewPassword();
                    await SetPasswordAsync(signUp, password);
                    Log.Write($"Admin page: new password for {account}");
                    return LobbyHttp.Response.Html(LobbySite.NewPassword(this, account, password));
                }
                case "/admin/settings":
                    (done, problem) = SaveSettings(request);
                    break;
                default:
                    return LobbyHttp.Response.Html(LobbySite.Message(this, "Not here", "There's no such admin action."), 404);
            }
            return LobbyHttp.Response.Html(await DashboardAsync(request, done, problem));
        }

        (string, string) SetAdmin(string user, string password, string confirm)
        {
            if (user.Length < 3 || user.Length > 24 || !user.All(char.IsLetterOrDigit))
                return (null, "Your admin name is 3 to 24 letters and numbers.");
            if (password.Length < 8 || password.Length > 64)
                return (null, "Your admin password needs 8 to 64 characters.");
            if (password != confirm)
                return (null, "The two passwords aren't the same.");
            byte[] salt = RandomNumberGenerator.GetBytes(16);
            m_lock.Wait();
            try
            {
                m_state.Admin = new AdminLogin
                {
                    User = user,
                    Salt = Convert.ToHexString(salt),
                    Hash = Convert.ToHexString(Rfc2898DeriveBytes.Pbkdf2(password, salt, AdminIterations, HashAlgorithmName.SHA256, 32)),
                };
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            Log.Write($"Admin page: admin login set ({user})");
            return ($"Saved. You can sign in as {user} at https://{Address}/admin from any device.", null);
        }

        static bool AdminPasswordMatches(AdminLogin admin, string password)
        {
            byte[] hash = Rfc2898DeriveBytes.Pbkdf2(password ?? "", Convert.FromHexString(admin.Salt), AdminIterations, HashAlgorithmName.SHA256, 32);
            return CryptographicOperations.FixedTimeEquals(hash, Convert.FromHexString(admin.Hash));
        }

        async Task<(string, string)> ApproveAsync(string account, string fromIdentity)
        {
            await m_lock.WaitAsync();
            try
            {
                SignUp signUp = Find(account);
                if (signUp == null)
                    return (null, $"There's no sign-up for {account}.");
                if (signUp.Status == "approved")
                    return ($"{account} is already in.", null);
                if (await m_host.Accounts.ExistsAsync(account))
                    return (null, $"There's already a game account called {account}. Turn this sign-up down and ask them to sign up with another name.");
                string moved = null;
                if (fromIdentity.Length > 0)
                {
                    LobbyHost.GuestView from = (await m_host.GuestsAsync())
                        .FirstOrDefault(g => g.Identity == fromIdentity && !g.Identity.StartsWith("ACCT-"));
                    if (from == null)
                        return (null, "That lobby friend isn't in the list any more.");
                    await m_host.Accounts.MoveAsync(from.Account, account, signUp.Salt, signUp.Verifier);
                    await m_host.MoveGuestAsync(from.Identity, account);
                    moved = from.Name;
                }
                else
                    await m_host.Accounts.CreateAsync(account, signUp.Salt, signUp.Verifier);
                signUp.Status = "approved";
                signUp.Decided = DateTime.UtcNow;
                SaveState();
                Log.Write($"Admin page: let {account} in{(moved != null ? " with " + moved + "'s characters" : "")}");
                return ($"{account} is in{(moved != null ? ", with " + moved + "'s characters" : "")}. They can join now.", null);
            }
            finally
            {
                m_lock.Release();
            }
        }

        async Task<(string, string)> DecideAsync(string account, string status)
        {
            await m_lock.WaitAsync();
            try
            {
                SignUp signUp = Find(account);
                if (signUp == null)
                    return (null, $"There's no sign-up for {account}.");
                if (signUp.Status == "approved")
                    return (null, $"{account} is already in. Ban them instead.");
                signUp.Status = status;
                signUp.Decided = DateTime.UtcNow;
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            Log.Write($"Admin page: turned down {account}");
            return ($"Turned down {account}.", null);
        }

        async Task<(string, string)> ForgetAsync(string account)
        {
            await m_lock.WaitAsync();
            try
            {
                SignUp signUp = Find(account);
                if (signUp == null || signUp.Status == "approved")
                    return (null, "Only sign-ups that aren't in can be forgotten.");
                m_state.SignUps.Remove(signUp);
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            return ($"Forgot {account}'s sign-up: the name is free again.", null);
        }

        (string, string) SaveSettings(LobbyHttp.Request request)
        {
            int max = int.TryParse(request.Field("max"), out int n) ? Math.Clamp(n, 2, 100) : m_state.MaxPlayers;
            string name = Tidy(request.Field("name"), 40);
            m_lock.Wait();
            try
            {
                m_state.MaxPlayers = max;
                if (name.Length > 0)
                    m_state.Name = name;
                SaveState();
            }
            finally
            {
                m_lock.Release();
            }
            m_host.ServerMax = max;
            return ("Settings saved.", null);
        }

        // ---- Helpers -------------------------------------------------------------------

        SignUp Find(string account) =>
            m_state.SignUps.FirstOrDefault(s => s.Account.Equals(account, StringComparison.OrdinalIgnoreCase));

        bool TooMany(string key, int limit, TimeSpan window)
        {
            if (!m_events.TryGetValue(key, out List<DateTime> times))
                return false;
            lock (times)
            {
                times.RemoveAll(t => DateTime.UtcNow - t > window);
                return times.Count >= limit;
            }
        }

        void Note(string key)
        {
            List<DateTime> times = m_events.GetOrAdd(key, _ => new List<DateTime>());
            lock (times)
                times.Add(DateTime.UtcNow);
            if (m_events.Count > 5000)
                foreach (string old in m_events.Keys.Take(1000).ToList())
                    m_events.TryRemove(old, out _);
        }

        static string Tidy(string text, int length) =>
            new string((text ?? "").Where(c => !char.IsControl(c)).Take(length).ToArray()).Trim();

        static string NewPassword()
        {
            const string letters = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
            return new string(Enumerable.Range(0, 10).Select(_ => letters[RandomNumberGenerator.GetInt32(letters.Length)]).ToArray());
        }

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
                Log.Write($"Couldn't read {m_statePath} ({error.Message}); starting with no sign-ups");
            }
            state ??= new State();
            state.SignUps ??= new List<SignUp>();
            if (string.IsNullOrWhiteSpace(state.Name))
                state.Name = "Wild Cards of Azeroth";
            if (string.IsNullOrWhiteSpace(state.Download))
                state.Download = DefaultDownload;
            return state;
        }

        void SaveState()
        {
            Directory.CreateDirectory(Path.GetDirectoryName(m_statePath));
            string temp = m_statePath + "." + Environment.ProcessId + ".tmp";
            File.WriteAllText(temp, JsonSerializer.Serialize(m_state, new JsonSerializerOptions { WriteIndented = true }));
            File.Move(temp, m_statePath, true);
        }
    }
}

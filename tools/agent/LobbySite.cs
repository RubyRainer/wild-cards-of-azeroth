using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Text;

namespace WildCards.Agent
{
    // The server website's pages (LobbyServer serves them). Plain HTML and one
    // stylesheet, no scripts; everything a visitor typed goes through H().
    static class LobbySite
    {
        static readonly (string Key, string Name)[] Tabs =
        {
            ("players", "Players"), ("teleport", "Teleport"), ("items", "Items & gold"),
            ("cards", "Cards"), ("world", "World"), ("advanced", "Advanced commands"),
        };

        static string H(string text) => WebUtility.HtmlEncode(text ?? "");

        static string Date(DateTime utc) => utc == default ? "" : utc.ToLocalTime().ToString("MMM d, yyyy");

        static string Page(LobbyServer server, string title, string body, bool admin = false) => $$"""
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>{{(title == "Wild Cards of Azeroth" ? "" : H(title) + " · ")}}Wild Cards of Azeroth</title>
            <link rel="stylesheet" href="/site.css">
            </head>
            <body>
            <header class="hero{{(admin ? " small" : "")}}">
              <div class="bar">
                <a class="brand" href="/">Wild Cards <span>of Azeroth</span></a>
                <nav>{{(admin
                    ? "<a href=\"/admin\">Admin</a>"
                    : "<a href=\"/signup\">Sign up</a><a href=\"/account\">My account</a>")}}</nav>
              </div>
            </header>
            <main>
            {{body}}
            </main>
            <footer>
              <p>{{H(server.Address)}} · a Wild Cards of Azeroth world, run by its host on their own PC.</p>
              <p>An unofficial fan project. Not made or endorsed by Blizzard Entertainment. <a href="/admin">Admin</a></p>
            </footer>
            </body>
            </html>
            """;

        public static string Message(LobbyServer server, string title, string text) =>
            Page(server, title, $"""
                <section class="panel narrow">
                  <h1>{H(title)}</h1>
                  <p>{H(text)}</p>
                  <p><a class="btn secondary" href="/">Back to the start</a></p>
                </section>
                """);

        static string Notice(string done, string problem) =>
            (problem != null ? $"<p class=\"notice bad\">{H(problem)}</p>" : "")
            + (done != null ? $"<p class=\"notice ok\">{H(done)}</p>" : "");

        // ---- Players' pages ----------------------------------------------------------

        public static string Home(LobbyServer server, LobbyServer.State state, int online) =>
            Page(server, state.Name, $$"""
                <section class="intro">
                  <p class="status"><span class="dot on"></span>Server online · {{online}} playing now</p>
                  <h1>{{H(state.Name)}}</h1>
                  <p class="lead">Classic World of Warcraft 1.12.1 where every level up deals you cards. Pick your abilities from any class, build your character one card at a time, and play with friends.</p>
                  <p class="actions"><a class="btn" href="/signup">Sign up</a><a class="btn secondary" href="/account">Check my sign-up</a></p>
                </section>
                <section class="panel">
                  <h2>How to join</h2>
                  <ol class="steps">
                    <li><b>Get the game.</b> Download <a href="{{H(state.Download)}}">Wild Cards of Azeroth</a> and unzip it into a copy of your own World of Warcraft 1.12.1 folder. Start <code>WildCardsLauncher.exe</code>, press Install, then Play.</li>
                    <li><b>Sign up here</b> with an account name and a password.</li>
                    <li><b>Wait for the host to let you in.</b> Check on <a href="/account">My account</a>.</li>
                    <li><b>Join.</b> In the game, press Esc, then Wild Cards Lobby, then Join. Type <code>{{H(server.Address)}}</code>, your account name and your password.</li>
                  </ol>
                </section>
                """);

        public static string SignUpForm(LobbyServer server, string problem, string account, string discord, string note) =>
            Page(server, "Sign up", $$"""
                <section class="panel narrow">
                  <h1>Sign up</h1>
                  <p>The host looks at every sign-up and lets in people they know. Your account name and password are what you'll use in the game.</p>
                  {{Notice(null, problem)}}
                  <form method="post" action="/signup">
                    <label>Account name<input name="account" value="{{H(account)}}" maxlength="16" autocomplete="username" required></label>
                    <p class="hint">3 to 16 letters and numbers.</p>
                    <label>Password<input name="password" type="password" maxlength="16" autocomplete="new-password" required></label>
                    <label>Password again<input name="confirm" type="password" maxlength="16" autocomplete="new-password" required></label>
                    <p class="hint">6 to 16 characters. Capitals don't matter in the game.</p>
                    <label>Discord name <span class="optional">(so the host knows who you are)</span><input name="discord" value="{{H(discord)}}" maxlength="40"></label>
                    <label>A note to the host <span class="optional">(who are you, who invited you?)</span><textarea name="note" maxlength="300" rows="3">{{H(note)}}</textarea></label>
                    <button class="btn" type="submit">Sign up</button>
                  </form>
                </section>
                """);

        public static string SignedUp(LobbyServer server, string account) =>
            Page(server, "Signed up", $$"""
                <section class="panel narrow">
                  <h1>Thanks, {{H(account)}}!</h1>
                  <p>The host will look at your sign-up soon. Check back on <a href="/account">My account</a> with your account name and password to see if you're in.</p>
                  <p>While you wait: <a href="/">get the game ready</a>.</p>
                </section>
                """);

        public static string AccountForm(LobbyServer server, string problem, string account) =>
            Page(server, "My account", $$"""
                <section class="panel narrow">
                  <h1>My account</h1>
                  <p>See whether the host has let you in, or change your password.</p>
                  {{Notice(null, problem)}}
                  <form method="post" action="/account">
                    <label>Account name<input name="account" value="{{H(account)}}" maxlength="16" autocomplete="username" required></label>
                    <label>Password<input name="password" type="password" maxlength="16" autocomplete="current-password" required></label>
                    <button class="btn" type="submit">Check</button>
                  </form>
                </section>
                """);

        public static string AccountStatus(LobbyServer server, LobbyServer.SignUp signUp, string characters, string problem)
        {
            string status = signUp.Status switch
            {
                "approved" => $"""
                    <p class="notice ok">You're in! Join from the game: press Esc, then Wild Cards Lobby, then Join. Type <code>{H(server.Address)}</code>, your account name and your password.</p>
                    {(string.IsNullOrEmpty(characters) ? "" : $"<p>Your characters: {H(characters)}</p>")}
                    """,
                "denied" => "<p class=\"notice bad\">The host turned down your sign-up.</p>",
                _ => $"<p class=\"notice\">Waiting for the host. You signed up on {Date(signUp.Created)}; check back later.</p>",
            };
            return Page(server, "My account", $$"""
                <section class="panel narrow">
                  <h1>{{H(signUp.Account)}}</h1>
                  {{status}}
                  {{Notice(null, problem)}}
                  <h2>Change your password</h2>
                  <form method="post" action="/account/password">
                    <input type="hidden" name="account" value="{{H(signUp.Account)}}">
                    <label>Current password<input name="password" type="password" maxlength="16" autocomplete="current-password" required></label>
                    <label>New password<input name="new" type="password" maxlength="16" autocomplete="new-password" required></label>
                    <label>New password again<input name="confirm" type="password" maxlength="16" autocomplete="new-password" required></label>
                    <button class="btn secondary" type="submit">Change password</button>
                  </form>
                </section>
                """);
        }

        // ---- The admin page -------------------------------------------------------------

        public static string AdminLogin(LobbyServer server, string problem) =>
            Page(server, "Admin", $$"""
                <section class="panel narrow">
                  <h1>Admin</h1>
                  {{Notice(null, problem)}}
                  <form method="post" action="/admin/login">
                    <label>Admin name<input name="user" maxlength="24" autocomplete="username" required></label>
                    <label>Password<input name="password" type="password" maxlength="64" autocomplete="current-password" required></label>
                    <button class="btn" type="submit">Sign in</button>
                  </form>
                </section>
                """, true);

        public static string NewPassword(LobbyServer server, string account, string password) =>
            Page(server, "New password", $$"""
                <section class="panel narrow">
                  <h1>New password for {{H(account)}}</h1>
                  <p>Send them this password. It isn't shown again; they can change it on My account.</p>
                  <p class="password">{{H(password)}}</p>
                  <p><a class="btn secondary" href="/admin">Back to the admin page</a></p>
                </section>
                """, true);

        public static string Dashboard(LobbyServer server, LobbyServer.State state, string csrf, List<LobbyServer.SignUp> signUps,
            List<LobbyHost.GuestView> guests, HashSet<string> online, Dictionary<string, string> characters,
            string done, string problem, int connected, int max)
        {
            string Csrf() => $"<input type=\"hidden\" name=\"csrf\" value=\"{H(csrf)}\">";
            string Button(string path, string label, string fields, string style = "secondary") =>
                $"<form method=\"post\" action=\"{path}\">{Csrf()}{fields}<button class=\"btn {style}\" type=\"submit\">{H(label)}</button></form>";
            string Hidden(string name, string value) => $"<input type=\"hidden\" name=\"{name}\" value=\"{H(value)}\">";
            string Chars(string account) => characters.TryGetValue(account ?? "", out string list) ? H(list) : "<span class=\"muted\">no characters yet</span>";

            StringBuilder body = new StringBuilder();
            body.Append($"""
                <section class="intro">
                  <p class="status"><span class="dot on"></span>Server online · {connected} of {max} playing · https://{H(server.Address)}</p>
                  <h1>Admin</h1>
                  {Notice(done, problem)}
                </section>
                """);

            if (state.Admin == null)
                body.Append($"""
                    <section class="panel">
                      <h2>Set up your admin login</h2>
                      <p>Pick a name and password for this page, so you can open it from your phone or another PC at https://{H(server.Address)}/admin.</p>
                      <form method="post" action="/admin/setup">{Csrf()}
                        <label>Admin name<input name="user" maxlength="24" autocomplete="username" required></label>
                        <label>Password<input name="password" type="password" maxlength="64" autocomplete="new-password" required></label>
                        <label>Password again<input name="confirm" type="password" maxlength="64" autocomplete="new-password" required></label>
                        <p class="hint">At least 8 characters.</p>
                        <button class="btn" type="submit">Save</button>
                      </form>
                    </section>
                    """);

            // Waiting sign-ups.
            List<LobbyServer.SignUp> pending = signUps.Where(s => s.Status == "pending").OrderBy(s => s.Created).ToList();
            List<LobbyHost.GuestView> lobbyFriends = guests.Where(g => !g.Identity.StartsWith("ACCT-")).OrderByDescending(g => g.LastJoin).ToList();
            body.Append($"<section class=\"panel\"><h2>Waiting to get in <span class=\"count\">{pending.Count}</span></h2>");
            if (pending.Count == 0)
                body.Append("<p class=\"muted\">No one is waiting.</p>");
            foreach (LobbyServer.SignUp s in pending)
            {
                StringBuilder options = new StringBuilder("<option value=\"\">New characters</option>");
                foreach (LobbyHost.GuestView friend in lobbyFriends)
                    options.Append($"<option value=\"{H(friend.Identity)}\">{H(friend.Name)}'s characters: {(characters.TryGetValue(friend.Account ?? "", out string c) ? H(c) : "none")}</option>");
                body.Append($"""
                    <article class="card">
                      <div class="card-head"><b class="name">{H(s.Account)}</b><span class="muted">signed up {Date(s.Created)}</span></div>
                      {(s.Discord.Length > 0 ? $"<p>Discord: <b>{H(s.Discord)}</b></p>" : "")}
                      {(s.Note.Length > 0 ? $"<blockquote>{H(s.Note)}</blockquote>" : "")}
                      <div class="row">
                        <form method="post" action="/admin/approve" class="grow">{Csrf()}{Hidden("account", s.Account)}
                          {(lobbyFriends.Count > 0 ? $"<label class=\"inline\">Start them with<select name=\"from\">{options}</select></label>" : "")}
                          <button class="btn" type="submit">Let in</button>
                        </form>
                        {Button("/admin/deny", "Turn down", Hidden("account", s.Account), "danger")}
                      </div>
                    </article>
                    """);
            }
            body.Append("</section>");

            // Players: server accounts that are in.
            List<LobbyServer.SignUp> approved = signUps.Where(s => s.Status == "approved").OrderBy(s => s.Account).ToList();
            body.Append($"<section class=\"panel\"><h2>Players <span class=\"count\">{approved.Count}</span></h2>");
            if (approved.Count == 0)
                body.Append("<p class=\"muted\">No one has been let in yet.</p>");
            foreach (LobbyServer.SignUp s in approved)
            {
                string identity = LobbyHost.AccountIdentity(s.Account);
                LobbyHost.GuestView guest = guests.FirstOrDefault(g => g.Identity == identity);
                bool playing = online.Contains(s.Account) || (guest?.Connected ?? false);
                bool banned = guest?.Banned ?? false;
                bool coHost = guest?.CoHost ?? false;
                HashSet<string> tabs = new HashSet<string>((guest?.Tabs ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries));
                string ticks = string.Join("", Tabs.Select(t =>
                    $"<label class=\"tick\"><input type=\"checkbox\" name=\"tab_{t.Key}\" value=\"1\"{(!coHost || tabs.Contains(t.Key) ? " checked" : "")}>{H(t.Name)}</label>"));
                body.Append($"""
                    <article class="card">
                      <div class="card-head">
                        <b class="name"><span class="dot {(banned ? "bad" : playing ? "on" : "off")}"></span>{H(s.Account)}</b>
                        {(coHost ? "<span class=\"badge\">Co-host</span>" : "")}{(banned ? "<span class=\"badge bad\">Banned</span>" : "")}
                        <span class="muted">{(playing ? "playing now" : guest != null ? "last joined " + Date(guest.LastJoin) : "hasn't joined yet")}</span>
                      </div>
                      {(s.Discord.Length > 0 ? $"<p>Discord: <b>{H(s.Discord)}</b></p>" : "")}
                      <p>Characters: {Chars(s.Account)}</p>
                      <div class="row">
                        {(playing && guest != null ? Button("/admin/kick", "Kick", Hidden("id", identity)) : "")}
                        {(guest == null ? "" : banned ? Button("/admin/unban", "Unban", Hidden("id", identity)) : Button("/admin/ban", "Ban", Hidden("id", identity), "danger"))}
                        {Button("/admin/reset", "New password", Hidden("account", s.Account))}
                      </div>
                      {(guest == null ? "<p class=\"hint\">Co-host and ban are here once they've joined once.</p>" : $"""
                      <details{(coHost ? " open" : "")}>
                        <summary>{(coHost ? "Co-host: what they can use" : "Make co-host")}</summary>
                        <form method="post" action="/admin/cohost">{Csrf()}{Hidden("id", identity)}{Hidden("on", "1")}
                          <p class="hint">Co-hosts get the GM Menu in game, with the tabs you tick here.</p>
                          <div class="ticks">{ticks}</div>
                          <button class="btn" type="submit">{(coHost ? "Save" : "Make co-host")}</button>
                        </form>
                        {(coHost ? Button("/admin/cohost", "Not a co-host any more", Hidden("id", identity) + Hidden("on", "0"), "danger") : "")}
                      </details>
                      """)}
                    </article>
                    """);
            }
            body.Append("</section>");

            if (lobbyFriends.Count > 0)
            {
                body.Append("<section class=\"panel\"><h2>Lobby-code friends</h2><p class=\"muted\">Friends who joined with a lobby code before your world was a server. When one of them signs up, pick their name under \"Start them with\" to give them these characters.</p>");
                foreach (LobbyHost.GuestView friend in lobbyFriends)
                    body.Append($"<article class=\"card slim\"><b>{H(friend.Name)}</b> <span class=\"muted\">last joined {Date(friend.LastJoin)}</span><p>Characters: {Chars(friend.Account)}</p></article>");
                body.Append("</section>");
            }

            List<LobbyServer.SignUp> denied = signUps.Where(s => s.Status == "denied").OrderByDescending(s => s.Decided).ToList();
            if (denied.Count > 0)
            {
                body.Append($"<section class=\"panel\"><h2>Turned down <span class=\"count\">{denied.Count}</span></h2>");
                foreach (LobbyServer.SignUp s in denied)
                    body.Append($"""
                        <article class="card slim">
                          <div class="card-head"><b class="name">{H(s.Account)}</b>{(s.Discord.Length > 0 ? $"<span class=\"muted\">Discord: {H(s.Discord)}</span>" : "")}</div>
                          {(s.Note.Length > 0 ? $"<blockquote>{H(s.Note)}</blockquote>" : "")}
                          <div class="row">{Button("/admin/approve", "Let in after all", Hidden("account", s.Account))}{Button("/admin/forget", "Forget (frees the name)", Hidden("account", s.Account), "danger")}</div>
                        </article>
                        """);
                body.Append("</section>");
            }

            string maxOptions = string.Join("", new[] { 5, 10, 20, 40 }.Union(new[] { state.MaxPlayers }).OrderBy(n => n)
                .Select(n => $"<option value=\"{n}\"{(n == state.MaxPlayers ? " selected" : "")}>{n} players</option>"));
            body.Append($"""
                <section class="panel">
                  <h2>Settings</h2>
                  <form method="post" action="/admin/settings">{Csrf()}
                    <label>World name (on the website and in the game)<input name="name" value="{H(state.Name)}" maxlength="40"></label>
                    <label>Players at once<select name="max">{maxOptions}</select></label>
                    <button class="btn" type="submit">Save settings</button>
                  </form>
                </section>
                """);
            if (state.Admin != null)
                body.Append($"""
                    <section class="panel">
                      <h2>Your admin login</h2>
                      <p>Signed in. You can sign in as <b>{H(state.Admin.User)}</b> at https://{H(server.Address)}/admin from any device.</p>
                      <details><summary>Change admin name or password</summary>
                        <form method="post" action="/admin/setup">{Csrf()}
                          <label>Admin name<input name="user" value="{H(state.Admin.User)}" maxlength="24" autocomplete="username" required></label>
                          <label>New password<input name="password" type="password" maxlength="64" autocomplete="new-password" required></label>
                          <label>New password again<input name="confirm" type="password" maxlength="64" autocomplete="new-password" required></label>
                          <button class="btn" type="submit">Save</button>
                        </form>
                      </details>
                      {Button("/admin/logout", "Sign out", "")}
                    </section>
                    """);
            return Page(server, "Admin", body.ToString(), true);
        }

        // ---- Style ---------------------------------------------------------------------------

        public const string Css = """
            :root {
              --bg: #120e0b; --panel: #1d1712; --panel-2: #241c15; --line: #4f3e27; --line-soft: #33281b;
              --gold: #e8c46a; --gold-deep: #b98a33; --text: #ece3d3; --muted: #a8998a;
              --ok: #5fc46b; --bad: #e0614f;
              --serif: Georgia, "Palatino Linotype", "Book Antiqua", serif;
              --sans: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
            }
            * { box-sizing: border-box; }
            html { background: var(--bg); }
            body { margin: 0; color: var(--text); font: 16px/1.55 var(--sans); background: radial-gradient(ellipse at top, #241a12 0%, var(--bg) 60%) fixed; }
            a { color: var(--gold); }
            code { font-family: ui-monospace, Consolas, monospace; background: #0d0a08; border: 1px solid var(--line-soft); border-radius: 4px; padding: 1px 6px; color: #f3dca0; }
            .hero { background: linear-gradient(180deg, rgba(10,7,5,.35), rgba(18,14,11,1)), url("/art/background.jpg") center 30% / cover no-repeat; min-height: 190px; }
            .hero.small { min-height: 96px; }
            .bar { max-width: 920px; margin: 0 auto; padding: 18px 16px; display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap; }
            .brand { font: 700 26px/1.1 var(--serif); color: var(--gold); text-decoration: none; text-shadow: 0 2px 10px #000; letter-spacing: .5px; }
            .brand span { color: var(--text); font-weight: 400; font-size: 18px; }
            nav { display: flex; gap: 18px; }
            nav a { color: var(--text); text-decoration: none; font-weight: 600; text-shadow: 0 1px 6px #000; }
            nav a:hover { color: var(--gold); }
            main { max-width: 920px; margin: -40px auto 0; padding: 0 16px 24px; }
            .intro { padding: 8px 4px 18px; }
            h1, h2 { font-family: var(--serif); color: var(--gold); font-weight: 700; line-height: 1.2; }
            h1 { font-size: 34px; margin: 6px 0 10px; }
            h2 { font-size: 22px; margin: 0 0 14px; }
            .lead { font-size: 18px; max-width: 680px; }
            .status { display: inline-flex; align-items: center; gap: 8px; margin: 0; padding: 4px 12px; border-radius: 999px; background: rgba(0,0,0,.45); border: 1px solid var(--line); font-size: 14px; }
            .dot { display: inline-block; width: 10px; height: 10px; border-radius: 50%; background: #6b6157; margin-right: 6px; }
            .dot.on { background: var(--ok); box-shadow: 0 0 8px var(--ok); }
            .dot.bad { background: var(--bad); }
            .panel { background: linear-gradient(180deg, var(--panel-2), var(--panel)); border: 1px solid var(--line); border-radius: 12px; padding: 22px; margin: 0 0 18px; box-shadow: 0 10px 30px rgba(0,0,0,.35); }
            .panel.narrow { max-width: 540px; margin-left: auto; margin-right: auto; }
            .steps { padding-left: 22px; margin: 0; }
            .steps li { margin: 0 0 10px; }
            .actions { display: flex; gap: 10px; flex-wrap: wrap; }
            form { margin: 0; }
            label { display: block; margin: 0 0 12px; font-weight: 600; font-size: 14px; color: #d9cdb9; }
            label.inline { display: inline-flex; align-items: center; gap: 8px; margin: 0; }
            input, select, textarea { display: block; width: 100%; margin-top: 5px; padding: 10px 12px; font: 16px var(--sans); color: var(--text); background: #0e0b08; border: 1px solid var(--line); border-radius: 8px; }
            label.inline select { width: auto; margin: 0; padding: 7px 10px; font-size: 14px; max-width: 360px; }
            input:focus, select:focus, textarea:focus { outline: none; border-color: var(--gold); box-shadow: 0 0 0 3px rgba(232,196,106,.18); }
            .hint { margin: -6px 0 12px; font-size: 13px; color: var(--muted); }
            .optional { font-weight: 400; color: var(--muted); }
            .btn { display: inline-block; padding: 10px 18px; font: 700 15px var(--sans); color: #1d1308; text-decoration: none; cursor: pointer; border: 1px solid #f3d98f; border-radius: 8px; background: linear-gradient(180deg, #f0cd70, var(--gold-deep)); box-shadow: 0 2px 0 #6e4f1b; }
            .btn:hover { filter: brightness(1.08); }
            .btn.secondary { color: var(--text); background: #2b2219; border-color: var(--line); box-shadow: none; }
            .btn.danger { color: #ffd9d2; background: #4a1f19; border-color: #7a3328; box-shadow: none; }
            .notice { padding: 10px 14px; border-radius: 8px; border: 1px solid var(--line); background: #17120d; }
            .notice.ok { border-color: #3c7a43; background: #142017; }
            .notice.bad { border-color: #7a3328; background: #24130f; }
            .count { display: inline-block; min-width: 26px; padding: 0 8px; margin-left: 6px; border-radius: 999px; background: #2e2419; border: 1px solid var(--line); font: 600 14px/24px var(--sans); color: var(--text); text-align: center; vertical-align: middle; }
            .muted { color: var(--muted); }
            .card { border: 1px solid var(--line-soft); border-radius: 10px; background: #18130e; padding: 14px 16px; margin: 0 0 12px; }
            .card.slim { padding: 10px 14px; }
            .card p { margin: 6px 0; }
            .card-head { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
            .name { font-size: 18px; display: inline-flex; align-items: center; }
            .badge { font-size: 12px; font-weight: 700; padding: 2px 8px; border-radius: 999px; background: #3a2d12; color: var(--gold); border: 1px solid #6e5422; }
            .badge.bad { background: #3a1712; color: #ffb3a6; border-color: #7a3328; }
            blockquote { margin: 8px 0; padding: 6px 12px; border-left: 3px solid var(--gold-deep); color: #d9cdb9; background: #120e0a; white-space: pre-wrap; }
            .row { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; margin-top: 10px; }
            .row .grow { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; }
            details { margin-top: 12px; }
            summary { cursor: pointer; color: var(--gold); font-weight: 600; }
            details form { margin-top: 10px; }
            .ticks { display: flex; flex-wrap: wrap; gap: 6px 16px; margin: 0 0 12px; }
            .tick { display: inline-flex; align-items: center; gap: 6px; margin: 0; font-weight: 500; }
            .tick input { width: auto; margin: 0; accent-color: var(--gold-deep); }
            .password { font: 700 26px ui-monospace, Consolas, monospace; letter-spacing: 2px; color: #f3dca0; background: #0d0a08; border: 1px solid var(--line); border-radius: 8px; padding: 12px 16px; display: inline-block; }
            footer { max-width: 920px; margin: 0 auto; padding: 8px 16px 32px; color: var(--muted); font-size: 13px; }
            footer p { margin: 4px 0; }
            @media (max-width: 560px) {
              h1 { font-size: 28px; }
              .panel { padding: 16px; }
              .brand { font-size: 22px; }
              label.inline { display: block; }
              label.inline select { width: 100%; max-width: none; margin-top: 5px; }
            }
            """;
    }
}

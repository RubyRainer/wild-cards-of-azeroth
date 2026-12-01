using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Numerics;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // Friends' accounts on the host's world. A friend always gets the same
    // account (named from their identity), so the characters they make stay
    // theirs; every join sets a fresh random password, which only the friend's
    // launcher ever sees. SRP6 verifier math as vmangos realmd checks it
    // (from Hordes of Azeroth's CoopAccounts).
    sealed class LobbyAccounts
    {
        const string NamePrefix = "WC";
        const int PasswordLength = 14;
        const string PasswordCharacters = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
        const string PrimeHex = "894B645E89E1535BBDAD5B8B290650530801B18EBFBF5E8FAB3C82872A3E9BB7";
        const int Generator = 7;
        const int SaltBytes = 32;

        readonly LobbyDb m_db;

        public LobbyAccounts(LobbyDb db)
        {
            m_db = db;
        }

        public static string AccountFor(string identity) =>
            NamePrefix + Convert.ToHexString(SHA256.HashData(Encoding.ASCII.GetBytes(identity))).Substring(0, 10);

        // The account for this identity, created if new, with a new password.
        public async Task<(string User, string Password)> IssueAsync(string identity)
        {
            string user = AccountFor(identity);
            while (true)
            {
                string password = Random(PasswordCharacters, PasswordLength);
                byte[] passHash = SHA1.HashData(Encoding.ASCII.GetBytes(user + ":" + password));
                byte[] salt = RandomNumberGenerator.GetBytes(SaltBytes);
                if (passHash[0] == 0 || salt[0] == 0)
                    continue;   // keep the big-endian forms the same length as realmd expects
                string verifier = Verifier(salt, passHash);
                string saltHex = Convert.ToHexString(salt);
                await m_db.QueryAsync("realmd",
                    $"INSERT INTO account (username, v, s, joindate) VALUES ('{user}', '{verifier}', '{saltHex}', NOW()) " +
                    $"ON DUPLICATE KEY UPDATE v = '{verifier}', s = '{saltHex}'; " +
                    "INSERT IGNORE INTO realmcharacters (realmid, acctid, numchars) SELECT realmlist.id, account.id, 0 FROM realmlist, account " +
                    $"WHERE account.username = '{user}'");
                return (user, password);
            }
        }

        // Co-hosts get GM level 4 on this world (the host has 6). vmangos reads
        // GM levels from account_access (RealmID -1: every realm) at login, so
        // a change shows after the player's next login.
        public Task SetGmLevelAsync(string user, int level)
        {
            string name = Clean(user);
            string sql = $"DELETE aa FROM account_access aa JOIN account a ON a.id = aa.id WHERE a.username = '{name}'; ";
            if (level > 0)
                sql += $"INSERT INTO account_access (id, gmlevel, RealmID) SELECT id, {level}, -1 FROM account WHERE username = '{name}';";
            return m_db.QueryAsync("realmd", sql);
        }

        public async Task<int> GmLevelAsync(string user)
        {
            string level = (await m_db.QueryAsync("realmd",
                $"SELECT COALESCE(MAX(aa.gmlevel), 0) FROM account a LEFT JOIN account_access aa ON aa.id = a.id WHERE a.username = '{Clean(user)}'")).Trim();
            return int.TryParse(level, out int gm) ? gm : 0;
        }

        // The character databases: the Wild Cards realm's, and the class realm's
        // (Wild Cards: Classes) when this world has one.
        bool? m_classRealm;

        async Task<string[]> CharacterDatabasesAsync()
        {
            if (m_classRealm == null)
            {
                string count = (await m_db.QueryAsync("realmd", "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'characters2'")).Trim();
                m_classRealm = count != "0";
            }
            return m_classRealm.Value ? new[] { "characters", "characters2" } : new[] { "characters" };
        }

        // Accounts with a character in the world right now (either realm).
        public async Task<HashSet<string>> OnlineAsync()
        {
            HashSet<string> online = new HashSet<string>();
            foreach (string database in await CharacterDatabasesAsync())
            {
                string rows = await m_db.QueryAsync(database,
                    "SELECT DISTINCT a.username FROM characters c JOIN realmd.account a ON a.id = c.account WHERE c.online = 1");
                online.UnionWith(rows.Split('\n', StringSplitOptions.RemoveEmptyEntries).Select(r => r.Trim().ToUpperInvariant()));
            }
            return online;
        }

        // ---- Accounts with a password the player chose (a server's sign-ups) -------

        // Account names a server accepts: 3-16 letters and digits (A-Z, 0-9).
        public static bool ValidName(string user) =>
            user != null && user.Length >= 3 && user.Length <= 16 && user.All(c => c < 128 && char.IsLetterOrDigit(c));

        // Passwords the game's login accepts: 6-16 characters, no spaces. The
        // game ignores case in passwords, so they're kept in capitals.
        public static bool ValidPassword(string password) =>
            password != null && password.Length >= 6 && password.Length <= 16 && password.All(c => c > ' ' && c < 127);

        public static (string Salt, string Verifier) MakeVerifier(string user, string password)
        {
            byte[] passHash = SHA1.HashData(Encoding.ASCII.GetBytes(user.ToUpperInvariant() + ":" + password.ToUpperInvariant()));
            while (true)
            {
                byte[] salt = RandomNumberGenerator.GetBytes(SaltBytes);
                if (salt[0] != 0)   // realmd sends the salt at its big-endian length
                    return (Convert.ToHexString(salt), Verifier(salt, passHash));
            }
        }

        public static bool PasswordMatches(string user, string password, string saltHex, string verifierHex)
        {
            if (string.IsNullOrEmpty(saltHex) || string.IsNullOrEmpty(verifierHex) || password == null)
                return false;
            byte[] passHash = SHA1.HashData(Encoding.ASCII.GetBytes(user.ToUpperInvariant() + ":" + password.ToUpperInvariant()));
            byte[] expected = Encoding.ASCII.GetBytes(Verifier(Convert.FromHexString(saltHex), passHash));
            return CryptographicOperations.FixedTimeEquals(expected, Encoding.ASCII.GetBytes(verifierHex.ToUpperInvariant()));
        }

        public async Task<bool> ExistsAsync(string user)
        {
            string count = (await m_db.QueryAsync("realmd", $"SELECT COUNT(*) FROM account WHERE username = '{Clean(user)}'")).Trim();
            return count != "0";
        }

        // A new account (fails if the name is taken), or an existing one with a
        // new password (SetPasswordAsync).
        public Task CreateAsync(string user, string salt, string verifier) =>
            m_db.QueryAsync("realmd",
                $"INSERT INTO account (username, v, s, joindate) VALUES ('{Clean(user)}', '{Hex(verifier)}', '{Hex(salt)}', NOW()); " +
                "INSERT IGNORE INTO realmcharacters (realmid, acctid, numchars) SELECT realmlist.id, account.id, 0 FROM realmlist, account " +
                $"WHERE account.username = '{Clean(user)}'");

        public Task SetPasswordAsync(string user, string salt, string verifier) =>
            m_db.QueryAsync("realmd", $"UPDATE account SET v = '{Hex(verifier)}', s = '{Hex(salt)}' WHERE username = '{Clean(user)}'");

        // A lobby friend's account (and its characters) taken over by a server
        // account: renamed, with the server account's password.
        public Task MoveAsync(string fromUser, string toUser, string salt, string verifier) =>
            m_db.QueryAsync("realmd",
                $"UPDATE account SET username = '{Clean(toUser)}', v = '{Hex(verifier)}', s = '{Hex(salt)}' WHERE username = '{Clean(fromUser)}'");

        // account -> its characters, "Name (level), ...".
        public async Task<Dictionary<string, string>> CharactersAsync(IEnumerable<string> users)
        {
            string list = string.Join(",", users.Select(u => $"'{Clean(u)}'").Distinct());
            Dictionary<string, string> result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            if (list.Length == 0)
                return result;
            foreach (string database in await CharacterDatabasesAsync())
            {
                // The class realm's characters say so: "Name (12, Classes)".
                string realm = database == "characters2" ? ", Classes" : "";
                string rows = await m_db.QueryAsync(database,
                    $"SELECT a.username, GROUP_CONCAT(CONCAT(c.name, ' (', c.level, '{realm})') ORDER BY c.level DESC SEPARATOR ', ') " +
                    $"FROM characters c JOIN realmd.account a ON a.id = c.account WHERE a.username IN ({list}) GROUP BY a.username");
                foreach (string row in rows.Split('\n', StringSplitOptions.RemoveEmptyEntries))
                {
                    string[] parts = row.Split('\t');
                    if (parts.Length != 2)
                        continue;
                    string account = parts[0].Trim();
                    result[account] = result.TryGetValue(account, out string before) ? before + ", " + parts[1].Trim() : parts[1].Trim();
                }
            }
            return result;
        }

        // Which GM Menu tabs a co-host may use (mangosd checks it for every
        // command they run): a comma list, or empty for none.
        public async Task SetCoHostTabsAsync(string user, string tabs)
        {
            string clean = new string((tabs ?? "").Where(c => (c >= 'a' && c <= 'z') || c == ',').ToArray());
            await m_db.QueryAsync("realmd",
                "CREATE TABLE IF NOT EXISTS wildcards_cohost (id INT UNSIGNED NOT NULL PRIMARY KEY, tabs VARCHAR(120) NOT NULL DEFAULT '') ENGINE=InnoDB; " +
                $"DELETE w FROM wildcards_cohost w JOIN account a ON a.id = w.id WHERE a.username = '{Clean(user)}'; " +
                (tabs == null ? "" : $"INSERT INTO wildcards_cohost (id, tabs) SELECT id, '{clean}' FROM account WHERE username = '{Clean(user)}';"));
        }

        static string Hex(string text) => new string((text ?? "").Where(Uri.IsHexDigit).ToArray()).ToUpperInvariant();

        static string Clean(string user) => new string((user ?? "").Where(char.IsLetterOrDigit).ToArray()).ToUpperInvariant();

        static string Verifier(byte[] saltBigEndian, byte[] passHash)
        {
            byte[] saltLittleEndian = saltBigEndian.Reverse().ToArray();
            byte[] x = SHA1.HashData(saltLittleEndian.Concat(passHash).ToArray());
            BigInteger exponent = new BigInteger(x, isUnsigned: true, isBigEndian: false);
            BigInteger prime = BigInteger.Parse("0" + PrimeHex, System.Globalization.NumberStyles.HexNumber);
            BigInteger verifier = BigInteger.ModPow(Generator, exponent, prime);
            return Convert.ToHexString(verifier.ToByteArray(isUnsigned: true, isBigEndian: true));
        }

        static string Random(string alphabet, int length) =>
            new string(Enumerable.Range(0, length).Select(_ => alphabet[RandomNumberGenerator.GetInt32(alphabet.Length)]).ToArray());
    }

    // The world's MariaDB through its own client (no driver to ship).
    sealed class LobbyDb
    {
        static readonly TimeSpan QueryTimeout = TimeSpan.FromSeconds(20);
        readonly AgentOptions m_options;

        public LobbyDb(AgentOptions options)
        {
            m_options = options;
        }

        public async Task<string> QueryAsync(string database, string sql)
        {
            ProcessStartInfo info = new ProcessStartInfo(m_options.MariaDbClient)
            {
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
            };
            foreach (string argument in new[] { "--skip-ssl", "-h", "127.0.0.1", "-P", m_options.DbPort.ToString(), "-u", "root", "-proot", "-N", "-B", database, "-e", sql })
                info.ArgumentList.Add(argument);
            using Process process = Process.Start(info);
            Task<string> output = process.StandardOutput.ReadToEndAsync();
            Task<string> error = process.StandardError.ReadToEndAsync();
            using CancellationTokenSource timeout = new CancellationTokenSource(QueryTimeout);
            try
            {
                await process.WaitForExitAsync(timeout.Token);
            }
            catch (OperationCanceledException)
            {
                process.Kill(true);
                throw new InvalidOperationException("The world's database didn't answer. Is your world running?");
            }
            if (process.ExitCode != 0)
                throw new InvalidOperationException("Database error: " + (await error).Trim());
            return await output;
        }
    }
}

using System;
using System.IO;
using System.Linq;
using BonkTelegraphs;

namespace HordesOfAzeroth.Launcher
{
    sealed class GameFolder
    {
        public string Root { get; }

        // The World of Warcraft 1.12.1 folder the game and the server's maps read (WoW.exe
        // and Data): Root itself when the launcher sits in (or below) a WoW folder, else
        // one found on this PC or chosen in the launcher, remembered in
        // WildCards\wow-folder.txt. Null until one is found. Wild Cards only reads it.
        public string WowRoot { get; private set; }
        public bool WowIsSeparate => WowRoot != null && !string.Equals(WowRoot, Root, StringComparison.OrdinalIgnoreCase);
        public string Data => GameFiles.Child(WowRoot ?? Root, "Data");
        public string WowExe => GameFiles.Child(WowRoot ?? Root, "WoW.exe");
        string WowFolderFile => Path.Combine(LauncherData, "wow-folder.txt");
        public string Config => Path.Combine(Root, "config");
        public string Server => Path.Combine(Root, "server");
        public string ServerRun => Path.Combine(Server, "run");
        public string ServerLogs => Path.Combine(Server, "logs");
        public string MariaDb => Path.Combine(Server, "mariadb");
        public string MariaDbData => Path.Combine(Server, "mariadb-data");
        public string LauncherData => Path.Combine(Root, "WildCards");
        public string VersionFile => Path.Combine(Root, "VERSION");
        public string LatestVersionFile => Path.Combine(ServerRun, "latest-version.txt");
        public string ConfigWtf => Path.Combine(Root, "WTF", "Config.wtf");
        public string OldAccount => Path.Combine(Root, "WTF", "Account", "PLAYER");
        public string OldSavedVariables => Path.Combine(OldAccount, "SavedVariables");
        public string GlueXml => Path.Combine(Root, "Interface", "GlueXML");
        public string AddOns => Path.Combine(Root, "Interface", "AddOns");
        // A development checkout plays the client built in client\ (tools\build-client.ps1),
        // with its settings in client\benilla-config, as play.bat does.
        public string ClientRoot => IsDevelopmentTree ? Path.Combine(Root, "client") : Root;
        public string ClientState => Path.Combine(ClientRoot, "benilla-config");
        public string ClientConfig => Path.Combine(ClientState, "config.toml");
        public string ClientAddOns => Path.Combine(ClientState, "AddOns");
        public string ClientSaved => Path.Combine(ClientState, "saved");
        public string ClientBindings => Path.Combine(ClientState, "bindings");
        public string ClientCache => Path.Combine(ClientState, "cache");
        public string ClientLog => Path.Combine(Root, "Logs", "client.log");

        GameFolder(string root)
        {
            Root = root;
            WowRoot = File.Exists(GameFiles.Child(root, "WoW.exe")) ? root : SavedWowFolder();
            if (WowRoot == null)
            {
                WowRoot = WowFolders.Search(root);
                if (WowRoot != null)
                    SaveWowFolder();
            }
        }

        // The launcher in a WoW folder (or a folder below it, as unzipped): the game is
        // installed into that WoW folder, as before 0.5.1. Anywhere else, the launcher's
        // own folder is the game's, and the WoW folder is found apart from it.
        public static GameFolder Find()
        {
            string start = AppDomain.CurrentDomain.BaseDirectory;
            for (DirectoryInfo dir = new DirectoryInfo(start); dir != null; dir = dir.Parent)
                if (File.Exists(GameFiles.Child(dir.FullName, "WoW.exe")))
                    return new GameFolder(dir.FullName.TrimEnd(Path.DirectorySeparatorChar));
            return new GameFolder(start.TrimEnd(Path.DirectorySeparatorChar));
        }

        string SavedWowFolder()
        {
            try
            {
                string saved = File.Exists(WowFolderFile) ? File.ReadAllText(WowFolderFile).Trim() : "";
                return WowFolders.IsWowFolder(saved) ? saved : null;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                return null;
            }
        }

        void SaveWowFolder()
        {
            try
            {
                Directory.CreateDirectory(LauncherData);
                File.WriteAllText(WowFolderFile, WowRoot);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
            }
        }

        // A folder chosen in the launcher (or one holding it, such as D:\Games when it
        // holds World of Warcraft): null when it's used, else what's wrong with it.
        public string UseWowFolder(string chosen)
        {
            string folder = WowFolders.IsWowFolder(chosen) ? chosen
                : Directory.Exists(chosen) ? Directory.GetDirectories(chosen).FirstOrDefault(WowFolders.IsWowFolder) : null;
            if (folder == null)
                return Loc.T("There's no WoW.exe and Data folder in {0}. Choose the World of Warcraft 1.12.1 folder itself.", chosen);
            if (!Installer.IsStockClientExe(GameFiles.Child(folder, "WoW.exe")))
                return Loc.T("Wild Cards of Azeroth needs the English World of Warcraft 1.12.1 (build 5875) WoW.exe.");
            WowRoot = Path.GetFullPath(folder).TrimEnd(Path.DirectorySeparatorChar);
            SaveWowFolder();
            return null;
        }

        public bool IsDevelopmentTree => Directory.Exists(Path.Combine(Root, ".git"));
        public bool HasClient => File.Exists(WowExe) && Directory.Exists(Data);

        public string GameExeName => Platform.IsWindows ? "WildCardsOfAzeroth.exe" : "WildCardsOfAzeroth.x86_64";

        public string GameExe => IsDevelopmentTree ? Path.Combine(ClientRoot, "target", "release", GameExeName) : Path.Combine(Root, GameExeName);

        public GameVersion InstalledVersion => GameVersion.ReadFile(VersionFile);
    }
}

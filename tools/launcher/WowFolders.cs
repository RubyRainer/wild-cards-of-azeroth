using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using BonkTelegraphs;

namespace HordesOfAzeroth.Launcher
{
    // Finding a World of Warcraft 1.12.1 folder for a Wild Cards install that lives in a
    // folder of its own: next to the Wild Cards folder first (D:\Games\Wild Cards beside
    // D:\Games\World of Warcraft), then the usual places on each drive. Wild Cards only
    // reads that folder (Data and WoW.exe); it never writes to it.
    static class WowFolders
    {
        // Blizzard's own patches are patch.MPQ and patch-2.MPQ; any other numbered or
        // lettered patch is a mod's (another server's client patch, say).
        static readonly Regex ModPatch = new Regex(@"^patch-([3-9]|[a-z])\.mpq$", RegexOptions.IgnoreCase);

        static readonly string[] SkippedTopFolders =
        {
            "Windows", "$Recycle.Bin", "System Volume Information", "ProgramData", "Recovery", "PerfLogs", "$WinREAgent", "MSOCache",
        };

        public static bool IsWowFolder(string folder)
        {
            if (string.IsNullOrEmpty(folder))
                return false;
            try
            {
                return File.Exists(GameFiles.Child(folder, "WoW.exe")) && Directory.Exists(GameFiles.Child(folder, "Data"));
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is ArgumentException || e is NotSupportedException || e is System.Security.SecurityException)
            {
                return false;
            }
        }

        // The best stock 1.12.1 folder found, or null. A clean one beats one with mods'
        // patches in it or a game installed into it (a source checkout, an older Wild
        // Cards install).
        public static string Search(string wildCardsRoot)
        {
            string best = null;
            int bestScore = int.MaxValue;
            HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (string candidate in Candidates(wildCardsRoot))
            {
                string full;
                try
                {
                    full = Path.GetFullPath(candidate).TrimEnd(Path.DirectorySeparatorChar);
                }
                catch (Exception e) when (e is ArgumentException || e is IOException || e is NotSupportedException || e is System.Security.SecurityException)
                {
                    continue;
                }
                if (!seen.Add(full) || !IsWowFolder(full) || !Installer.IsStockClientExe(GameFiles.Child(full, "WoW.exe")))
                    continue;
                int score = Score(full);
                if (score == 0)
                    return full;
                if (score < bestScore)
                {
                    best = full;
                    bestScore = score;
                }
            }
            return best;
        }

        static int Score(string folder)
        {
            int score = 0;
            try
            {
                if (Directory.EnumerateFiles(GameFiles.Child(folder, "Data"), "*.mpq", new EnumerationOptions { MatchCasing = MatchCasing.CaseInsensitive })
                    .Any(file => ModPatch.IsMatch(Path.GetFileName(file))))
                    score += 2;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                score += 2;
            }
            if (Directory.Exists(Path.Combine(folder, ".git")) || File.Exists(Path.Combine(folder, "WildCards", "install-steps.txt")))
                score += 1;
            return score;
        }

        static IEnumerable<string> Candidates(string wildCardsRoot)
        {
            // Inside and beside the Wild Cards folder, and beside its parent.
            DirectoryInfo root = new DirectoryInfo(wildCardsRoot);
            foreach (string folder in Children(root.FullName))
                yield return folder;
            if (root.Parent != null)
            {
                foreach (string folder in Children(root.Parent.FullName))
                    yield return folder;
                if (root.Parent.Parent != null)
                    foreach (string folder in Children(root.Parent.Parent.FullName))
                        yield return folder;
            }

            // Your own folders, two levels down (Desktop\WoW 1.12.1, Games\World of Warcraft).
            foreach (Environment.SpecialFolder special in new[] { Environment.SpecialFolder.UserProfile, Environment.SpecialFolder.Desktop, Environment.SpecialFolder.MyDocuments })
                foreach (string folder in TwoLevels(Environment.GetFolderPath(special)))
                    yield return folder;
            string downloads = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
            foreach (string folder in TwoLevels(downloads))
                yield return folder;

            // Each drive, two levels down (D:\World of Warcraft, C:\Games\WoW,
            // C:\Program Files (x86)\World of Warcraft).
            foreach (DriveInfo drive in Drives())
                foreach (string top in Children(drive.RootDirectory.FullName).Where(top => !SkippedTopFolders.Contains(Path.GetFileName(top), StringComparer.OrdinalIgnoreCase)))
                {
                    yield return top;
                    foreach (string folder in Children(top))
                        yield return folder;
                }
        }

        static IEnumerable<string> TwoLevels(string folder)
        {
            if (string.IsNullOrEmpty(folder))
                yield break;
            foreach (string child in Children(folder))
            {
                yield return child;
                foreach (string grandchild in Children(child))
                    yield return grandchild;
            }
        }

        static IEnumerable<DriveInfo> Drives()
        {
            DriveInfo[] drives;
            try
            {
                drives = DriveInfo.GetDrives();
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                yield break;
            }
            foreach (DriveInfo drive in drives)
            {
                bool usable;
                try
                {
                    usable = drive.IsReady && (drive.DriveType == DriveType.Fixed || drive.DriveType == DriveType.Removable);
                }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
                {
                    usable = false;
                }
                if (usable)
                    yield return drive;
            }
        }

        static IEnumerable<string> Children(string folder)
        {
            try
            {
                return Directory.GetDirectories(folder);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is ArgumentException || e is System.Security.SecurityException)
            {
                return Array.Empty<string>();
            }
        }
    }
}

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net.Http;
using BonkTelegraphs;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace HordesOfAzeroth.Launcher
{
    sealed class InstallProgress
    {
        public string Step;
        public string Detail;
        public double Fraction = -1;
        public bool Fixing;
    }

    sealed class FixTracker : IProgress<InstallProgress>
    {
        readonly IProgress<InstallProgress> m_progress;

        public FixTracker(IProgress<InstallProgress> progress)
        {
            m_progress = progress;
        }

        public bool FixedSomething { get; private set; }

        public void Report(InstallProgress value)
        {
            FixedSomething |= value.Fixing;
            m_progress.Report(value);
        }
    }

    sealed class Installer
    {
        public const string StockClientMd5 = "CCF83146DBB3D10EF826AA4DE178A5BE";
        const string LauncherPackage = "launcher";
        const string SpellEffectsPackage = "telegraphkit";
        const string SpellEffectsApplied = "spell-effects";
        const string RetiredPatchApplied = "retired-patch";
        const string VersionEntry = "VERSION";

        static readonly string[] SpellEffectFiles =
        {
            Path.Combine("Interface", "AddOns", "HordesOfAzeroth", "Textures", "ClassCrests.tga"),
            Path.Combine("Interface", "AddOns", "HordesOfAzeroth", "Textures", "PlayerFrameNoPower.tga"),
        };

        public static readonly string[] Steps =
        {
            Loc.Key("Download the game files"),
            Loc.Key("Set up the game"),
            Loc.Key("Build the card icons"),
        };

        readonly GameFolder m_folder;
        readonly OldWorld m_oldWorld;

        public Installer(GameFolder folder)
        {
            m_folder = folder;
            m_oldWorld = new OldWorld(folder);
        }

        // 0.5's own world is still on this PC (the update removes it).
        public bool HasOldWorld => m_oldWorld.Exists;

        // Where the update put the backup of 0.5's own world, if it had one.
        public string OldWorldBackup { get; private set; }

        string StateFile => Path.Combine(m_folder.LauncherData, "install-steps.txt");
        string PackagesFile => Path.Combine(m_folder.LauncherData, "packages.txt");
        string AppliedFile => Path.Combine(m_folder.LauncherData, "packages-applied.txt");
        string Downloads => Path.Combine(m_folder.LauncherData, "downloads");
        string PendingVersion => Path.Combine(m_folder.LauncherData, "VERSION.pending");

        void FinishVersion()
        {
            if (!File.Exists(PendingVersion))
                return;
            File.Copy(PendingVersion, m_folder.VersionFile, true);
            File.Delete(PendingVersion);
        }

        public HashSet<string> CompletedSteps =>
            new HashSet<string>((File.Exists(StateFile) ? File.ReadAllLines(StateFile) : new string[0]).Select(CurrentStepName));

        static readonly Dictionary<string, string> RenamedSteps = new Dictionary<string, string>
        {
            { "Patch the game", "Set up the game" },
            { "Build the spell effects", "Build the card icons" },
        };

        static string CurrentStepName(string step) => RenamedSteps.TryGetValue(step, out string renamed) ? renamed : step;

        public bool IsComplete => Steps.All(CompletedSteps.Contains);

        public static bool IsStockClient(GameFolder folder) => IsStockClientExe(folder.WowExe);

        public static bool IsStockClientExe(string exe)
        {
            if (!File.Exists(exe))
                return false;
            using (MD5 md5 = MD5.Create())
            using (FileStream stream = File.OpenRead(exe))
                return BitConverter.ToString(md5.ComputeHash(stream)).Replace("-", "") == StockClientMd5;
        }

        static readonly string RetireStep = Loc.Key("Back up and remove the old world");

        static readonly string[] PlainUpdateSteps =
        {
            Loc.Key("Download the update"),
            Loc.Key("Set up the game"),
            Loc.Key("Rebuild the card icons"),
        };

        // Updating from 0.5 first backs up and removes that version's own world.
        public string[] UpdateSteps => m_oldWorld.Exists ? new[] { RetireStep }.Concat(PlainUpdateSteps).ToArray() : PlainUpdateSteps;

        public static readonly string[] RepairSteps =
        {
            Loc.Key("Check the game files"),
            Loc.Key("Download the missing files"),
            Loc.Key("Set up the game"),
            Loc.Key("Rebuild the card icons"),
        };

        static readonly Dictionary<string, string> StepsInProgress = new Dictionary<string, string>
        {
            { "Check the game files", Loc.Key("Checking the game files") },
            { "Download the missing files", Loc.Key("Downloading the missing files") },
            { "Download the game files", Loc.Key("Downloading the game files") },
            { "Set up the game", Loc.Key("Setting up the game") },
            { "Build the card icons", Loc.Key("Building the card icons") },
            { "Back up and remove the old world", Loc.Key("Backing up and removing the old world") },
            { "Download the update", Loc.Key("Downloading the update") },
            { "Rebuild the card icons", Loc.Key("Rebuilding the card icons") },
        };

        public static string InProgress(string step) =>
            step != null && StepsInProgress.TryGetValue(step, out string doing) ? doing : step;

        public HashSet<string> ChangedPackages(Manifest manifest)
        {
            Dictionary<string, string> installed = InstalledPackages();
            return new HashSet<string>(manifest.Packages
                .Where(p => !installed.TryGetValue(p.Name, out string hash) || hash != p.ContentHash)
                .Select(p => p.Name));
        }

        public async Task<bool> UpdateAsync(Manifest manifest, IProgress<InstallProgress> progress, CancellationToken cancel)
        {
            RefuseDevelopmentTree();
            bool launcherChanged = LauncherOutdated(manifest);
            if (m_oldWorld.Exists)
            {
                progress.Report(new InstallProgress { Step = RetireStep });
                OldWorldBackup = await m_oldWorld.RetireAsync(detail => progress.Report(new InstallProgress { Step = RetireStep, Detail = detail }), cancel);
            }

            progress.Report(new InstallProgress { Step = PlainUpdateSteps[0] });
            await DownloadAsync(await PackagesToFetchAsync(manifest, true, false, _ => { }), MissingThirdParty(manifest), progress, PlainUpdateSteps[0], cancel);

            progress.Report(new InstallProgress { Step = PlainUpdateSteps[1] });
            SetUpGame(manifest);

            progress.Report(new InstallProgress { Step = PlainUpdateSteps[2] });
            if (!SpellEffectsBuilt())
                await BuildSpellEffectsAsync(cancel);
            FinishVersion();
            return launcherChanged;
        }

        public async Task<bool> RepairAsync(Manifest manifest, bool thorough, IProgress<InstallProgress> reporter, CancellationToken cancel)
        {
            if (m_folder.IsDevelopmentTree)
                return false;
            Directory.CreateDirectory(m_folder.LauncherData);
            FixTracker progress = new FixTracker(reporter);

            progress.Report(new InstallProgress { Step = RepairSteps[0] });
            Action<double> reportChecked = thorough
                ? fraction => progress.Report(new InstallProgress { Step = RepairSteps[0], Fraction = fraction })
                : (Action<double>)(_ => { });
            List<PackageEntry> packages = await PackagesToFetchAsync(manifest, false, thorough, reportChecked);
            List<ThirdPartyEntry> thirdParty = MissingThirdParty(manifest);
            if (packages.Count > 0 || thirdParty.Count > 0)
            {
                progress.Report(new InstallProgress { Step = RepairSteps[1], Fixing = true });
                await DownloadAsync(packages, thirdParty, progress, RepairSteps[1], cancel);
            }

            progress.Report(new InstallProgress { Step = RepairSteps[2] });
            SetUpGame(manifest);

            if (thorough || !SpellEffectsBuilt())
            {
                progress.Report(new InstallProgress { Step = RepairSteps[3], Fixing = true });
                await BuildSpellEffectsAsync(cancel);
            }
            FinishVersion();
            return progress.FixedSomething;
        }

        void RefuseDevelopmentTree()
        {
            if (m_folder.IsDevelopmentTree)
                throw new InvalidOperationException(Loc.T("This folder is a Wild Cards of Azeroth source checkout. Install the game into a separate copy of World of Warcraft 1.12.1 instead."));
        }

        public async Task InstallAsync(Manifest manifest, IProgress<InstallProgress> progress, CancellationToken cancel)
        {
            RefuseDevelopmentTree();
            Directory.CreateDirectory(m_folder.LauncherData);
            HashSet<string> done = CompletedSteps;
            foreach (string step in Steps)
            {
                if (done.Contains(step))
                    continue;
                progress.Report(new InstallProgress { Step = step });
                switch (Array.IndexOf(Steps, step))
                {
                    case 0: await DownloadAsync(await PackagesToFetchAsync(manifest, true, false, _ => { }), MissingThirdParty(manifest), progress, step, cancel); break;
                    case 1: SetUpGame(manifest); break;
                    case 2: await BuildSpellEffectsAsync(cancel); break;
                }
                File.AppendAllLines(StateFile, new[] { step });
            }
            FinishVersion();
        }

        public async Task<bool> RefreshLauncherBeforeResumingAsync(Manifest manifest, CancellationToken cancel)
        {
            if (!CompletedSteps.Contains(Steps[0]) || !LauncherOutdated(manifest))
                return false;
            await RefreshLauncherAsync(manifest, cancel);
            return true;
        }

        public bool LauncherOutdated(Manifest manifest)
        {
            PackageEntry launcher = manifest.Packages.FirstOrDefault(p => p.Name == "launcher");
            return launcher != null && !(InstalledPackages().TryGetValue(launcher.Name, out string hash) && hash == launcher.ContentHash);
        }

        public async Task RefreshLauncherAsync(Manifest manifest, CancellationToken cancel)
        {
            PackageEntry launcher = manifest.Packages.First(p => p.Name == "launcher");
            Dictionary<string, string> installed = InstalledPackages();
            string file = await FetchAsync(launcher.Url, launcher.Sha256, _ => { }, cancel);
            Unzip(file, m_folder.Root, false, PendingVersion);
            installed[launcher.Name] = launcher.ContentHash;
            WritePairs(PackagesFile, installed);
            File.Delete(file);
        }

        Task<List<PackageEntry>> PackagesToFetchAsync(Manifest manifest, bool includeLauncher, bool compareContents, Action<double> reportChecked)
        {
            Dictionary<string, string> installed = InstalledPackages();
            List<PackageEntry> packages = manifest.Packages.Where(p => includeLauncher || p.Name != LauncherPackage).ToList();
            return Task.Run(() =>
            {
                long total = Math.Max(1, packages.Sum(p => p.Files.Sum(f => f.Size)));
                long checkedBytes = 0;
                List<PackageEntry> fetch = new List<PackageEntry>();
                foreach (PackageEntry package in packages)
                {
                    bool current = installed.TryGetValue(package.Name, out string hash) && hash == package.ContentHash;
                    if (!current || (package.Name != LauncherPackage && package.Files.Any(f => !IsIntact(f, compareContents))))
                        fetch.Add(package);
                    checkedBytes += package.Files.Sum(f => f.Size);
                    reportChecked((double)checkedBytes / total);
                }
                return fetch;
            });
        }

        bool IsIntact(PackageFile file, bool compareContents)
        {
            string path = file.Path == VersionEntry && File.Exists(PendingVersion)
                ? PendingVersion
                : Path.Combine(m_folder.Root, file.Path.Replace('/', Path.DirectorySeparatorChar));
            FileInfo info = new FileInfo(path);
            return info.Exists && info.Length == file.Size && (!compareContents || Sha256(path) == file.Sha256);
        }

        List<ThirdPartyEntry> MissingThirdParty(Manifest manifest) => manifest.ThirdParty.Where(t => !ThirdPartyInstalled(t)).ToList();

        async Task DownloadAsync(List<PackageEntry> packages, List<ThirdPartyEntry> thirdParty, IProgress<InstallProgress> progress, string step, CancellationToken cancel)
        {
            Dictionary<string, string> installed = InstalledPackages();
            long total = packages.Sum(p => p.Size) + thirdParty.Sum(t => t.Size);
            long finished = 0;
            Action<long> report = bytes => progress.Report(new InstallProgress
            {
                Step = step,
                Detail = Loc.T("{0:0.0} of {1:0.0} MB", (finished + bytes) / 1048576.0, total / 1048576.0),
                Fraction = total > 0 ? (double)(finished + bytes) / total : 0,
            });

            foreach (ThirdPartyEntry item in thirdParty)
            {
                string file = await FetchAsync(item.Url, item.Sha256, report, cancel);
                if (item.CopyTo != null)
                    File.Copy(file, Path.Combine(m_folder.Root, item.CopyTo), true);
                else if (Platform.IsTarball(file))
                    await Task.Run(() => Platform.ExtractTarball(file, Path.Combine(m_folder.Root, item.UnzipTo ?? "."), item.StripTopFolder), cancel);
                else
                    Unzip(file, Path.Combine(m_folder.Root, item.UnzipTo ?? "."), item.StripTopFolder, null);
                File.Delete(file);
                finished += item.Size;
            }
            foreach (PackageEntry package in packages)
            {
                string file = await FetchAsync(package.Url, package.Sha256, report, cancel);
                Unzip(file, m_folder.Root, false, PendingVersion);
                installed[package.Name] = package.ContentHash;
                WritePairs(PackagesFile, installed);
                finished += package.Size;
                File.Delete(file);
            }
        }

        public Dictionary<string, string> InstalledPackages() => ReadPairs(PackagesFile);

        string InstalledHash(string package) => InstalledPackages().TryGetValue(package, out string hash) ? hash : "";

        Dictionary<string, string> AppliedPackages() => ReadPairs(AppliedFile);

        void MarkApplied(string package)
        {
            Dictionary<string, string> applied = AppliedPackages();
            applied[package] = InstalledHash(package);
            WritePairs(AppliedFile, applied);
        }

        void ForgetApplied(string package)
        {
            Dictionary<string, string> applied = AppliedPackages();
            if (applied.Remove(package))
                WritePairs(AppliedFile, applied);
        }

        static Dictionary<string, string> ReadPairs(string file)
        {
            Dictionary<string, string> pairs = new Dictionary<string, string>();
            if (File.Exists(file))
                foreach (string[] pair in File.ReadAllLines(file).Select(l => l.Split(new[] { '=' }, 2)).Where(p => p.Length == 2))
                    pairs[pair[0]] = pair[1];
            return pairs;
        }

        static void WritePairs(string file, Dictionary<string, string> pairs)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            File.WriteAllLines(file, pairs.Select(p => p.Key + "=" + p.Value));
        }

        bool ThirdPartyInstalled(ThirdPartyEntry item)
        {
            return item.CopyTo != null && File.Exists(Path.Combine(m_folder.Root, item.CopyTo));
        }

        public async Task<string> FetchAsync(string url, string sha256, Action<long> report, CancellationToken cancel)
        {
            Directory.CreateDirectory(Downloads);
            DeleteOldPartials();
            string name = Path.GetFileName(new Uri(url).AbsolutePath);
            string target = Path.Combine(Downloads, name);
            if (File.Exists(target))
            {
                if (Sha256(target) == sha256)
                    return target;
                File.Delete(target);
            }

            string local = UpdateCheck.LocalSource == null ? null : Path.Combine(UpdateCheck.LocalSource, name);
            if (local != null && File.Exists(local))
            {
                File.Copy(local, target, true);
                return CheckedDownload(target, name, sha256);
            }

            string partial = PartialPath(name, sha256);
            DeleteOtherPartials(name, partial);
            bool resuming = File.Exists(partial);
            await DownloadToTargetAsync(url, name, partial, target, report, cancel);
            if (resuming && Sha256(target) != sha256)
            {
                File.Delete(target);
                await DownloadToTargetAsync(url, name, partial, target, report, cancel);
            }
            return CheckedDownload(target, name, sha256);
        }

        async Task DownloadToTargetAsync(string url, string name, string partial, string target, Action<long> report, CancellationToken cancel)
        {
            try
            {
                await Mirror.TryEachAsync(url, cancel, source => Web.DownloadAsync(source, partial, report, cancel));
            }
            catch (Exception e) when (Web.IsProblem(e) && !cancel.IsCancellationRequested)
            {
                throw new InvalidOperationException(Loc.T("Couldn't download {0} ({1}). Check your connection and try again.", name, e.Message.TrimEnd('.')));
            }
            try
            {
                File.Move(partial, target, true);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                throw new InvalidOperationException(Loc.T("Couldn't write {0} ({1}).", name, e.Message.TrimEnd('.')), e);
            }
        }

        static string CheckedDownload(string target, string name, string sha256)
        {
            if (Sha256(target) != sha256)
            {
                File.Delete(target);
                throw new InvalidDataException(Loc.T("{0} didn't download correctly. Try again.", name));
            }
            return target;
        }

        string PartialPath(string name, string sha256) =>
            Path.Combine(Downloads, name + "." + sha256.Substring(0, Math.Min(16, sha256.Length)) + ".part");

        void DeleteOtherPartials(string name, string keep)
        {
            foreach (string stale in Directory.GetFiles(Downloads, name + ".*.part"))
                if (!string.Equals(stale, keep, StringComparison.OrdinalIgnoreCase))
                    TryDelete(stale);
        }

        static readonly TimeSpan PartialKeepTime = TimeSpan.FromDays(14);

        void DeleteOldPartials()
        {
            foreach (string partial in Directory.GetFiles(Downloads, "*.part"))
                if (DateTime.UtcNow - File.GetLastWriteTimeUtc(partial) > PartialKeepTime)
                    TryDelete(partial);
        }

        static void TryDelete(string path)
        {
            try
            {
                File.Delete(path);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
            }
        }

        static string Sha256(string path)
        {
            using (SHA256 sha = SHA256.Create())
            using (FileStream stream = File.OpenRead(path))
                return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
        }

        static readonly string RunningExe = Path.GetFullPath(Environment.ProcessPath);

        static string FreeOldName(string target)
        {
            string old = target + ".old";
            try
            {
                if (File.Exists(old))
                    File.Delete(old);
                return old;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                return target + "." + DateTime.UtcNow.Ticks + ".old";
            }
        }

        public static readonly string LauncherFileName = Platform.Exe("WildCardsLauncher");
        static readonly string[] RetiredLauncherNames = new string[0];

        public static void RemoveOldLauncher()
        {
            string folder = Path.GetDirectoryName(RunningExe);
            List<string> leftovers = new List<string> { RunningExe + ".old" };
            leftovers.AddRange(Directory.GetFiles(folder, Path.GetFileName(RunningExe) + ".*.old"));
            if (string.Equals(Path.GetFileName(RunningExe), LauncherFileName, StringComparison.OrdinalIgnoreCase))
                foreach (string retired in RetiredLauncherNames)
                {
                    leftovers.Add(Path.Combine(folder, retired));
                    leftovers.Add(Path.Combine(folder, retired + ".old"));
                }
            foreach (string leftover in leftovers)
                try
                {
                    if (File.Exists(leftover))
                        File.Delete(leftover);
                }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
                {
                }
        }

        static void Unzip(string zip, string targetDir, bool stripTopFolder, string versionTarget)
        {
            string root = Path.GetFullPath(targetDir).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
            using (ZipArchive archive = ZipFile.OpenRead(zip))
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string relative = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                    if (stripTopFolder)
                    {
                        int slash = relative.IndexOf(Path.DirectorySeparatorChar);
                        if (slash < 0)
                            continue;
                        relative = relative.Substring(slash + 1);
                    }
                    if (relative.Length == 0)
                        continue;
                    string target = versionTarget != null && relative == "VERSION" ? versionTarget : Path.GetFullPath(Path.Combine(root, relative));
                    if (target != versionTarget && !target.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException(Loc.T("{0} contains a path outside the game folder.", Path.GetFileName(zip)));
                    if (relative.EndsWith(Path.DirectorySeparatorChar.ToString()))
                    {
                        Directory.CreateDirectory(target);
                        continue;
                    }
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    if (string.Equals(target, RunningExe, StringComparison.OrdinalIgnoreCase) && File.Exists(target))
                    {
                        File.Move(target, FreeOldName(target));
                    }
                    entry.ExtractToFile(target, true);
                    Platform.MarkExecutableIfProgram(target);
                }
        }

        void SetUpGame(Manifest manifest)
        {
            GameConfig.EnsureDefaults(m_folder, manifest.RealmName);
            RemoveRetiredClientFiles();
            RemoveRetiredPatch();
        }

        void RemoveRetiredPatch()
        {
            Dictionary<string, string> applied = AppliedPackages();
            // A WoW folder apart from the game's is only read, never changed.
            if (m_folder.IsDevelopmentTree || m_folder.WowIsSeparate || !Directory.Exists(m_folder.Data) || applied.ContainsKey(RetiredPatchApplied))
                return;
            string retired = GameFiles.Child(m_folder.Data, Kit.RetiredPatchName);
            if (File.Exists(retired))
                TryDelete(() => File.Delete(retired));
            applied[RetiredPatchApplied] = Kit.RetiredPatchName;
            WritePairs(AppliedFile, applied);
        }

        static readonly string[] RetiredClientFiles =
        {
            "VanillaFixes.exe", "VfPatcher.dll", "dlls.txt", "dlls.txt.cache", "d3d9.dll", "dxvk.conf",
            "HordesOfAzeroth.dxvk-cache", "HordesOfAzeroth_d3d9.log", "VanillaFixes_d3d9.log",
            "ClassicAPI.dll", "HordesOfAzerothClientFix.dll", "HordesOfAzerothClientFix.dll.old", "vcruntime140.dll",
            "config/client-patches.json", "Logs/HordesOfAzerothClientFix.log",
        };
        static readonly string[] RetiredClientFolders = { "mods/wow_turbo" };
        // Packages no release ships any more (0.6 dropped the server and its world).
        static readonly string[] RetiredPackages =
        {
            "client-fix", "client-runtime", "wow-turbo",
            "server", "extractors", "config", "base-db", "migrations", "world-db",
        };

        void RemoveRetiredClientFiles()
        {
            if (m_folder.IsDevelopmentTree || !Platform.IsWindows)
                return;
            foreach (string file in RetiredClientFiles)
                TryDelete(() => File.Delete(Path.Combine(m_folder.Root, file.Replace('/', Path.DirectorySeparatorChar))));
            foreach (string folder in RetiredClientFolders)
            {
                string path = Path.Combine(m_folder.Root, folder.Replace('/', Path.DirectorySeparatorChar));
                if (Directory.Exists(path))
                    TryDelete(() => Directory.Delete(path, true));
            }
            string mods = Path.Combine(m_folder.Root, "mods");
            if (Directory.Exists(mods) && !Directory.EnumerateFileSystemEntries(mods).Any())
                TryDelete(() => Directory.Delete(mods));

            Dictionary<string, string> installed = InstalledPackages();
            if (RetiredPackages.Count(installed.Remove) > 0)
                WritePairs(PackagesFile, installed);
            foreach (string package in RetiredPackages)
                ForgetApplied(package);
        }

        static void TryDelete(Action delete)
        {
            try
            {
                delete();
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
            }
        }

        // Wild Cards: the addon's card icon table from this PC's SpellIcon.dbc
        // (CardIcons), in place of Hordes of Azeroth's spell effects patch.
        async Task BuildSpellEffectsAsync(CancellationToken cancel)
        {
            string root = m_folder.Root;
            string data = m_folder.Data;
            await Task.Run(() => CardIcons.Build(root, data), cancel);
            MarkSpellEffectsBuilt();
        }

        string SpellEffectsKey => "card-icons-1+" + InstalledHash("addon");

        string PlayerPatchesKey()
        {
            if (!Directory.Exists(m_folder.Data))
                return "";
            return string.Join(",", ClientData.NumberedPatches(m_folder.Data)
                .Where(name => !Kit.OwnPatches.Contains(name, StringComparer.OrdinalIgnoreCase))
                .Select(name => name.ToLowerInvariant() + ":" + new FileInfo(Path.Combine(m_folder.Data, name)).Length));
        }

        void MarkSpellEffectsBuilt()
        {
            Dictionary<string, string> applied = AppliedPackages();
            applied[SpellEffectsApplied] = SpellEffectsKey;
            WritePairs(AppliedFile, applied);
        }

        bool SpellEffectsBuilt()
        {
            if (!File.Exists(CardIcons.TargetFile(m_folder.Root)))
                return false;
            if (AppliedPackages().TryGetValue(SpellEffectsApplied, out string built))
                return built == SpellEffectsKey;
            return false;
        }
    }
}

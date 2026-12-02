using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace HordesOfAzeroth.Launcher
{
    // WildCards\launcher.ini. Settings older launchers wrote (monster paths, run data,
    // server mode) are read past and dropped on the next save.
    sealed class LauncherSettings
    {
        readonly string m_path;

        public bool KeepInTray = true;   // hide the launcher in the tray while the game runs
        public bool UseDirectX12;
        public string NotesSeen = "";    // the newest version whose patch notes were opened

        LauncherSettings(string path)
        {
            m_path = path;
        }

        public static LauncherSettings Load(GameFolder folder)
        {
            LauncherSettings settings = new LauncherSettings(Path.Combine(folder.LauncherData, "launcher.ini"));
            if (!File.Exists(settings.m_path))
                return settings;
            Dictionary<string, string> values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (string[] pair in File.ReadAllLines(settings.m_path).Select(l => l.Split(new[] { '=' }, 2)).Where(p => p.Length == 2))
                values[pair[0].Trim()] = pair[1].Trim();
            if (values.TryGetValue("KeepInTray", out string tray))
                settings.KeepInTray = tray != "0";
            if (values.TryGetValue("UseDirectX12", out string directX12))
                settings.UseDirectX12 = directX12 == "1";
            if (values.TryGetValue("NotesSeen", out string seen))
                settings.NotesSeen = seen;
            return settings;
        }

        public void Save()
        {
            Directory.CreateDirectory(Path.GetDirectoryName(m_path));
            File.WriteAllLines(m_path, new[]
            {
                "KeepInTray=" + (KeepInTray ? "1" : "0"),
                "UseDirectX12=" + (UseDirectX12 ? "1" : "0"),
                "NotesSeen=" + NotesSeen,
            });
        }
    }
}

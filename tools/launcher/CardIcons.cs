using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using BonkTelegraphs;

namespace HordesOfAzeroth.Launcher
{
    // Wild Cards: the addon's spell icon table, built from this PC's own game
    // data. The 1.12 interface can't look up a spell's icon by id, so the
    // server sends each card's SpellIcon id and the addon maps it to a texture
    // path with this table. Derived from the player's client data, so it is
    // built here and never shipped (tools/build-wildcards-icons.py does the
    // same for a development tree).
    static class CardIcons
    {
        const string SourceFile = @"DBFilesClient\SpellIcon.dbc";
        public static string TargetFile(string root) => Path.Combine(root, "Interface", "AddOns", "WildCards", "WCIcons.lua");

        // dataDir: the World of Warcraft folder's Data, read straight from its MPQs
        // as the game sees them (patches first).
        public static void Build(string root, string dataDir)
        {
            byte[] data = null;
            if (Directory.Exists(dataDir))
                using (ClientData client = new ClientData(dataDir, Kit.OwnPatches))
                    data = client.Read(SourceFile);
            if (data == null)
                throw new InvalidOperationException(Loc.T("SpellIcon.dbc isn't in your World of Warcraft folder's Data (dbc.MPQ). Check that it is World of Warcraft 1.12.1."));
            if (data.Length < 20 || Encoding.ASCII.GetString(data, 0, 4) != "WDBC")
                throw new InvalidOperationException("SpellIcon.dbc isn't a DBC file.");
            int records = BitConverter.ToInt32(data, 4);
            int fields = BitConverter.ToInt32(data, 8);
            int recordSize = BitConverter.ToInt32(data, 12);
            int stringsAt = 20 + records * recordSize;

            List<(int Id, string Path)> icons = new List<(int, string)>();
            for (int i = 0; i < records; i++)
            {
                int at = 20 + i * recordSize;
                int id = BitConverter.ToInt32(data, at);
                int offset = fields > 1 ? BitConverter.ToInt32(data, at + 4) : 0;
                int start = stringsAt + offset;
                int end = Array.IndexOf(data, (byte)0, start);
                if (end <= start)
                    continue;
                icons.Add((id, Encoding.UTF8.GetString(data, start, end - start)));
            }

            StringBuilder lua = new StringBuilder();
            lua.Append("-- Built by the Wild Cards launcher from this PC's SpellIcon.dbc.\n");
            lua.Append("WC_ICONS = {\n");
            foreach ((int id, string path) in icons.OrderBy(i => i.Id))
                lua.Append("    [").Append(id).Append("] = \"").Append(path.Replace("\\", "\\\\").Replace("\"", "\\\"")).Append("\",\n");
            lua.Append("}\n");

            string target = TargetFile(root);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            File.WriteAllText(target, lua.ToString(), new UTF8Encoding(false));
        }
    }
}

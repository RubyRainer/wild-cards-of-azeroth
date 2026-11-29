using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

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
        public static string SourceFile(string root) => Path.Combine(root, "server", "data", "5875", "dbc", "SpellIcon.dbc");
        public static string TargetFile(string root) => Path.Combine(root, "Interface", "AddOns", "WildCards", "WCIcons.lua");

        public static void Build(string root)
        {
            string source = SourceFile(root);
            if (!File.Exists(source))
                throw new InvalidOperationException(Loc.T("SpellIcon.dbc is missing; the maps step reads it from your game files."));

            byte[] data = File.ReadAllBytes(source);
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

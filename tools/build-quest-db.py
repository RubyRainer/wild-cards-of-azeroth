"""Builds the quest helper's map of where every quest is done, from the world database.

    python tools/build-quest-db.py

For every quest: who takes it back (creatures, objects) and, objective by
objective, where it's done: the creatures to kill, the objects to use, the
creatures or objects an item drops from, and the places to explore. Then the
spawn points of all of those, as world coordinates (map, x, y in yards).

The addon (WCQuests.lua) reads the player's quest log by quest id (the
client's WC_GetQuestLogQuestID), and the client projects these points onto
the world map and the minimap, so nothing here comes from the game's own
files: it is the server's world database (VMaNGOS, GPL-2.0, with the Wild
Cards quests). Run it against the dev database (port 3307 by default, or
WC_DB_PORT) after the world changes, and commit what it writes:

  Interface/AddOns/WildCards/WCQuestDB.lua
"""

import os
import re
import subprocess
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONF = os.path.join(ROOT, "server", "run", "mangosd.conf")
MARIADB = os.path.join(ROOT, "server", "mariadb", "bin", "mariadb.exe")
OUT = os.path.join(ROOT, "Interface", "AddOns", "WildCards", "WCQuestDB.lua")

PATCH = 10            # the server's WowPatch: 1.12
GRID = 30             # spawn points closer than this (yards) count as one
MAX_POINTS = 40       # per creature or object and map
MAX_DROP_SOURCES = 8  # creatures (or objects) an objective's item is looked for on
MIN_DROP_CHANCE = 2   # percent; quest drops count by their size too


def database():
    text = open(CONF, encoding="utf-8").read()
    info = re.search(r'^WorldDatabase\.Info\s*=\s*"([^"]+)"', text, re.M).group(1).split(";")
    host, port, user, password, name = info
    port = os.environ.get("WC_DB_PORT", port)

    def query(sql):
        out = subprocess.run([MARIADB, "--skip-ssl", "-h", host, "-P", port, "-u", user, "-p" + password, name,
                              "-B", "-N", "-e", sql], capture_output=True, text=True, encoding="utf-8")
        if out.returncode:
            raise SystemExit(out.stderr)
        return [line.split("\t") for line in out.stdout.splitlines() if line]
    return query


def in_patch(table):
    return f"{table}.patch_min <= {PATCH} AND {table}.patch_max >= {PATCH}"


def latest(rows):
    """Rows keyed (entry, patch, ...): each entry's row for the newest patch up to PATCH."""
    best = {}
    for row in rows:
        entry, patch = int(row[0]), int(row[1])
        if patch <= PATCH and (entry not in best or patch > best[entry][0]):
            best[entry] = (patch, row[2:])
    return {entry: values for entry, (_, values) in best.items()}


def main():
    query = database()

    # ---- Quests and their objectives ------------------------------------------------
    quests = latest(query(
        "SELECT entry, patch, ReqCreatureOrGOId1, ReqCreatureOrGOId2, ReqCreatureOrGOId3, ReqCreatureOrGOId4,"
        " ReqItemId1, ReqItemId2, ReqItemId3, ReqItemId4 FROM quest_template"))

    enders = defaultdict(list)
    for creature, quest in query(f"SELECT id, quest FROM creature_involvedrelation WHERE {in_patch('creature_involvedrelation')}"):
        enders[int(quest)].append(("c", int(creature)))
    for obj, quest in query(f"SELECT id, quest FROM gameobject_involvedrelation WHERE {in_patch('gameobject_involvedrelation')}"):
        enders[int(quest)].append(("o", int(obj)))

    explore = defaultdict(list)
    for trigger, quest in query("SELECT id, quest FROM areatrigger_involvedrelation"):
        explore[int(quest)].append(int(trigger))
    triggers = {}
    for trigger, map_id, x, y, radius, box_x, box_y in query(
            "SELECT id, map_id, x, y, radius, box_x, box_y FROM areatrigger_template"):
        size = max(float(radius), float(box_x) / 2, float(box_y) / 2)
        triggers[int(trigger)] = (int(map_id), round(float(x)), round(float(y)), max(10, round(size)))

    # ---- Where quest items drop -----------------------------------------------------
    wanted_items = {int(v) for values in quests.values() for v in values[4:8] if int(v) > 0}
    item_list = ",".join(str(i) for i in sorted(wanted_items)) or "0"

    creature_loot = {}
    for entry, loot_id in latest(query("SELECT entry, patch, loot_id FROM creature_template")).items():
        if int(loot_id[0]) > 0:
            creature_loot.setdefault(int(loot_id[0]), []).append(entry)
    object_loot = {}
    for entry, (kind, loot_id) in latest(query("SELECT entry, patch, type, data1 FROM gameobject_template")).items():
        if int(kind) in (3, 25) and int(loot_id) > 0:   # chests and fishing holes
            object_loot.setdefault(int(loot_id), []).append(entry)

    drops = defaultdict(list)   # item -> [(chance, kind, entry)]
    for loot, item, chance in query(
            f"SELECT entry, item, ChanceOrQuestChance FROM creature_loot_template"
            f" WHERE item IN ({item_list}) AND mincountOrRef > 0 AND {in_patch('creature_loot_template')}"):
        for creature in creature_loot.get(int(loot), []):
            drops[int(item)].append((abs(float(chance)), "c", creature))
    for loot, item, chance in query(
            f"SELECT entry, item, ChanceOrQuestChance FROM gameobject_loot_template"
            f" WHERE item IN ({item_list}) AND mincountOrRef > 0 AND {in_patch('gameobject_loot_template')}"):
        for obj in object_loot.get(int(loot), []):
            drops[int(item)].append((abs(float(chance)), "o", obj))

    def item_sources(item):
        found = sorted(drops.get(item, []), key=lambda d: -d[0])
        # Items that only drop rarely: keep the best few anyway, so there's somewhere to look.
        keep = [d for d in found if d[0] >= MIN_DROP_CHANCE] or found[:3]
        return [(kind, entry) for _, kind, entry in keep[:MAX_DROP_SOURCES]]

    # ---- Each quest: enders, then its objectives in the quest log's order ----------
    # The log lists a quest's kills and uses (ReqCreatureOrGOId, "monster"/"object"),
    # its items ("item") and its exploration ("event"), each kind in the template's
    # order; the addon matches them by kind, so the order between kinds doesn't matter.
    out_quests = {}
    used = {"c": set(), "o": set()}
    for quest, values in sorted(quests.items()):
        objectives = []
        for target in values[0:4]:
            target = int(target)
            if target > 0:
                objectives.append(("m", [("c", target)]))
            elif target < 0:
                objectives.append(("o", [("o", -target)]))
        for item in values[4:8]:
            item = int(item)
            if item > 0:
                objectives.append(("i", item_sources(item)))
        for trigger in explore.get(quest, []):
            if trigger in triggers:
                objectives.append(("e", [("a", trigger)]))
        ends = enders.get(quest, [])
        if not ends and not objectives:
            continue
        for kind, entry in ends + [s for _, sources in objectives for s in sources]:
            if kind in used:
                used[kind].add(entry)
        out_quests[quest] = (ends, objectives)

    # ---- Spawn points ------------------------------------------------------------
    points = {"c": defaultdict(list), "o": defaultdict(list)}
    for row in query(f"SELECT id, id2, id3, id4, id5, map, position_x, position_y FROM creature WHERE {in_patch('creature')}"):
        ids = {int(v) for v in row[0:5] if int(v) > 0}
        for creature in ids & used["c"]:
            points["c"][creature].append((int(row[5]), float(row[6]), float(row[7])))
    for obj, map_id, x, y in query(f"SELECT id, map, position_x, position_y FROM gameobject WHERE {in_patch('gameobject')}"):
        if int(obj) in used["o"]:
            points["o"][int(obj)].append((int(map_id), float(x), float(y)))

    def reduce(spawns):
        by_map = defaultdict(dict)
        for map_id, x, y in spawns:
            cell = (round(x / GRID), round(y / GRID))
            by_map[map_id].setdefault(cell, (round(x), round(y)))
        kept = []
        for map_id in sorted(by_map):
            cells = sorted(by_map[map_id].values())
            step = max(1, -(-len(cells) // MAX_POINTS))
            kept += [(map_id, x, y) for x, y in cells[::step]]
        return kept

    spawn_text = {kind: {} for kind in points}
    for kind in points:
        for entry, spawns in points[kind].items():
            spawn_text[kind][entry] = ";".join(f"{m},{x},{y}" for m, x, y in reduce(spawns))

    # ---- Write -------------------------------------------------------------------
    def refs(sources):
        return ",".join(f"{kind}{entry}" for kind, entry in sources
                        if kind == "a" or entry in spawn_text[kind])

    lines = [
        "-- Wild Cards of Azeroth: where every quest is done, for the quest helper (WCQuests.lua).",
        "-- Built by tools/build-quest-db.py from the server's world database (VMaNGOS, GPL-2.0,",
        "-- with the Wild Cards quests). Don't edit: run the script again.",
        "--",
        "-- q[quest] = { ender refs, objective, ... }: a ref is c<creature>, o<object> or a<area>;",
        "-- an objective is <kind>:<refs>, kind m (kill), o (use), i (item), e (explore), in the",
        "-- quest log's order within each kind. c, o: spawn points \"map,x,y;...\" in world yards.",
        "-- a: places to explore, \"map,x,y,radius\".",
        "WC_QDB = { q = {}, c = {}, o = {}, a = {} }",
        "local q, c, o, a = WC_QDB.q, WC_QDB.c, WC_QDB.o, WC_QDB.a",
    ]
    used_triggers = set()
    for quest, (ends, objectives) in out_quests.items():
        parts = [refs(ends)] + [f"{kind}:{refs(sources)}" for kind, sources in objectives]
        used_triggers.update(entry for _, sources in objectives for kind, entry in sources if kind == "a")
        lines.append(f"q[{quest}]={{" + ",".join(f'"{p}"' for p in parts) + "}")
    for kind in ("c", "o"):
        for entry in sorted(spawn_text[kind]):
            if spawn_text[kind][entry]:
                lines.append(f'{kind}[{entry}]="{spawn_text[kind][entry]}"')
    for trigger in sorted(used_triggers):
        m, x, y, r = triggers[trigger]
        lines.append(f'a[{trigger}]="{m},{x},{y},{r}"')

    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    size = os.path.getsize(OUT)
    print(f"{len(out_quests)} quests, {len(spawn_text['c'])} creatures, {len(spawn_text['o'])} objects,"
          f" {len(used_triggers)} areas: {OUT} ({size / 1024:.0f} KB)")


if __name__ == "__main__":
    main()

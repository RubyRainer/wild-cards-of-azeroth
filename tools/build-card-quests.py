"""Builds the Wild Cards card quests from the world database.

    python tools/build-card-quests.py

Card Courier chains: a Card Courier in each starting area and beside the
flight master of ten zone hubs (two per level bracket, one per continent).
Each courier has a chain of three quests: slay two kinds of monster nearby,
bring back Torn Wild Cards they drop, then take the mended deck to a Card
Master (one in every capital, beside the Card Vendor), who pays a card pick.

Bounty boards beside the hub couriers hold two repeatable bounties each;
every third bounty a character turns in gives a card pick.

Zone finales: the last quest of each zone's big story also gives a pick.

The chains' monsters come from the database: creatures that are already some
quest's kill target, have loot, are normal (not elite) and live near the
courier at the bracket's levels, most common first. So run this against a
world database with the game's quests (the dev database, port 3307 by
default) and commit the migration it writes:

  server/core/sql/migrations/20261201100003_world.sql
"""

import math
import os
import re
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONF = os.path.join(ROOT, "server", "run", "mangosd.conf")
MARIADB = os.path.join(ROOT, "server", "mariadb", "bin", "mariadb.exe")
MIGRATION_ID = "20261201100003"
SQL = os.path.join(ROOT, "server", "core", "sql", "migrations", MIGRATION_ID + "_world.sql")

COURIER_FIRST = 990020      # creature entries, one per courier (each has its own chain)
CARD_MASTER = 990004
TORN_CARD = 990320
MENDED_DECK = 990321
BOARD = 990110              # gameobject: Card Bounties board
CHAIN_QUEST_FIRST = 990100  # chain n: 990100 + 3n + step
BOUNTY_QUEST_FIRST = 990200  # board n: 990200 + 2n + k
BOARD_GUID_FIRST = 4000501

# Starting areas: (place, anchor creature, the capital nearby)
STARTS = [
    ("Northshire Abbey", 197, "Stormwind"),
    ("Coldridge Valley", 658, "Ironforge"),
    ("Shadowglen", 2079, "Darnassus"),
    ("the Valley of Trials", 3143, "Orgrimmar"),
    ("Camp Narache", 2981, "Thunder Bluff"),
    ("Deathknell", 1568, "the Undercity"),
]
# Hubs: (place, zone, zone id, flight master, min level, max level)
HUBS = [
    ("Sentinel Hill", "Westfall", 40, 523, 10, 20),
    ("the Crossroads", "the Barrens", 17, 3615, 10, 20),
    ("Darkshire", "Duskwood", 10, 2409, 20, 30),
    ("Astranaar", "Ashenvale", 331, 4267, 20, 30),
    ("Refuge Pointe", "the Arathi Highlands", 45, 2835, 30, 40),
    ("Nijel's Point", "Desolace", 405, 6706, 30, 40),
    ("Aerie Peak", "the Hinterlands", 47, 8018, 40, 50),
    ("Gadgetzan", "Tanaris", 440, 7824, 40, 50),
    ("Chillwind Camp", "the Western Plaguelands", 28, 12596, 50, 60),
    ("Marshal's Refuge", "Un'Goro Crater", 490, 10583, 50, 60),
]
STARTING_ZONES = {197: 12, 658: 1, 2079: 141, 3143: 14, 2981: 215, 1568: 85}

# Zone finales: the end of a zone's big story (checked against the database).
FINALES = [
    (88, "Elwynn Forest: Princess Must Die!"), (291, "Dun Morogh: The Reports"), (2499, "Teldrassil: Oakenscowl"),
    (924, "Durotar: The Demon Seed"), (773, "Mulgore: Rite of Wisdom"), (411, "Tirisfal Glades: The Prodigal Lich Returns"),
    (166, "Westfall: The Defias Brotherhood"), (283, "Loch Modan: A Dark Threat Looms"), (4021, "The Barrens: Counterattack!"),
    (981, "Darkshore: The Tower of Althalaxx"), (91, "Redridge Mountains: Solomon's Law"), (1014, "Silverpine Forest: Arugal Must Die"),
    (1046, "Ashenvale: Raene's Cleansing"), (55, "Duskwood: Morbent Fel"), (550, "Hillsbrad Foothills: Battle of Hillsbrad"),
    (293, "Wetlands: Cleansing the Eye"), (1324, "Dustwallow Marsh: The Missing Diplomat"), (1189, "Thousand Needles: Safety First"),
    (646, "Stranglethorn Vale: Trol'kalar"), (1380, "Desolace: Khan Hratha"), (1381, "Desolace: Khan Hratha"),
    (1139, "Badlands: The Lost Tablets of Will"), (1428, "Swamp of Sorrows: Continued Threat"), (4267, "Feralas: Rise of the Silithid"),
    (32, "Tanaris: Rise of the Silithid"), (162, "Tanaris: Rise of the Silithid"), (2770, "Tanaris: Gahz'rilla"),
    (656, "Arathi Highlands: Summoning the Princess"), (2994, "The Hinterlands: Saving Sharpbeak"),
    (3962, "Un'Goro Crater: It's Dangerous to Go Alone"), (5237, "Western Plaguelands: Mission Accomplished!"),
    (5238, "Western Plaguelands: Mission Accomplished!"), (5242, "Felwood: A Final Blow"),
    (5128, "Winterspring: Words of the High Chief"), (5944, "Eastern Plaguelands: In Dreams"),
    (6502, "Burning Steppes: Drakefire Amulet"),
]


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


def q(text):
    return "'" + text.replace("\\", "\\\\").replace("'", "''") + "'"


def quest_xp(level):
    return int(round((level * level + level * 70 + 50) / 10.0)) * 10


def quest_money(level):
    return level * level * 4 + 50


def anchor(query, entry):
    rows = query(f"SELECT `map`, `position_x`, `position_y` FROM `creature` WHERE `id` = {entry} ORDER BY `guid` LIMIT 1")
    if not rows:
        raise SystemExit(f"creature {entry} has no spawn")
    return int(rows[0][0]), float(rows[0][1]), float(rows[0][2])


class World:
    """The spawns, creature templates and quest kill targets, loaded once."""

    def __init__(self, query):
        self.targets = set()
        for row in query("SELECT `ReqCreatureOrGOId1`, `ReqCreatureOrGOId2`, `ReqCreatureOrGOId3`, `ReqCreatureOrGOId4` FROM `quest_template`"):
            self.targets.update(int(v) for v in row if int(v) > 0)
        self.templates = {}
        for entry, patch, name, rank, flags, kind, loot, lo, hi in query(
                "SELECT `entry`, `patch`, `name`, `rank`, `npc_flags`, `type`, `loot_id`, `level_min`, `level_max` FROM `creature_template`"):
            entry, patch = int(entry), int(patch)
            if entry not in self.templates or patch > self.templates[entry][0]:
                self.templates[entry] = (patch, name, int(rank), int(flags), int(kind), int(loot), int(lo), int(hi))
        self.spawns = [(int(e), int(m), float(x), float(y)) for e, m, x, y in
                       query("SELECT `id`, `map`, `position_x`, `position_y` FROM `creature` WHERE `map` IN (0, 1)")]


def targets(world, where, radius, lo, hi, taken):
    """Common, normal quest-target monsters near `where` at levels lo..hi, most spawns first."""
    m, x, y = where
    counts = {}
    for entry, spawn_map, sx, sy in world.spawns:
        if spawn_map != m or (sx - x) ** 2 + (sy - y) ** 2 >= radius * radius or entry not in world.targets:
            continue
        template = world.templates.get(entry)
        if not template:
            continue
        _, name, rank, flags, kind, loot, level_min, level_max = template
        if rank != 0 or flags != 0 or kind in (8, 11, 12) or loot <= 0 or level_min < lo or level_max > hi:
            continue
        counts[entry] = counts.get(entry, 0) + 1
    picked, names = [], set()
    for entry, count in sorted(counts.items(), key=lambda kv: -kv[1]):
        name = world.templates[entry][1]
        if entry in taken or name in names or count < 6:
            continue
        picked.append((entry, name))
        names.add(name)
    return picked


def quest_row(entry, zone, min_level, level, title, details, objectives, offer, request, end_text,
              prev=0, next_in_chain=0, src_item=0, req_items=(), req_creatures=(), repeatable=False, xp_scale=1.0):
    cols = {
        "entry": entry, "patch": 0, "Method": 2, "ZoneOrSort": zone, "MinLevel": min_level, "MaxLevel": 0,
        "QuestLevel": level, "Type": 0, "QuestFlags": 8, "SpecialFlags": 1 if repeatable else 0,
        "PrevQuestId": prev, "NextQuestInChain": next_in_chain, "SrcItemId": src_item, "SrcItemCount": 1 if src_item else 0,
        "Title": q(title), "Details": q(details), "Objectives": q(objectives), "OfferRewardText": q(offer),
        "RequestItemsText": q(request), "EndText": q(end_text),
        "RewXP": int(quest_xp(level) * xp_scale), "RewOrReqMoney": int(quest_money(level) * xp_scale),
    }
    for i, (item, count) in enumerate(req_items, 1):
        cols[f"ReqItemId{i}"] = item
        cols[f"ReqItemCount{i}"] = count
    for i, (creature, count) in enumerate(req_creatures, 1):
        cols[f"ReqCreatureOrGOId{i}"] = creature
        cols[f"ReqCreatureOrGOCount{i}"] = count
    names = ", ".join(f"`{c}`" for c in cols)
    values = ", ".join(str(v) for v in cols.values())
    return f"INSERT INTO `quest_template` ({names}) VALUES ({values});"


def main():
    query = database()
    world = World(query)
    out = []
    add = out.append
    add("DROP PROCEDURE IF EXISTS add_migration;")
    add("DELIMITER ??")
    add("CREATE PROCEDURE `add_migration`()")
    add("BEGIN")
    add("DECLARE v INT DEFAULT 1;")
    add(f"SET v = (SELECT COUNT(*) FROM `migrations` WHERE `id`='{MIGRATION_ID}');")
    add("IF v = 0 THEN")
    add(f"INSERT INTO `migrations` VALUES ('{MIGRATION_ID}');")
    add("-- Add your query below.")
    add("")
    add("-- " + "-" * 98)
    add("-- Wild Cards of Azeroth: card quests (generated by tools/build-card-quests.py)")
    add("-- " + "-" * 98)
    add("-- Card Courier chains (slay, collect, deliver to a Card Master), bounty boards and zone finales.")
    add("")
    add("CREATE TABLE IF NOT EXISTS `wildcards_quest_pick` (")
    add("  `quest_id` mediumint(8) unsigned NOT NULL,")
    add("  `kind` tinyint(3) unsigned NOT NULL DEFAULT 0 COMMENT '0 zone finale, 1 Card Courier chain, 2 bounty (every third gives a pick)',")
    add("  `ability` tinyint(3) unsigned NOT NULL DEFAULT 0,")
    add("  `stat` tinyint(3) unsigned NOT NULL DEFAULT 0,")
    add("  `talent` tinyint(3) unsigned NOT NULL DEFAULT 0,")
    add("  `comment` varchar(120) NOT NULL DEFAULT '',")
    add("  PRIMARY KEY (`quest_id`)")
    add(") ENGINE=MyISAM DEFAULT CHARSET=utf8mb3 COLLATE=utf8mb3_general_ci;")
    add("DELETE FROM `wildcards_quest_pick`;")
    add(f"DELETE FROM `quest_template` WHERE `entry` BETWEEN {CHAIN_QUEST_FIRST} AND {BOUNTY_QUEST_FIRST + 99};")
    add(f"DELETE FROM `creature_questrelation` WHERE `quest` BETWEEN {CHAIN_QUEST_FIRST} AND {BOUNTY_QUEST_FIRST + 99};")
    add(f"DELETE FROM `creature_involvedrelation` WHERE `quest` BETWEEN {CHAIN_QUEST_FIRST} AND {BOUNTY_QUEST_FIRST + 99};")
    add(f"DELETE FROM `gameobject_questrelation` WHERE `quest` BETWEEN {CHAIN_QUEST_FIRST} AND {BOUNTY_QUEST_FIRST + 99};")
    add(f"DELETE FROM `gameobject_involvedrelation` WHERE `quest` BETWEEN {CHAIN_QUEST_FIRST} AND {BOUNTY_QUEST_FIRST + 99};")
    add(f"DELETE FROM `creature_loot_template` WHERE `item` = {TORN_CARD};")
    add("")

    # ---- Items ----
    add("-- ---- Quest items: Torn Wild Cards, and the mended deck for the Card Master ----")
    add("DROP TEMPORARY TABLE IF EXISTS `wc_item`;")
    add("CREATE TEMPORARY TABLE `wc_item` AS SELECT * FROM `item_template` WHERE `entry` = 4632 ORDER BY `patch` DESC LIMIT 1;")
    add("UPDATE `wc_item` SET `patch` = 0, `class` = 12, `subclass` = 0, `flags` = 0, `lock_id` = 0, `buy_price` = 0, `sell_price` = 0,")
    add("    `required_level` = 0, `item_level` = 1, `bonding` = 4, `min_money_loot` = 0, `max_money_loot` = 0, `quality` = 1;")
    add(f"DELETE FROM `item_template` WHERE `entry` IN ({TORN_CARD}, {MENDED_DECK});")
    add(f"UPDATE `wc_item` SET `entry` = {TORN_CARD}, `name` = 'Torn Wild Card', `display_id` = 31756, `max_count` = 20, `stackable` = 20,")
    add("    `description` = 'Half a card, still faintly glowing.';")
    add("INSERT INTO `item_template` SELECT * FROM `wc_item`;")
    add(f"UPDATE `wc_item` SET `entry` = {MENDED_DECK}, `name` = 'Mended Wild Deck', `display_id` = 31755, `max_count` = 1, `stackable` = 1,")
    add("    `description` = 'Bring it to a Card Master in any capital.';")
    add("INSERT INTO `item_template` SELECT * FROM `wc_item`;")
    add("DROP TEMPORARY TABLE IF EXISTS `wc_item`;")
    add("")

    # ---- NPCs ----
    add("-- ---- The Card Master: ends the chains, one in each capital beside the Card Vendor ----")
    add("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")
    add("CREATE TEMPORARY TABLE `wc_creature` AS SELECT * FROM `creature_template` WHERE `entry` = 14828 ORDER BY `patch` DESC LIMIT 1;")
    add(f"UPDATE `wc_creature` SET `entry` = {CARD_MASTER}, `patch` = 0, `name` = 'Card Master', `subname` = 'Wild Cards', `faction` = 35,")
    add("    `npc_flags` = 2, `gossip_menu_id` = 0, `level_min` = 60, `level_max` = 60, `script_name` = '', `ai_name` = '',")
    add("    `movement_type` = 0, `loot_id` = 0, `gold_min` = 0, `gold_max` = 0, `vendor_id` = 0, `trainer_id` = 0;")
    add(f"DELETE FROM `creature_template` WHERE `entry` = {CARD_MASTER};")
    add("INSERT INTO `creature_template` SELECT * FROM `wc_creature`;")
    add("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")
    add("DELETE FROM `creature` WHERE `guid` BETWEEN 990041 AND 990046;")
    add("INSERT INTO `creature` (`guid`, `id`, `map`, `position_x`, `position_y`, `position_z`, `orientation`, `spawntimesecsmin`, `spawntimesecsmax`, `wander_distance`, `health_percent`, `mana_percent`, `movement_type`, `spawn_flags`, `visibility_mod`, `patch_min`, `patch_max`)")
    add(f"SELECT r.`guid` + 30, {CARD_MASTER}, r.`map`, r.`position_x` + 3 * COS(r.`orientation` - PI() / 2), r.`position_y` + 3 * SIN(r.`orientation` - PI() / 2), r.`position_z`,")
    add("       r.`orientation`, 300, 300, 0, 100, 100, 0, 0, 0, 0, 10")
    add("FROM `creature` r WHERE r.`guid` BETWEEN 990011 AND 990016;")
    add("")

    couriers = [(place, anchor_entry, f"the {capital}" if not capital.startswith("the") else capital, None, 1, 8, 2)
                for place, anchor_entry, capital in STARTS]
    couriers += [(place, fm, zone, zone_id, lo, hi, lo) for place, zone, zone_id, fm, lo, hi in HUBS]

    add("-- ---- Card Couriers: each has its own chain ----")
    add(f"DELETE FROM `creature_template` WHERE `entry` BETWEEN {COURIER_FIRST} AND {COURIER_FIRST + 29};")
    add(f"DELETE FROM `creature` WHERE `guid` BETWEEN {COURIER_FIRST} AND {COURIER_FIRST + 19};")
    add("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")
    add("CREATE TEMPORARY TABLE `wc_creature` AS SELECT * FROM `creature_template` WHERE `entry` = 14849 ORDER BY `patch` DESC LIMIT 1;")
    add("UPDATE `wc_creature` SET `patch` = 0, `name` = 'Card Courier', `subname` = 'Wild Cards', `faction` = 35,")
    add("    `npc_flags` = 2, `gossip_menu_id` = 0, `level_min` = 55, `level_max` = 55, `script_name` = '', `ai_name` = '',")
    add("    `movement_type` = 0, `loot_id` = 0, `gold_min` = 0, `gold_max` = 0, `vendor_id` = 0, `trainer_id` = 0;")

    taken = set()
    chains, bounties, picks = [], [], []
    for n, (place, anchor_entry, area, zone_id, lo, hi, min_level) in enumerate(couriers):
        courier = COURIER_FIRST + n
        where = anchor(query, anchor_entry)
        start = zone_id is None
        found = targets(world, where, 260 if start else 900, lo, hi, taken)
        if len(found) < 2:
            found = targets(world, where, 450 if start else 1400, lo, hi + 2, taken)
        if len(found) < 2:
            raise SystemExit(f"{place}: not enough monsters to hunt ({found})")
        taken.update(e for e, _ in found[:2])
        add(f"UPDATE `wc_creature` SET `entry` = {courier};")
        add("INSERT INTO `creature_template` SELECT * FROM `wc_creature`;")
        side = "-" if start else "-"
        add("INSERT INTO `creature` (`guid`, `id`, `map`, `position_x`, `position_y`, `position_z`, `orientation`, `spawntimesecsmin`, `spawntimesecsmax`, `wander_distance`, `health_percent`, `mana_percent`, `movement_type`, `spawn_flags`, `visibility_mod`, `patch_min`, `patch_max`)")
        add(f"SELECT {courier}, {courier}, c.`map`, c.`position_x` + 4 * COS(c.`orientation` {side} 1.4), c.`position_y` + 4 * SIN(c.`orientation` {side} 1.4), c.`position_z`,")
        add(f"       c.`orientation`, 120, 120, 0, 100, 100, 0, 0, 0, 0, 10 FROM `creature` c WHERE c.`id` = {anchor_entry} ORDER BY c.`guid` LIMIT 1;")
        zone = zone_id if zone_id else STARTING_ZONES[anchor_entry]
        chains.append((n, courier, place, area, zone, min_level, lo, hi, found))
        if not start:
            more = targets(world, where, 1100, lo, hi, set(e for e, _ in found[:2])) or found
            bounties.append((len(bounties), anchor_entry, place, zone, lo, hi, (more + found)[:2]))
    add("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")
    add("")

    add("-- ---- The chains ----")
    for n, courier, place, area, zone, min_level, lo, hi, found in chains:
        (a, a_name), (b, b_name) = found[0], found[1]
        start = lo == 1
        level = (min_level + 3) if not start else 4
        kills = (8, 5) if start else (10, 6)
        torn = 6 if start else 8
        q1, q2, q3 = CHAIN_QUEST_FIRST + 3 * n, CHAIN_QUEST_FIRST + 3 * n + 1, CHAIN_QUEST_FIRST + 3 * n + 2
        add(f"-- {place}: {a_name} and {b_name}")
        add(quest_row(q1, zone, min_level, level, "Wild Cards: Card Sharks",
                      f"A deck of Wild Cards came apart over {place}, $N, and the cards blew all over. Now the {a_name} and {b_name} "
                      f"around here are fighting over the scraps. Thin them out before they rip up the rest, and I'll make it worth your while.",
                      f"Slay {kills[0]} {a_name} and {kills[1]} {b_name}, then return to the Card Courier at {place}.",
                      "That's thinned them out. Now for the part I really need your help with.",
                      "Are they thinned out yet?", "",
                      next_in_chain=q2, req_creatures=((a, kills[0]), (b, kills[1]))))
        add(quest_row(q2, zone, min_level, level + 1, "Wild Cards: Torn Cards",
                      f"Those brutes tore the cards in half and carry the pieces around like trophies. Bring me {torn} Torn Wild Cards "
                      f"from the {a_name} and {b_name} and I'll mend the deck.",
                      f"Bring {torn} Torn Wild Cards to the Card Courier at {place}.",
                      "Every last one. Give me a moment... there. Good as new, almost.",
                      "Have you found the torn cards?", "",
                      prev=q1, next_in_chain=q3, req_items=((TORN_CARD, torn),)))
        add(quest_row(q3, zone, min_level, level + 2, "Wild Cards: A Deck for the Card Master",
                      "The deck is whole again, and a Card Master will want to see it. There's one in every capital, beside the Card "
                      "Vendor and the Card Reader. Card Masters pay in cards, $N.",
                      "Bring the Mended Wild Deck to a Card Master in any capital.",
                      "A whole deck, mended by hand! The cards remember who saved them, $N. Choose one.",
                      "Is that a Wild Card deck?", "",
                      prev=q2, src_item=MENDED_DECK, req_items=((MENDED_DECK, 1),)))
        add(f"INSERT INTO `creature_questrelation` (`id`, `quest`) VALUES ({courier}, {q1}), ({courier}, {q2}), ({courier}, {q3});")
        add(f"INSERT INTO `creature_involvedrelation` (`id`, `quest`) VALUES ({courier}, {q1}), ({courier}, {q2}), ({CARD_MASTER}, {q3});")
        for creature in (a, b):
            add(f"INSERT IGNORE INTO `creature_loot_template` (`entry`, `item`, `ChanceOrQuestChance`, `groupid`, `mincountOrRef`, `maxcount`, `condition_id`, `patch_min`, `patch_max`) "
                f"SELECT `loot_id`, {TORN_CARD}, -45, 0, 1, 1, 0, 0, 10 FROM `creature_template` WHERE `entry` = {creature} AND `loot_id` > 0 ORDER BY `patch` DESC LIMIT 1;")
        picks.append((q3, 1, f"Card Courier: {place}"))
        add("")

    add("-- ---- Bounty boards: two repeatable bounties each, every third one a card pick ----")
    add(f"DELETE FROM `gameobject_template` WHERE `entry` = {BOARD} OR `entry` BETWEEN {BOARD + 1} AND {BOARD + 20};")
    add(f"DELETE FROM `gameobject` WHERE `guid` BETWEEN {BOARD_GUID_FIRST} AND {BOARD_GUID_FIRST + 19};")
    for n, anchor_entry, place, zone, lo, hi, found in bounties:
        board = BOARD + n
        add(f"-- {place}")
        add("DROP TEMPORARY TABLE IF EXISTS `wc_go`;")
        add("CREATE TEMPORARY TABLE `wc_go` AS SELECT * FROM `gameobject_template` WHERE `entry` = 2713 ORDER BY `patch` DESC LIMIT 1;")
        add(f"UPDATE `wc_go` SET `entry` = {board}, `patch` = 0, `name` = 'Card Bounties', `script_name` = '';")
        add("INSERT INTO `gameobject_template` SELECT * FROM `wc_go`;")
        add("INSERT INTO `gameobject` (`guid`, `id`, `map`, `position_x`, `position_y`, `position_z`, `orientation`,")
        add("    `rotation0`, `rotation1`, `rotation2`, `rotation3`, `spawntimesecsmin`, `spawntimesecsmax`, `animprogress`, `state`,")
        add("    `spawn_flags`, `visibility_mod`, `patch_min`, `patch_max`)")
        add(f"SELECT {BOARD_GUID_FIRST + n}, {board}, c.`map`, c.`position_x` + 7 * COS(c.`orientation` - 2.4), c.`position_y` + 7 * SIN(c.`orientation` - 2.4), c.`position_z`,")
        add("       c.`orientation`, 0, 0, SIN(c.`orientation` / 2), COS(c.`orientation` / 2), 30, 30, 100, 1, 0, 0, 0, 10")
        add(f"FROM `creature` c WHERE c.`id` = {anchor_entry} ORDER BY c.`guid` LIMIT 1;")
        for k, (creature, name) in enumerate(found[:2]):
            quest = BOUNTY_QUEST_FIRST + 2 * n + k
            level = lo + 4 + k
            add(quest_row(quest, zone, lo, level, f"Bounty: {name}",
                          f"WANTED: {name}, in any number, around {place}. Bounty paid at this board, again and again. "
                          "Card Masters say every third bounty earns a Wild Card.",
                          f"Slay 12 {name} near {place}.",
                          "Bounty paid. Come back for more.",
                          "", "", req_creatures=((creature, 12),), repeatable=True, xp_scale=0.45))
            add(f"INSERT INTO `gameobject_questrelation` (`id`, `quest`) VALUES ({board}, {quest});")
            add(f"INSERT INTO `gameobject_involvedrelation` (`id`, `quest`) VALUES ({board}, {quest});")
            picks.append((quest, 2, f"Bounty: {name} ({place})"))
    add("DROP TEMPORARY TABLE IF EXISTS `wc_go`;")
    add("")

    known = {int(r[0]) for r in query("SELECT DISTINCT `entry` FROM `quest_template` WHERE `entry` IN (" + ", ".join(str(e) for e, _ in FINALES) + ")")}
    for entry, comment in FINALES:
        if entry not in known:
            raise SystemExit(f"finale quest {entry} ({comment}) is not in the database")
        picks.append((entry, 0, f"Zone finale: {comment}"))

    add("-- ---- Card picks ----")
    add("INSERT INTO `wildcards_quest_pick` (`quest_id`, `kind`, `ability`, `stat`, `talent`, `comment`) VALUES")
    add(",\n".join(f"({quest}, {kind}, {0 if kind == 2 else 1}, 0, 0, {q(comment)})" for quest, kind, comment in picks) + ";")
    add("")
    add("-- End of migration.")
    add("END IF;")
    add("END??")
    add("DELIMITER ;")
    add("CALL add_migration();")
    add("DROP PROCEDURE IF EXISTS add_migration;")
    with open(SQL, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print(f"{len(chains)} chains, {len(bounties)} bounty boards, {len(FINALES)} finales -> {os.path.relpath(SQL, ROOT)}")
    for n, courier, place, area, zone, min_level, lo, hi, found in chains:
        print(f"  {place:24} {found[0][1]} / {found[1][1]}")
    for n, anchor_entry, place, zone, lo, hi, found in bounties:
        print(f"  bounties {place:15} " + " / ".join(name for _, name in found[:2]))


if __name__ == "__main__":
    main()

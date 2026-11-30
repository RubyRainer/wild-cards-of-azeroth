"""Builds the Wild Cards custom spells from tools/custom-spells.tsv.

    python tools/build-custom-spells.py

Every custom spell is a copy of an existing spell (`base`) with a new name,
description, school, resource, cost, cooldown, numbers and look. Kinds:
custom (an ability card), evolution (a card that fuses two others) and aura
(no card: monster affixes and the like, cast by the server). The `extra`
column sets any other spell_template columns, as `column=value;column=value`
(effect1=6;effectApplyAuraName1=138;durationIndex=21 ...); the client applies
the ones it shows. This writes:

  server/core/sql/migrations/20261201100000_world.sql
      the spell rows (spell_template), their ability cards (kind 2 custom,
      kind 4 evolution) and the evolutions (wildcards_evolution)
  client/crates/benilla-formats/src/spells/wildcards_spells.tsv
      the same rows for the client, which adds the spells to its catalog
      (SpellCatalog::add_wildcards_spells), so it can show and cast them

Run it after editing the TSV, then rebuild the client and apply the migration.
"""

import csv
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "tools", "custom-spells.tsv")
CREATURES = os.path.join(ROOT, "tools", "custom-creatures.tsv")
CLIENT = os.path.join(ROOT, "client", "crates", "benilla-formats", "src", "spells", "wildcards_spells.tsv")
MIGRATION_ID = "20261201100000"
SQL = os.path.join(ROOT, "server", "core", "sql", "migrations", MIGRATION_ID + "_world.sql")
CARD_BASE = {"custom": 1000, "evolution": 1050}

# spell_template's columns: `extra` may set any of these.
COLUMNS = set("""
entry build school category castUI dispel mechanic attributes attributesEx attributesEx2 attributesEx3 attributesEx4
stances stancesNot targets targetCreatureType requiresSpellFocus casterAuraState targetAuraState castingTimeIndex
recoveryTime categoryRecoveryTime interruptFlags auraInterruptFlags channelInterruptFlags procFlags procChance
procCharges maxLevel baseLevel spellLevel durationIndex powerType manaCost manCostPerLevel manaPerSecond
manaPerSecondPerLevel rangeIndex speed modelNextSpell stackAmount totem1 totem2 equippedItemClass
equippedItemSubClassMask equippedItemInventoryTypeMask effect1 effect2 effect3 effectDieSides1 effectDieSides2
effectDieSides3 effectBaseDice1 effectBaseDice2 effectBaseDice3 effectDicePerLevel1 effectDicePerLevel2
effectDicePerLevel3 effectRealPointsPerLevel1 effectRealPointsPerLevel2 effectRealPointsPerLevel3 effectBasePoints1
effectBasePoints2 effectBasePoints3 effectBonusCoefficient1 effectBonusCoefficient2 effectBonusCoefficient3
effectMechanic1 effectMechanic2 effectMechanic3 effectImplicitTargetA1 effectImplicitTargetA2 effectImplicitTargetA3
effectImplicitTargetB1 effectImplicitTargetB2 effectImplicitTargetB3 effectRadiusIndex1 effectRadiusIndex2
effectRadiusIndex3 effectApplyAuraName1 effectApplyAuraName2 effectApplyAuraName3 effectAmplitude1 effectAmplitude2
effectAmplitude3 effectMultipleValue1 effectMultipleValue2 effectMultipleValue3 effectChainTarget1 effectChainTarget2
effectChainTarget3 effectItemType1 effectItemType2 effectItemType3 effectMiscValue1 effectMiscValue2 effectMiscValue3
effectTriggerSpell1 effectTriggerSpell2 effectTriggerSpell3 effectPointsPerComboPoint1 effectPointsPerComboPoint2
effectPointsPerComboPoint3 spellVisual1 spellVisual2 spellIconId activeIconId spellPriority manaCostPercentage
startRecoveryCategory startRecoveryTime minTargetLevel maxTargetLevel maxAffectedTargets dmgClass preventionType
dmgMultiplier1 dmgMultiplier2 dmgMultiplier3 customFlags
""".split())


def extras(text, name):
    """`column=value;column=value` -> [(column, value)], checked against spell_template."""
    out = []
    for part in filter(None, (p.strip() for p in (text or "").split(";"))):
        column, _, value = part.partition("=")
        column, value = column.strip(), value.strip()
        if column not in COLUMNS:
            raise SystemExit(f"{name}: unknown spell_template column {column!r} in extra")
        float(value)    # numbers only
        out.append((column, value))
    return out


def q(text):
    return "'" + text.replace("\\", "\\\\").replace("'", "''") + "'"


def main():
    with open(SOURCE, encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))

    with open(SOURCE, encoding="utf-8") as f:
        text = f.read()
    with open(CLIENT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)

    out = []
    out.append("DROP PROCEDURE IF EXISTS add_migration;")
    out.append("DELIMITER ??")
    out.append("CREATE PROCEDURE `add_migration`()")
    out.append("BEGIN")
    out.append("DECLARE v INT DEFAULT 1;")
    out.append(f"SET v = (SELECT COUNT(*) FROM `migrations` WHERE `id`='{MIGRATION_ID}');")
    out.append("IF v = 0 THEN")
    out.append(f"INSERT INTO `migrations` VALUES ('{MIGRATION_ID}');")
    out.append("-- Add your query below.")
    out.append("")
    out.append("-- " + "-" * 98)
    out.append("-- Wild Cards of Azeroth: custom abilities and evolutions (generated by tools/build-custom-spells.py)")
    out.append("-- " + "-" * 98)
    out.append("")
    out.append("CREATE TABLE IF NOT EXISTS `wildcards_evolution` (")
    out.append("  `card_id` int(10) unsigned NOT NULL COMMENT 'The evolved card (kind 4)',")
    out.append("  `spell_a` mediumint(8) unsigned NOT NULL COMMENT 'Any rank of the first card it fuses',")
    out.append("  `spell_b` mediumint(8) unsigned NOT NULL COMMENT 'Any rank of the second card it fuses',")
    out.append("  PRIMARY KEY (`card_id`)")
    out.append(") ENGINE=MyISAM DEFAULT CHARSET=utf8mb3 COLLATE=utf8mb3_general_ci;")
    out.append("")
    out.append("DELETE FROM `spell_template` WHERE `entry` BETWEEN 60200 AND 60399;")
    out.append("DELETE FROM `wildcards_ability` WHERE `card_id` BETWEEN 1001 AND 1099;")
    out.append("DELETE FROM `wildcards_evolution`;")
    out.append("")

    # The creatures the summoning cards call: a copy of a creature with a
    # Wild Cards name and multipliers. A Wild Card summon fights at its
    # caster's level (WildCards::SummonLevel), so its stats grow with them.
    with open(CREATURES, encoding="utf-8", newline="") as f:
        creatures = list(csv.DictReader(f, delimiter="\t"))
    out.append("-- ---- Creatures the summoning cards call ----")
    out.append("DELETE FROM `creature_template` WHERE `entry` BETWEEN 990501 AND 990599;")
    for c in creatures:
        out.append(f"-- {c['comment']}")
        out.append("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")
        out.append(f"CREATE TEMPORARY TABLE `wc_creature` AS SELECT * FROM `creature_template` WHERE `entry` = {int(c['base'])} ORDER BY `patch` DESC LIMIT 1;")
        out.append(f"UPDATE `wc_creature` SET `entry` = {int(c['entry'])}, `patch` = 0, `name` = {q(c['name'])}, `subname` = '', "
                   "`level_min` = 1, `level_max` = 60, `faction` = 35, `npc_flags` = 0, `gossip_menu_id` = 0, `rank` = 0, `unit_class` = 1, "
                   f"`health_multiplier` = {float(c['health'])}, `damage_multiplier` = {float(c['damage'])}, `armor_multiplier` = {float(c['armor'])}, "
                   "`loot_id` = 0, `pickpocket_loot_id` = 0, `skinning_loot_id` = 0, `gold_min` = 0, `gold_max` = 0, `xp_multiplier` = 0, "
                   "`script_name` = '', `ai_name` = '', `spell_list_id` = 0, `equipment_id` = 0, `vendor_id` = 0, `trainer_id` = 0;")
        out.append("INSERT INTO `creature_template` SELECT * FROM `wc_creature`;")
    out.append("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")
    out.append("")

    counters = {"custom": 0, "evolution": 0, "aura": 0}
    for r in rows:
        sid = int(r["id"])
        base = int(r["base"])
        kind = r["kind"]
        if kind not in counters:
            raise SystemExit(f"{r['name']}: unknown kind {kind!r}")
        counters[kind] += 1
        card = CARD_BASE.get(kind, 0) + counters[kind]
        level = int(r["level"])
        bp1, pl1 = int(r["bp1"]), float(r["per_level1"])
        bp2, pl2 = int(r["bp2"]), float(r["per_level2"])
        icon_from, visual_from = int(r["icon_from"]), int(r["visual_from"])

        out.append(f"-- {r['name']} ({kind}, from spell {base})")
        out.append("DROP TEMPORARY TABLE IF EXISTS `wc_spell`;")
        out.append(f"CREATE TEMPORARY TABLE `wc_spell` AS SELECT * FROM `spell_template` WHERE `entry` = {base} AND `build` <= 5875 ORDER BY `build` DESC LIMIT 1;")
        sets = [
            f"`entry` = {sid}", "`build` = 5875",
            f"`name` = {q(r['name'])}", "`nameSubtext` = " + ("'Affix'" if kind == "aura" else "'Wild Card'"),
            f"`description` = {q(r['description'])}", f"`auraDescription` = {q(r['description'])}",
            f"`school` = {int(r['school'])}", f"`powerType` = {int(r['power'])}", f"`manaCost` = {int(r['cost'])}",
            "`manaCostPercentage` = 0", "`manCostPerLevel` = 0",
            f"`recoveryTime` = {int(r['cooldown_ms'])}", "`category` = 0", "`categoryRecoveryTime` = 0",
            "`stances` = 0", "`stancesNot` = 0", "`spellFamilyName` = 0", "`spellFamilyFlags` = 0",
            f"`spellLevel` = {level}", f"`baseLevel` = {level}", "`maxLevel` = 60",
        ]
        if bp1 or pl1:
            sets += [f"`effectBasePoints1` = {bp1 - 1}", "`effectBaseDice1` = 1", "`effectDieSides1` = 1",
                     f"`effectRealPointsPerLevel1` = {pl1}"]
        if bp2 or pl2:
            sets += [f"`effectBasePoints2` = {bp2 - 1}", "`effectBaseDice2` = 1", "`effectDieSides2` = 1",
                     f"`effectRealPointsPerLevel2` = {pl2}"]
        out.append("UPDATE `wc_spell` SET " + ", ".join(sets) + ";")
        if icon_from:
            out.append(f"UPDATE `wc_spell` SET `spellIconId` = (SELECT `spellIconId` FROM `spell_template` WHERE `entry` = {icon_from} AND `build` <= 5875 ORDER BY `build` DESC LIMIT 1);")
        if visual_from:
            out.append(f"UPDATE `wc_spell` SET `spellVisual1` = (SELECT `spellVisual1` FROM `spell_template` WHERE `entry` = {visual_from} AND `build` <= 5875 ORDER BY `build` DESC LIMIT 1);")
        more = extras(r.get("extra"), r["name"])
        if more:
            out.append("UPDATE `wc_spell` SET " + ", ".join(f"`{c}` = {v}" for c, v in more) + ";")
        out.append("INSERT INTO `spell_template` SELECT * FROM `wc_spell`;")
        if kind == "aura":
            out.append("")
            continue
        kind_id = 2 if kind == "custom" else 4
        weight = 60 if kind == "custom" else 100
        out.append(
            "INSERT INTO `wildcards_ability` (`card_id`, `spell_id`, `class_id`, `kind`, `rarity`, `min_level`, `weight`, `class_only`, `enabled`, `comment`) "
            f"VALUES ({card}, {sid}, 0, {kind_id}, {int(r['rarity'])}, {level}, {weight}, 0, 1, {q(r['name'] + ' (' + kind + ')')});")
        if kind == "evolution":
            out.append(f"INSERT INTO `wildcards_evolution` (`card_id`, `spell_a`, `spell_b`) VALUES ({card}, {int(r['evolve_a'])}, {int(r['evolve_b'])});")
        out.append("")

    out.append("DROP TEMPORARY TABLE IF EXISTS `wc_spell`;")
    out.append("")
    out.append("-- End of migration.")
    out.append("END IF;")
    out.append("END??")
    out.append("DELIMITER ;")
    out.append("CALL add_migration();")
    out.append("DROP PROCEDURE IF EXISTS add_migration;")
    with open(SQL, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print(f"{len(rows)} custom spells -> {os.path.relpath(SQL, ROOT)} and {os.path.relpath(CLIENT, ROOT)}")


if __name__ == "__main__":
    main()

"""Builds the Wild Cards: Classes realm's class spells.

    python tools/build-class-spells.py

Every class has eight brand-new spells (two of them ultimates), dealt as
cards on the class realm only. Each spell has ranks: a regular spell gets a
new rank every 10 levels from the level it unlocks at, ending at 60; an
ultimate gets ranks at its level, 40 and 60. Every rank is its own spell (a
copy of a `base` spell with new effects, numbers, name and no stock visual:
the client draws each class's own effects, see wildcards_fx in the client).

This writes:

  server/core/sql/migrations/20261203100000_world.sql
      the spell rows (spell_template), their rank chains (spell_chain), the
      class spell cards (wildcards_ability kind 5 class spell, 6 ultimate),
      and the creatures and traps some spells summon or place
  client/crates/benilla-formats/src/spells/wildcards_class_spells.tsv
      the same spells for the client's spell catalog (the custom spells' TSV
      columns, plus the rank text)
  client/crates/benilla-app/src/wildcards_fx/class_fx.tsv
      which effect each spell id draws, in which colours

Spell ids: 61000 + class * 100 + spell * 10 + rank - 1; helper spells (what an
aura or a trap casts) the same from 62000. Card ids: 2000 + class * 10 + spell.
"""

import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIGRATION_ID = "20261203100000"
SQL = os.path.join(ROOT, "server", "core", "sql", "migrations", MIGRATION_ID + "_world.sql")
CLIENT = os.path.join(ROOT, "client", "crates", "benilla-formats", "src", "spells", "wildcards_class_spells.tsv")
FX = os.path.join(ROOT, "client", "crates", "benilla-app", "src", "wildcards_fx", "class_fx.tsv")

SPELL_BASE, HELPER_BASE, HELPER2_BASE, CARD_BASE = 61000, 62000, 63000, 2000
CREATURE_BASE, OBJECT_BASE = 990601, 990601

# ---------------------------------------------------------------------------
# Game constants
# ---------------------------------------------------------------------------

PHYSICAL, HOLY, FIRE, NATURE, FROST, SHADOW, ARCANE = range(7)
MANA, RAGE, ENERGY = 0, 1, 3
ALL_SCHOOLS, MAGIC_SCHOOLS = 127, 126

# effect types
E_DAMAGE, E_DUMMY, E_AURA, E_HEAL, E_WEAPON_NS = 2, 3, 6, 10, 17
E_AREA, E_LEAP, E_SUMMON, E_WEAPON, E_TRIGGER = 27, 29, 42, 58, 64
E_COMBO, E_CHARGE, E_KNOCK, E_TRAP, E_NORM_WEAPON = 80, 96, 98, 104, 121

# aura types
A_DOT, A_DUMMY, A_CONFUSE, A_HOT, A_STUN = 3, 4, 5, 8, 12
A_TRIGGER, A_ROOT, A_SILENCE, A_SPEED, A_SLOW = 23, 26, 27, 31, 33
A_PROC, A_LEECH, A_SCALE, A_CAST_SPEED, A_ABSORB = 42, 53, 61, 65, 69
A_COST, A_DMG_DONE, A_DMG_TAKEN, A_HOVER, A_HEAL_DONE = 72, 79, 87, 106, 136
A_MELEE_HASTE, A_RANGED_HASTE = 138, 140

# implicit targets (A, B)
SELF = (1, 0)
ENEMY = (6, 0)
FRIEND = (21, 0)
ANY = (25, 0)
PET = (5, 0)
AROUND_ME = (22, 15)        # enemies around the caster
AT_POINT = (16, 0)          # enemies around the ground point
GROUND_AREA = (28, 0)       # a lasting area on the ground (enemies)
FRIEND_GROUND_AREA = (18, 29)   # a lasting area at the caster's feet (friends)
CONE = (24, 0)
PARTY = (20, 0)             # party members near the caster
CHAIN_FRIEND = (45, 0)
FRONT = (47, 0)             # in front of the caster (traps)
LEAP_FORWARD = (1, 55)

GROUND_TARGETS = 64         # the spell is cast at a point on the ground

ATTR_ABILITY = 327696       # Sinister Strike's: a physical ability, usable in combat
ATTR_SPELL = 65536

DURATION = {1000: 36, 1500: 65, 2000: 39, 2500: 66, 3000: 27, 4000: 35, 5000: 7, 6000: 32, 7000: 165,
            8000: 31, 9000: 105, 10000: 1, 11000: 38, 12000: 29, 14000: 305, 15000: 8, 16000: 387,
            18000: 85, 20000: 18, 21000: 86, 22000: 467, 24000: 106, 25000: 63, 30000: 2, 60000: 3}
CAST_TIME = {0: 1, 500: 3, 1000: 4, 1500: 16, 2000: 5, 2500: 19, 3000: 14}
RADIUS = {2: 7, 3: 15, 4: 26, 5: 8, 6: 29, 8: 14, 10: 13, 13: 17, 15: 18, 20: 9, 25: 20, 30: 10}
RANGE = {0: 1, 5: 2, 10: 7, 15: 11, 20: 3, 25: 34, 30: 4, 35: 35, 40: 5}

CLASSES = [  # (name, class id, colour, second colour)
    ("Warrior", 1, "ff5a1f", "d9dde3"),
    ("Paladin", 2, "ffd34d", "fff4c2"),
    ("Hunter", 3, "6dff7a", "c8ffd0"),
    ("Rogue", 4, "a855ff", "2a0b3d"),
    ("Priest", 5, "fff2c4", "ffd75e"),
    ("Shaman", 7, "3aa0ff", "a8e4ff"),
    ("Mage", 8, "c46bff", "9be8ff"),
    ("Warlock", 9, "5dff3a", "1b3d10"),
    ("Druid", 11, "7cd94a", "c9d8ff"),
]

# Base mana per level (player_classlevelstats), for the mana costs.
BASE_MANA = {}


def load_base_mana():
    path = os.path.join(ROOT, "tools", "class-base-mana.tsv")
    with open(path, encoding="utf-8") as f:
        for line in f:
            cls, values = line.strip().split("\t")
            BASE_MANA[int(cls)] = [int(v) for v in values.split(",")]


# ---------------------------------------------------------------------------
# Numbers
# ---------------------------------------------------------------------------

def power(level):
    """What an instant spell with a short cooldown hits for at a level (about Fire Blast's)."""
    return 12 + 4.2 * level + 0.05 * level * level


def ranks(level, ultimate):
    if ultimate:
        return [level] + [l for l in (40, 60) if l > level]
    out = [level]
    while out[-1] + 10 <= 60:
        out.append(out[-1] + 10)
    if out[-1] != 60:
        out.append(60)
    return out


class Values:
    """A spell's numbers at one rank: name -> number (or (low, high) for damage and healing)."""

    def __init__(self, spec, level, rank):
        self.v = {}
        for key, rule in spec.items():
            kind = rule[0]
            if kind == "range":         # ("range", share of power): low to high
                mid = rule[1] * power(level)
                self.v[key] = (max(1, round(mid * 0.9)), max(1, round(mid * 1.1)))
            elif kind == "flat":        # ("flat", share of power)
                self.v[key] = max(1, round(rule[1] * power(level)))
            elif kind == "tick":        # ("tick", share of power in all, ticks)
                self.v[key] = max(1, round(rule[1] * power(level) / rule[2]))
            elif kind == "pct":         # ("pct", rank 1, more per rank)
                self.v[key] = rule[1] + (rule[2] if len(rule) > 2 else 0) * (rank - 1)
            else:
                raise SystemExit(f"unknown value rule {rule}")

    def __getitem__(self, key):
        return self.v[key]

    def text(self, key):
        value = self.v[key]
        if isinstance(value, tuple):
            return f"{value[0]} to {value[1]}"
        return str(value)

    def total(self, key, ticks):
        return self.v[key] * ticks


# ---------------------------------------------------------------------------
# Effects
# ---------------------------------------------------------------------------

def effect(kind, target, value=None, radius=0, aura=0, amp=0, misc=0, trigger=None, chain=0, mechanic=0, sign=1):
    return dict(kind=kind, target=target, value=value, radius=radius, aura=aura, amp=amp, misc=misc,
                trigger=trigger, chain=chain, mechanic=mechanic, sign=sign)


def damage(value, target=ENEMY, radius=0, chain=0):
    return effect(E_DAMAGE, target, value, radius, chain=chain)


def heal(value, target=FRIEND, radius=0, chain=0):
    return effect(E_HEAL, target, value, radius, chain=chain)


def aura(kind, value, target=ENEMY, radius=0, misc=0, amp=0, trigger=None, sign=1, mechanic=0):
    return effect(E_AURA, target, value, radius, aura=kind, misc=misc, amp=amp, trigger=trigger, sign=sign, mechanic=mechanic)


def area(kind, value, target=GROUND_AREA, radius=8, misc=0, amp=1000, sign=1):
    return effect(E_AREA, target, value, radius, aura=kind, misc=misc, amp=amp, sign=sign)


def stun(target=ENEMY, radius=0):
    return aura(A_STUN, None, target, radius, mechanic=12)


def root(target=ENEMY, radius=0):
    return aura(A_ROOT, None, target, radius, mechanic=7)


def slow(value, target=ENEMY, radius=0):
    return aura(A_SLOW, value, target, radius, sign=-1, mechanic=11)


def dummy(target=ENEMY):
    return effect(E_DUMMY, target)


# ---------------------------------------------------------------------------
# The spells
# ---------------------------------------------------------------------------
#
# name, level, ultimate, base spell (targeting and attributes), icon (a spell
# whose icon it borrows), school, power (cost as a percent of base mana, or
# rage/energy), cast ms, cooldown ms, range yd, duration ms, effects, values,
# description (format with the values), fx (what the client draws), extra
# spell_template columns. `helper`: a second spell an aura or trap casts.


def S(name, level, base, icon, school, effects, values, desc, fx, ult=False, cost=10, cast=0, cd=0,
      rng=30, dur=0, speed=0, targets=None, attributes=None, helper=None, extra=None, script=None,
      helper2=None, summon=None, trap=None):
    return dict(name=name, level=level, ult=ult, base=base, icon=icon, school=school, effects=effects,
                values=values, desc=desc, fx=fx, cost=cost, cast=cast, cd=cd, range=rng, dur=dur,
                speed=speed, targets=targets, attributes=attributes, helper=helper, helper2=helper2,
                extra=extra or {}, script=script, summon=summon, trap=trap)


def H(name, base, school, effects, dur=0, rng=0, targets=0, extra=None, desc=""):
    """A helper spell: cast by an aura, a trap or the server, never learned."""
    return dict(name=name, base=base, school=school, effects=effects, dur=dur, range=rng, targets=targets,
                extra=extra or {}, desc=desc)


WARRIOR = [
    S("Shatterblade", 1, 1752, 1180, PHYSICAL,
      [effect(E_WEAPON_NS, ENEMY, "d", chain=3)],
      {"d": ("flat", 0.25)},
      lambda v: f"Swing a blade that bursts into steel shards: weapon damage plus {v.text('d')} to your target and up to 2 enemies beside it.",
      "cast=arc;impact=shards@2", cost=15, rng=5, attributes=ATTR_ABILITY),
    S("War Drum", 4, 6343, 4083, PHYSICAL,
      [damage("d", AROUND_ME, 8), slow("s", AROUND_ME, 8)],
      {"d": ("range", 0.45), "s": ("pct", 30, 2)},
      lambda v: f"Stamp the ground: a shockwave deals {v.text('d')} damage to every enemy within 8 yards and slows them by {v['s']}% for 6 sec.",
      "cast=ring:8", cost=20, cd=20000, rng=0, dur=6000, attributes=ATTR_ABILITY),
    S("Iron Leap", 10, 2120, 45, PHYSICAL,
      [damage("d", AT_POINT, 5), slow("s", AT_POINT, 5), effect(E_LEAP, SELF)],
      {"d": ("range", 0.5), "s": ("pct", 50)},
      lambda v: f"Leap to a spot up to 25 yards away. Enemies within 5 yards of where you land take {v.text('d')} damage and are dazed (50% slower) for 4 sec.",
      "dash=leap;ground=cracks:5", cost=15, cd=25000, rng=25, dur=4000, targets=GROUND_TARGETS, attributes=ATTR_ABILITY),
    S("Bloodroar", 16, 2983, 43, PHYSICAL,
      [aura(A_DUMMY, "p", SELF)],
      {"p": ("pct", 20, 2)},
      lambda v: f"For 10 sec, {v['p']}% of the damage you deal heals you.",
      "cast=shell;aura=flames", cost=10, cd=60000, rng=0, dur=10000, attributes=ATTR_ABILITY, script="lifesteal"),
    S("Spearthrow", 24, 24275, 8259, PHYSICAL,
      [damage("d"), root()],
      {"d": ("range", 0.7)},
      lambda v: f"Hurl a spectral spear for {v.text('d')} damage. The target is pinned in place for 4 sec.",
      "missile=spear;impact=spear_stuck", cost=15, cd=15000, rng=30, dur=4000, speed=30, attributes=ATTR_ABILITY),
    S("Bulwark", 32, 596, 19875, PHYSICAL,
      [aura(A_ABSORB, "a", PARTY, 30, misc=ALL_SCHOOLS)],
      {"a": ("flat", 1.4)},
      lambda v: f"Iron plates shield you and party members within 30 yards, absorbing {v['a']} damage for 10 sec.",
      "aura=plates@2", cost=25, cd=120000, rng=0, dur=10000, attributes=ATTR_ABILITY),
    S("Titan's Wrath", 20, 2983, 819, PHYSICAL,
      [aura(A_SCALE, "z", SELF), aura(A_DMG_DONE, "p", SELF, misc=ALL_SCHOOLS), aura(A_DMG_TAKEN, "t", SELF, misc=ALL_SCHOOLS, sign=-1)],
      {"z": ("pct", 30), "p": ("pct", 30, 5), "t": ("pct", 15, 3)},
      lambda v: f"For 15 sec you grow larger, deal {v['p']}% more damage and take {v['t']}% less.",
      "cast=ring:6;aura=titan", ult=True, cost=0, cd=180000, rng=0, dur=15000, attributes=ATTR_ABILITY),
    S("Earthsplitter", 40, 120, 424, PHYSICAL,
      [damage("d", CONE, 20), stun(CONE, 20)],
      {"d": ("range", 1.5)},
      lambda v: f"Slam the ground and tear a fissure 20 yards ahead: {v.text('d')} damage, and everything in it is stunned for 3 sec.",
      "line=fissure:20", ult=True, cost=0, cd=90000, rng=0, dur=3000, attributes=ATTR_ABILITY),
]

PALADIN = [
    S("Gavel of Light", 1, 585, 20864, HOLY,
      [damage("d"), heal("h", SELF)],
      {"d": ("range", 0.85), "h": ("flat", 0.2)},
      lambda v: f"Throw a hammer of light for {v.text('d')} Holy damage. It heals you for {v['h']}.",
      "missile=hammer;impact=flash", cost=11, cast=1500, rng=30, speed=24),
    S("Sanctified Ground", 4, 26573, 649, HOLY,
      [area(A_HOT, "h", FRIEND_GROUND_AREA, 8, amp=2000)],
      {"h": ("tick", 1.0, 6)},
      lambda v: f"Bless the ground under you: you and your friends standing in it heal {v['h']} every 2 sec for 12 sec.",
      "ground=rune_circle:8:12", cost=15, cd=30000, rng=0, dur=12000),
    S("Aegis Halo", 10, 17, 7294, HOLY,
      [aura(A_ABSORB, "a", FRIEND, misc=ALL_SCHOOLS)],
      {"a": ("flat", 1.3)},
      lambda v: f"A halo over an ally absorbs {v['a']} damage. Lasts 15 sec.",
      "aura=halo", cost=14, cd=15000, rng=40, dur=15000),
    S("Judgment Bell", 16, 20549, 2855, HOLY,
      [stun((18, 16), 10)],
      {},
      lambda v: "A bell of light tolls: enemies within 10 yards are stunned for 2 sec.",
      "cast=bell", cost=10, cd=45000, rng=0, dur=2000),
    S("Lightbound", 24, 15407, 26022, HOLY,
      [slow("s"), aura(A_DOT, "t", amp=3000)],
      {"s": ("pct", 50), "t": ("tick", 0.9, 3)},
      lambda v: f"Bind an enemy in chains of light: 50% slower, and it takes {v['t']} Holy damage every 3 sec for 9 sec.",
      "beam=chains:9", cost=12, cd=12000, rng=30, dur=9000, extra={"channelInterruptFlags": 0, "attributesEx": 0}),
    S("Radiant Charge", 32, 24275, 23214, HOLY,
      [dummy(ANY)],
      {"d": ("range", 0.9), "h": ("range", 1.2)},
      lambda v: f"Charge to an ally to heal them for {v.text('h')}, or to an enemy to deal {v.text('d')} Holy damage.",
      "dash=streak;impact=flash", cost=12, cd=20000, rng=25, script="radiant_charge",
      extra={"dmgClass": 1},
      helper=H("Radiant Charge", 585, HOLY, [damage("d")], rng=30),
      helper2=H("Radiant Charge", 2061, HOLY, [heal("h")], rng=30)),
    S("Wings of Dawn", 20, 2983, 10060, HOLY,
      [aura(A_TRIGGER, None, SELF, amp=2000, trigger="helper"), aura(A_DMG_TAKEN, "t", SELF, misc=ALL_SCHOOLS, sign=-1)],
      {"h": ("range", 0.35), "t": ("pct", 20, 3)},
      lambda v: f"For 12 sec you have wings of light: every 2 sec party members within 20 yards heal {v.text('h')}, and you take {v['t']}% less damage.",
      "aura=wings", ult=True, cost=0, cd=180000, rng=0, dur=12000,
      helper=H("Dawnlight", 596, HOLY, [heal("h", PARTY, 20)])),
    S("Hammerfall", 40, 2120, 20111, HOLY,
      [damage("d", AT_POINT, 8), stun(AT_POINT, 8)],
      {"d": ("range", 1.6)},
      lambda v: f"A colossal hammer of light crashes down: {v.text('d')} Holy damage to enemies within 8 yards, and they are stunned for 3 sec.",
      "ground=hammer_fall:8", ult=True, cost=0, cd=90000, rng=35, dur=3000, targets=GROUND_TARGETS),
]

HUNTER = [
    S("Spirit Arrow", 1, 133, 12099, NATURE,
      [damage("d")],
      {"d": ("range", 0.75)},
      lambda v: f"A spectral arrow that deals {v.text('d')} Nature damage.",
      "missile=arrow;impact=burst", cost=8, cd=6000, rng=35, speed=40),
    S("Falcon Dive", 4, 116, 6385, NATURE,
      [damage("d"), slow("s")],
      {"d": ("range", 0.6), "s": ("pct", 40)},
      lambda v: f"A spirit falcon dives on the target for {v.text('d')} Nature damage. It is 40% slower for 6 sec.",
      "impact=falcon", cost=10, cd=12000, rng=35, dur=6000),
    S("Snare Volley", 10, 2120, 8312, NATURE,
      [damage("d", AT_POINT, 8), root(AT_POINT, 8)],
      {"d": ("range", 0.5)},
      lambda v: f"Arrows rain on an area for {v.text('d')} Nature damage, and enemies there are rooted for 4 sec.",
      "ground=arrow_burst:8;aura=nets", cost=14, cd=30000, rng=35, dur=4000, targets=GROUND_TARGETS),
    S("Pack Howl", 16, 2983, 17164, NATURE,
      # The pet's share is cast on it by the server, when there is one (a spell aimed at a pet
      # can't be cast without one).
      [aura(A_MELEE_HASTE, "p", SELF), aura(A_RANGED_HASTE, "p", SELF), dummy(SELF)],
      {"p": ("pct", 25, 3)},
      lambda v: f"You and your pet attack {v['p']}% faster for 12 sec.",
      "cast=howl", cost=8, cd=60000, rng=0, dur=12000, script="pet_haste",
      helper=H("Pack Howl", 2983, NATURE, [aura(A_MELEE_HASTE, "p", ANY)], dur=12000)),
    S("Venom Barb", 24, 133, 19501, NATURE,
      [damage("d"), aura(A_DOT, "t", amp=3000)],
      {"d": ("range", 0.3), "t": ("tick", 1.0, 4)},
      lambda v: f"A barbed shot for {v.text('d')} Nature damage that poisons the target for {v['t']} more every 3 sec for 12 sec.",
      "missile=barb;aura=mist", cost=10, cd=8000, rng=35, dur=12000, speed=40),
    S("Spring Trap", 32, 1499, 16666, NATURE,
      [effect(E_TRAP, FRONT, misc="trap")],
      {"d": ("range", 0.4), "k": ("pct", 80)},
      lambda v: f"Set a rune trap that lasts 1 min. The first enemy to step on it takes {v.text('d')} Nature damage, is flung back and stunned for 2 sec.",
      "trap=trap_rune", cost=10, cd=30000, rng=0, dur=60000,
      trap=dict(name="Spring Trap"),
      helper=H("Spring Trap", 1449, NATURE,
               [damage("d", AROUND_ME, 5), effect(E_KNOCK, AROUND_ME, "k", 5, misc=150), stun(AROUND_ME, 5)], dur=2000)),
    S("Stampede", 20, 120, 7000, NATURE,
      [damage("d", CONE, 20), stun(CONE, 20)],
      {"d": ("range", 1.3)},
      lambda v: f"Spirit beasts charge through enemies up to 20 yards ahead: {v.text('d')} Nature damage, and they are knocked down for 2 sec.",
      "line=stampede:20", ult=True, cost=0, cd=180000, rng=0, dur=2000),
    S("Storm of Arrows", 40, 1510, 26522, NATURE,
      [area(A_DOT, "t", GROUND_AREA, 10)],
      {"t": ("tick", 2.2, 6)},
      lambda v: f"Channel for 6 sec: arrows rain on a 10 yard area, hitting everything inside for {v['t']} Nature damage every second.",
      "ground=arrow_storm:10:6", ult=True, cost=0, cd=120000, rng=35, dur=6000, targets=GROUND_TARGETS),
]

ROGUE = [
    S("Shadow Fang", 1, 1752, 15712, SHADOW,
      [effect(E_NORM_WEAPON, ENEMY, "w"), effect(E_COMBO, ENEMY, "c"), damage("d")],
      {"w": ("flat", 0.15), "c": ("pct", 1), "d": ("range", 0.25)},
      lambda v: f"A quick strike: weapon damage plus {v['w']}, and {v.text('d')} Shadow damage. Adds a combo point.",
      "cast=arc", cost=40, rng=5, attributes=ATTR_ABILITY),
    S("Smoke Step", 4, 1752, 29519, SHADOW,
      [dummy(ENEMY)],
      {},
      lambda v: "Vanish in smoke and reappear behind your target.",
      "dash=smoke", cost=25, cd=20000, rng=25, attributes=ATTR_ABILITY, script="behind_target",
      extra={"dmgClass": 0}),
    S("Knife Storm", 10, 1449, 13710, PHYSICAL,
      [damage("d", AROUND_ME, 10)],
      {"d": ("range", 0.5)},
      lambda v: f"Throw spinning knives at every enemy within 10 yards for {v.text('d')} damage.",
      "cast=knife_ring:10", cost=50, cd=15000, rng=0, attributes=ATTR_ABILITY),
    S("Nightshade Toxin", 16, 2983, 22661, NATURE,
      [aura(A_PROC, None, SELF, trigger="helper")],
      {"t": ("tick", 0.3, 3)},
      lambda v: f"For 20 sec your melee hits poison the target for {v['t']} Nature damage every 2 sec for 6 sec.",
      "aura=poison", cost=20, cd=60000, rng=0, dur=20000, attributes=ATTR_ABILITY,
      extra={"procFlags": 20, "procChance": 100},
      helper=H("Nightshade Toxin", 13797, NATURE, [aura(A_DOT, "t", amp=2000)], dur=6000)),
    S("Shadow Twin", 24, 4073, 12297, SHADOW,
      [effect(E_SUMMON, SELF, "n", misc="summon")],
      {"n": ("pct", 1)},
      lambda v: "A shadow copy of you fights at your side for 15 sec.",
      "summon=shadow_twin", cost=30, cd=120000, rng=0, dur=15000, attributes=ATTR_ABILITY,
      summon=dict(name="Shadow Twin", base=1764, health=0.8, damage=1.2, armor=1.0)),
    S("Blackout Bomb", 32, 2120, 23134, SHADOW,
      [aura(A_CONFUSE, None, AT_POINT, 8, mechanic=2)],
      {},
      lambda v: "Throw a bomb: enemies within 8 yards are disoriented for 4 sec. Damage breaks it.",
      "ground=smoke_bomb:8", cost=35, cd=45000, rng=30, dur=4000, targets=GROUND_TARGETS, attributes=ATTR_ABILITY,
      extra={"auraInterruptFlags": 2}),
    S("Thousand Cuts", 20, 2983, 2818, PHYSICAL,
      [aura(A_MELEE_HASTE, "p", SELF), aura(A_SPEED, "m", SELF)],
      {"p": ("pct", 50, 5), "m": ("pct", 30)},
      lambda v: f"For 12 sec you attack {v['p']}% faster and move 30% faster.",
      "aura=afterimages", ult=True, cost=0, cd=180000, rng=0, dur=12000, attributes=ATTR_ABILITY),
    S("Eclipse", 40, 1752, 2652, SHADOW,
      [dummy(ENEMY), damage("d")],
      {"d": ("range", 1.7)},
      lambda v: f"Teleport to your target and strike for {v.text('d')} Shadow damage.",
      "dash=smoke;impact=crescent", ult=True, cost=0, cd=90000, rng=25, attributes=ATTR_ABILITY, script="behind_target",
      extra={"dmgClass": 1}),
]

PRIEST = [
    S("Lumen Spark", 1, 585, 14909, HOLY,
      [damage("d"), heal("h", SELF)],
      {"d": ("range", 0.85), "h": ("flat", 0.2)},
      lambda v: f"A bolt of light for {v.text('d')} Holy damage. It heals you for {v['h']}.",
      "missile=orb;impact=flash", cost=11, cast=1500, rng=30, speed=24),
    S("Mending Ring", 4, 596, 25890, HOLY,
      [heal("h", PARTY, 15)],
      {"h": ("range", 0.6)},
      lambda v: f"A ring of light heals you and party members within 15 yards for {v.text('h')}.",
      "cast=ring:15", cost=15, cd=10000, rng=0),
    S("Veil of Grace", 10, 17, 27900, HOLY,
      [aura(A_ABSORB, "a", FRIEND, misc=ALL_SCHOOLS), aura(A_HOT, "t", FRIEND, amp=2000)],
      {"a": ("flat", 1.0), "t": ("tick", 0.8, 5)},
      lambda v: f"Shield an ally: it absorbs {v['a']} damage and heals {v['t']} every 2 sec for 10 sec.",
      "aura=bubble", cost=14, cd=12000, rng=40, dur=10000),
    S("Penance Beam", 16, 15407, 14901, HOLY,
      [aura(A_DOT, "t", ANY, amp=1000)],   # any unit: on an ally the server casts the healing side
      {"t": ("tick", 1.2, 3), "h": ("tick", 1.5, 3)},
      lambda v: f"Channel a beam for 3 sec: an enemy takes {v['t']} Holy damage every second, or an ally heals {v['h']} every second.",
      "beam=light:3", cost=15, cd=10000, rng=30, dur=3000, script="swap_friendly",
      helper=H("Penance Beam", 15407, HOLY, [aura(A_HOT, "h", FRIEND, amp=1000)], dur=3000, rng=30)),
    S("Shadow Lash", 24, 585, 24646, SHADOW,
      [damage("d"), slow("s")],
      {"d": ("range", 0.7), "s": ("pct", 40)},
      lambda v: f"A whip of shadow for {v.text('d')} Shadow damage. The target is 40% slower for 4 sec.",
      "beam=tendril:0.5@9b5cff;impact=burst@9b5cff", cost=10, cd=8000, rng=30, dur=4000),
    S("Mind Shackles", 32, 15407, 1098, SHADOW,
      [root(), aura(A_SILENCE, None, mechanic=9)],
      {},
      lambda v: "Bind an enemy's mind: it is rooted and silenced for 3 sec.",
      "aura=shackles@9b5cff", cost=12, cd=30000, rng=30, dur=3000, extra={"channelInterruptFlags": 0, "attributesEx": 0}),
    S("Sanctuary", 20, 26573, 724, HOLY,
      [area(A_DMG_TAKEN, "p", FRIEND_GROUND_AREA, 8, misc=ALL_SCHOOLS, amp=0, sign=-1), area(A_HOT, "h", FRIEND_GROUND_AREA, 8, amp=2000)],
      {"p": ("pct", 30, 5), "h": ("tick", 1.0, 5)},
      lambda v: f"A dome of light for 10 sec: you and your friends inside take {v['p']}% less damage and heal {v['h']} every 2 sec.",
      "ground=dome:8:10", ult=True, cost=0, cd=180000, rng=0, dur=10000),
    S("Ascension", 40, 2983, 6386, HOLY,
      [aura(A_HEAL_DONE, "p", SELF), aura(A_DMG_DONE, "p", SELF, misc=2), aura(A_HOVER, None, SELF)],
      {"p": ("pct", 40, 10)},
      lambda v: f"For 15 sec your healing and Holy damage are {v['p']}% stronger, and you float.",
      "aura=ascend", ult=True, cost=0, cd=180000, rng=0, dur=15000),
]

SHAMAN = [
    S("Storm Lash", 1, 403, 28127, NATURE,
      [damage("d")],
      {"d": ("range", 0.85)},
      lambda v: f"A whip of lightning that deals {v.text('d')} Nature damage.",
      "beam=lightning:0.55;impact=sparks", cost=11, cast=1500, rng=30),
    S("Tidal Splash", 4, 1064, 29202, NATURE,
      [heal("h", CHAIN_FRIEND, chain=3)],
      {"h": ("range", 0.7)},
      lambda v: f"A wave heals an ally for {v.text('h')} and splashes up to 2 allies near them.",
      "impact=splash", cost=14, cd=8000, rng=40),
    S("Earthen Grip", 10, 2120, 5728, NATURE,
      [root(AT_POINT, 8)],
      {},
      lambda v: "Stone hands rise and hold enemies within 8 yards of a spot for 4 sec.",
      "ground=stone_hands:8", cost=12, cd=25000, rng=30, dur=4000, targets=GROUND_TARGETS),
    S("Static Field", 16, 2983, 28999, NATURE,
      [aura(A_TRIGGER, None, SELF, amp=1000, trigger="helper")],
      {"d": ("range", 0.15), "s": ("pct", 30)},
      lambda v: f"A crackling field surrounds you for 6 sec: every second, enemies within 8 yards take {v.text('d')} Nature damage and are 30% slower.",
      "aura=static", cost=14, cd=20000, rng=0, dur=6000,
      helper=H("Static Field", 1449, NATURE, [damage("d", AROUND_ME, 8), slow("s", AROUND_ME, 8)], dur=2000)),
    S("Ancestral Spear", 24, 133, 12310, NATURE,
      [damage("d"), effect(E_KNOCK, ENEMY, "k", misc=120)],
      {"d": ("range", 0.8), "k": ("pct", 60)},
      lambda v: f"A spirit spear for {v.text('d')} Nature damage that knocks the target back.",
      "missile=spirit_spear;impact=burst", cost=12, cd=15000, rng=30, speed=32),
    S("Riptide", 32, 139, 8512, NATURE,
      [aura(A_SPEED, "m", FRIEND), aura(A_HOT, "t", FRIEND, amp=3000)],
      {"m": ("pct", 40), "t": ("tick", 1.0, 3)},
      lambda v: f"Speed up an ally by 40% and heal them {v['t']} every 3 sec for 9 sec.",
      "aura=water_rings", cost=12, cd=30000, rng=40, dur=9000),
    S("Maelstrom", 20, 2120, 29062, NATURE,
      [area(A_DOT, "t", GROUND_AREA, 8)],
      {"t": ("tick", 2.6, 8)},
      lambda v: f"A storm rages over an 8 yard area for 8 sec: lightning strikes the enemies inside for {v['t']} Nature damage every second.",
      "ground=storm:8:8", ult=True, cost=0, cd=120000, rng=35, dur=8000, targets=GROUND_TARGETS),
    S("Avatar of the Elements", 40, 2983, 29177, NATURE,
      [aura(A_SCALE, "z", SELF), aura(A_DMG_DONE, "p", SELF, misc=MAGIC_SCHOOLS), aura(A_HEAL_DONE, "p", SELF)],
      {"z": ("pct", 25), "p": ("pct", 30, 5)},
      lambda v: f"For 15 sec you become an elemental: bigger, with your spells' damage and healing {v['p']}% stronger.",
      "aura=elemental", ult=True, cost=0, cd=180000, rng=0, dur=15000),
]

MAGE = [
    S("Arcane Shard", 1, 133, 25183, ARCANE,
      [damage("d")],
      {"d": ("range", 0.85)},
      lambda v: f"A crystal shard that deals {v.text('d')} Arcane damage.",
      "missile=crystal;impact=shatter", cost=11, cast=1500, rng=30, speed=26),
    S("Prism Barrier", 4, 17, 28574, ARCANE,
      [aura(A_ABSORB, "a", SELF, misc=ALL_SCHOOLS)],
      {"a": ("flat", 1.0)},
      lambda v: f"Crystal plates absorb {v['a']} damage. Lasts 30 sec.",
      "aura=prism", cost=15, cd=20000, rng=0, dur=30000),
    S("Rune Mine", 10, 1499, 17181, ARCANE,
      [effect(E_TRAP, FRONT, misc="trap")],
      {"d": ("range", 0.9)},
      lambda v: f"Place an arcane rune that lasts 1 min. The first enemy near it sets it off: {v.text('d')} Arcane damage to everything within 8 yards.",
      "trap=geo_rune", cost=12, cd=20000, rng=0, dur=60000,
      trap=dict(name="Rune Mine"),
      helper=H("Rune Mine", 1449, ARCANE, [damage("d", AROUND_ME, 8)])),
    S("Glacial Spike", 16, 116, 11207, FROST,
      [damage("d"), stun()],
      {"d": ("range", 1.2)},
      lambda v: f"A huge spike of ice for {v.text('d')} Frost damage. The target is frozen for 3 sec.",
      "precast=ice_spike@2;missile=ice_spike@2;impact=shatter@2", cost=16, cast=2000, cd=10000, rng=30, dur=3000, speed=28),
    S("Comet", 24, 2120, 29074, FIRE,
      [damage("d", AT_POINT, 8)],
      {"d": ("range", 1.1)},
      lambda v: f"Call a comet down on an area: {v.text('d')} Fire damage to enemies within 8 yards.",
      "ground=comet:8@2", cost=16, cd=15000, rng=35, targets=GROUND_TARGETS),
    S("Gravity Well", 32, 2120, 20591, ARCANE,
      [area(A_ROOT, None, GROUND_AREA, 8, amp=0), area(A_DOT, "t", GROUND_AREA, 8)],
      {"t": ("tick", 0.9, 6)},
      lambda v: f"A vortex on an 8 yard area for 6 sec: enemies inside are held and take {v['t']} Arcane damage every second.",
      "ground=vortex:8:6", cost=15, cd=30000, rng=35, dur=6000, targets=GROUND_TARGETS),
    S("Starfall Cascade", 20, 2120, 23441, ARCANE,
      [area(A_DOT, "t", GROUND_AREA, 10)],
      {"t": ("tick", 2.2, 6)},
      lambda v: f"Arcane stars rain on a 10 yard area for 6 sec, hitting enemies inside for {v['t']} Arcane damage every second.",
      "ground=starfall:10:6", ult=True, cost=0, cd=120000, rng=35, dur=6000, targets=GROUND_TARGETS),
    S("Archmage's Overload", 40, 2983, 23724, ARCANE,
      [aura(A_COST, "c", SELF, misc=ALL_SCHOOLS, sign=-1), aura(A_CAST_SPEED, "p", SELF)],
      {"c": ("pct", 100), "p": ("pct", 30, 10)},
      lambda v: f"For 12 sec your spells cost no mana and cast {v['p']}% faster.",
      "aura=rune_rings", ult=True, cost=0, cd=180000, rng=0, dur=12000),
]

WARLOCK = [
    S("Fel Bolt", 1, 133, 8245, FIRE,
      [damage("d")],
      {"d": ("range", 0.85)},
      lambda v: f"A bolt of fel fire that deals {v.text('d')} Fire damage.",
      "missile=fel_fireball;impact=burst", cost=11, cast=1500, rng=30, speed=22),
    S("Soul Chains", 4, 15407, 3335, SHADOW,
      [aura(A_LEECH, "t", amp=1000), slow("s")],
      {"t": ("tick", 0.7, 6), "s": ("pct", 30)},
      lambda v: f"Chain an enemy for 6 sec: it is 30% slower and its health drains into you, {v['t']} every second.",
      "beam=fel_chains:6", cost=12, cd=15000, rng=30, dur=6000, extra={"channelInterruptFlags": 0, "attributesEx": 0}),
    S("Hex Rune", 10, 15407, 24675, SHADOW,
      [aura(A_DMG_TAKEN, "p", misc=ALL_SCHOOLS)],
      {"p": ("pct", 15, 2)},
      lambda v: f"Mark an enemy: it takes {v['p']}% more damage for 15 sec.",
      "aura=hex_rune", cost=10, cd=20000, rng=30, dur=15000, extra={"channelInterruptFlags": 0, "attributesEx": 0}),
    S("Demonic Grasp", 16, 2120, 1291, SHADOW,
      [root(AT_POINT, 8)],
      {},
      lambda v: "Fel claws rise and hold enemies within 8 yards of a spot for 4 sec.",
      "ground=fel_claws:8", cost=12, cd=25000, rng=30, dur=4000, targets=GROUND_TARGETS),
    S("Soul Harvest", 24, 1449, 27839, SHADOW,
      [damage("d", AROUND_ME, 10), heal("h", SELF)],
      {"d": ("range", 0.55), "h": ("flat", 0.6)},
      lambda v: f"Drain every enemy within 10 yards for {v.text('d')} Shadow damage, and heal yourself for {v['h']}.",
      "cast=wisps_in", cost=15, cd=30000, rng=0),
    S("Fel Portal", 32, 1953, 22818, SHADOW,
      [effect(E_LEAP, LEAP_FORWARD, radius=20)],
      {},
      lambda v: "Step through a portal to a spot 20 yards ahead.",
      "dash=portal", cost=10, cd=25000, rng=0),
    S("Doom Crown", 20, 2983, 22799, SHADOW,
      [aura(A_DMG_DONE, "p", SELF, misc=36), aura(A_DUMMY, "l", SELF)],
      {"p": ("pct", 30, 5), "l": ("pct", 20, 5)},
      lambda v: f"For 15 sec your Shadow and Fire damage is {v['p']}% stronger, and {v['l']}% of your damage heals you.",
      "aura=skull_crown", ult=True, cost=0, cd=180000, rng=0, dur=15000, script="lifesteal"),
    S("Infernal Rain", 40, 2120, 758, FIRE,
      [area(A_DOT, "t", GROUND_AREA, 10)],
      {"t": ("tick", 2.4, 6)},
      lambda v: f"Fel meteors rain on a 10 yard area for 6 sec, hitting enemies inside for {v['t']} Fire damage every second.",
      "ground=meteor_rain:10:6", ult=True, cost=0, cd=120000, rng=35, dur=6000, targets=GROUND_TARGETS),
]

DRUID = [
    S("Thornshot", 1, 133, 25858, NATURE,
      [damage("d")],
      {"d": ("range", 0.85)},
      lambda v: f"A volley of thorns that deals {v.text('d')} Nature damage.",
      "missile=thorns;impact=leaves", cost=11, cast=1500, rng=30, speed=30),
    S("Bloom", 4, 774, 18831, NATURE,
      [aura(A_HOT, "t", FRIEND, amp=3000), aura(A_TRIGGER, None, FRIEND, amp=12000, trigger="helper")],
      {"t": ("tick", 0.9, 4), "h": ("range", 0.5)},
      lambda v: f"Flowers heal an ally {v['t']} every 3 sec for 12 sec, then burst for {v.text('h')} more.",
      "aura=flowers", cost=14, rng=40, dur=12000,
      helper=H("Bloom", 2061, NATURE, [heal("h", SELF)])),
    S("Vine Lash", 10, 5176, 720, NATURE,
      [damage("d"), root()],
      {"d": ("range", 0.6)},
      lambda v: f"Vines whip an enemy for {v.text('d')} Nature damage and root it for 4 sec.",
      "impact=vines;aura=nets", cost=12, cd=20000, rng=30, dur=4000),
    S("Moonbeam", 16, 2120, 455, ARCANE,
      [damage("d", AT_POINT, 5), aura(A_SILENCE, None, AT_POINT, 5, mechanic=9)],
      {"d": ("range", 0.8)},
      lambda v: f"A beam of moonlight on a spot: {v.text('d')} Arcane damage to enemies within 5 yards, and they are silenced for 3 sec.",
      "ground=moon_pillar:5@2", cost=14, cd=15000, rng=35, dur=3000, targets=GROUND_TARGETS),
    S("Feral Pounce", 24, 16979, 29233, PHYSICAL,
      [effect(E_CHARGE, ENEMY), effect(E_TRIGGER, ENEMY, trigger="helper")],
      {},
      lambda v: "Leap at an enemy and stun it for 2 sec. Works in any form.",
      "dash=claw;impact=leaves", cost=10, cd=20000, rng=25, extra={"stances": 0, "stancesNot": 0, "rangeIndex": 95},
      attributes=537133072 & ~0x10000,
      helper=H("Feral Pounce", 7922, PHYSICAL, [stun()], dur=2000)),
    S("Grove Guardian", 32, 4073, 771, NATURE,
      [effect(E_SUMMON, SELF, "n", misc="summon")],
      {"n": ("pct", 1)},
      lambda v: "A treant fights for you for 20 sec.",
      "summon=grove_guardian", cost=15, cd=120000, rng=0, dur=20000,
      summon=dict(name="Grove Guardian", base=1964, health=1.6, damage=1.0, armor=1.5)),
    S("Tranquil Bloom", 20, 26573, 2383, NATURE,
      [area(A_HOT, "h", FRIEND_GROUND_AREA, 10, amp=2000)],
      {"h": ("tick", 2.0, 5)},
      lambda v: f"A field of flowers for 10 sec: you and your friends standing in it heal {v['h']} every 2 sec.",
      "ground=flower_field:10:10", ult=True, cost=0, cd=180000, rng=0, dur=10000),
    S("Starstorm", 40, 1449, 16864, ARCANE,
      [damage("d", AROUND_ME, 10), root(AROUND_ME, 10)],
      {"d": ("range", 1.5)},
      lambda v: f"Stars and vines erupt around you: {v.text('d')} Arcane damage to enemies within 10 yards, and they are rooted for 3 sec.",
      "cast=starstorm:10@2", ult=True, cost=0, cd=120000, rng=0, dur=3000),
]

SPELLS = [WARRIOR, PALADIN, HUNTER, ROGUE, PRIEST, SHAMAN, MAGE, WARLOCK, DRUID]


# ---------------------------------------------------------------------------
# Writing
# ---------------------------------------------------------------------------

def q(text):
    return "'" + str(text).replace("\\", "\\\\").replace("'", "''") + "'"


def lookup(table, key, what, name):
    if key not in table:
        raise SystemExit(f"{name}: no {what} entry for {key} (have {sorted(table)})")
    return table[key]


def effect_columns(i, fx, values, name, refs):
    """spell_template columns for effect slot i (1-3)."""
    cols = {}
    kind = fx["kind"]
    a, b = fx["target"]
    cols[f"effect{i}"] = kind
    cols[f"effectImplicitTargetA{i}"] = a
    cols[f"effectImplicitTargetB{i}"] = b
    cols[f"effectRadiusIndex{i}"] = lookup(RADIUS, fx["radius"], "radius", name) if fx["radius"] else 0
    cols[f"effectApplyAuraName{i}"] = fx["aura"]
    cols[f"effectAmplitude{i}"] = fx["amp"]
    cols[f"effectChainTarget{i}"] = fx["chain"]
    cols[f"effectMechanic{i}"] = fx["mechanic"]
    misc = fx["misc"]
    cols[f"effectMiscValue{i}"] = refs[misc] if isinstance(misc, str) else misc
    trigger = fx["trigger"]
    cols[f"effectTriggerSpell{i}"] = refs[trigger] if trigger else 0
    cols[f"effectBonusCoefficient{i}"] = -1
    cols[f"effectDicePerLevel{i}"] = 0
    cols[f"effectRealPointsPerLevel{i}"] = 0
    cols[f"effectPointsPerComboPoint{i}"] = 0
    cols[f"effectMultipleValue{i}"] = 0
    cols[f"effectItemType{i}"] = 0
    cols[f"dmgMultiplier{i}"] = 1
    value = fx["value"]
    if value is None:
        bp, dice, sides = 0, 0, 0
        if kind == E_AURA and fx["aura"] in (A_STUN, A_ROOT, A_SILENCE, A_CONFUSE, A_HOVER, A_TRIGGER, A_PROC):
            bp, dice, sides = -1, 1, 1      # 0
    else:
        v = values[value]
        if isinstance(v, tuple):
            lo, hi = v
            bp, dice, sides = lo - 1, 1, hi - lo + 1
        else:
            bp, dice, sides = fx["sign"] * v - 1, 1, 1
    cols[f"effectBasePoints{i}"] = bp
    cols[f"effectBaseDice{i}"] = dice
    cols[f"effectDieSides{i}"] = sides
    return cols


def empty_effect(i):
    cols = {f"effect{i}": 0, f"effectImplicitTargetA{i}": 0, f"effectImplicitTargetB{i}": 0, f"effectRadiusIndex{i}": 0,
            f"effectApplyAuraName{i}": 0, f"effectAmplitude{i}": 0, f"effectChainTarget{i}": 0, f"effectMechanic{i}": 0,
            f"effectMiscValue{i}": 0, f"effectTriggerSpell{i}": 0, f"effectBasePoints{i}": 0, f"effectBaseDice{i}": 0,
            f"effectDieSides{i}": 0, f"effectBonusCoefficient{i}": -1, f"effectDicePerLevel{i}": 0,
            f"effectRealPointsPerLevel{i}": 0, f"effectPointsPerComboPoint{i}": 0, f"effectMultipleValue{i}": 0,
            f"effectItemType{i}": 0, f"dmgMultiplier{i}": 1}
    return cols


CLEAR = {
    "category": 0, "dispel": 0, "mechanic": 0, "stances": 0, "stancesNot": 0, "targetCreatureType": 0,
    "requiresSpellFocus": 0, "casterAuraState": 0, "targetAuraState": 0, "categoryRecoveryTime": 0,
    "procFlags": 0, "procChance": 0, "procCharges": 0, "manCostPerLevel": 0, "manaPerSecond": 0,
    "manaPerSecondPerLevel": 0, "modelNextSpell": 0, "stackAmount": 0, "totem1": 0, "totem2": 0,
    "spellVisual1": 0, "spellVisual2": 0, "activeIconId": 0, "spellPriority": 0, "manaCostPercentage": 0,
    "minTargetLevel": 0, "maxTargetLevel": 0, "spellFamilyName": 0, "spellFamilyFlags": 0,
    "maxAffectedTargets": 0, "minFactionId": 0, "minReputation": 0, "requiredAuraVision": 0, "customFlags": 0,
    "script_name": "''",
}
CLEAR.update({f"reagent{i}": 0 for i in range(1, 9)})
CLEAR.update({f"reagentCount{i}": 0 for i in range(1, 9)})


def spell_rows(out, entry, base, cols, icon):
    out.append("DROP TEMPORARY TABLE IF EXISTS `wc_spell`;")
    out.append(f"CREATE TEMPORARY TABLE `wc_spell` AS SELECT * FROM `spell_template` WHERE `entry` = {base} AND `build` <= 5875 ORDER BY `build` DESC LIMIT 1;")
    sets = []
    for column, value in cols.items():
        sets.append(f"`{column}` = {value}")
    out.append("UPDATE `wc_spell` SET " + ", ".join(sets) + ";")
    if icon:
        out.append(f"UPDATE `wc_spell` SET `spellIconId` = (SELECT `spellIconId` FROM `spell_template` WHERE `entry` = {icon} AND `build` <= 5875 ORDER BY `build` DESC LIMIT 1);")
    out.append("INSERT INTO `spell_template` SELECT * FROM `wc_spell`;")


def mana_cost(spell, cls_id, level):
    power_type, cost = power_of(spell, cls_id)
    if power_type == MANA:
        table = BASE_MANA.get(cls_id) or BASE_MANA[8]
        return power_type, round(table[min(level, 60) - 1] * cost / 100)
    if power_type == RAGE:
        return power_type, cost * 10
    return power_type, cost


def power_of(spell, cls_id):
    if cls_id == 1:
        return RAGE, spell["cost"]
    if cls_id == 4:
        return ENERGY, spell["cost"]
    return MANA, spell["cost"]


def client_row(entry, base, kind, name, level, school, power_type, cost, cooldown, icon, description, cols, rank_text):
    """A line of the client's spell TSV (the same columns as tools/custom-spells.tsv, plus the rank)."""
    keep = ("durationIndex", "castingTimeIndex", "rangeIndex", "attributes", "attributesEx", "targets", "speed",
            "procFlags", "procChance", "stances", "stancesNot")
    extra = []
    for column in keep:
        if column in cols:
            extra.append(f"{column}={cols[column]}")
    for i in (1, 2, 3):
        for column in ("effect", "effectApplyAuraName", "effectImplicitTargetA", "effectImplicitTargetB",
                       "effectMiscValue", "effectRadiusIndex", "effectAmplitude", "effectTriggerSpell",
                       "effectBasePoints", "effectDieSides", "effectBaseDice", "effectChainTarget", "effectMechanic"):
            key = f"{column}{i}"
            if key in cols:
                extra.append(f"{key}={cols[key]}")
    extra.append("spellVisual1=0")
    fields = [entry, base, kind, name, level, school, power_type, cost, cooldown, 0, 0, 0, 0, icon, 0, 0, 0, 0,
              description, ";".join(extra), rank_text]
    return "\t".join(str(f) for f in fields)


def main():
    load_base_mana()
    sql, client, fx_rows = [], [], []
    sql += [
        "DROP PROCEDURE IF EXISTS add_migration;",
        "DELIMITER ??",
        "CREATE PROCEDURE `add_migration`()",
        "BEGIN",
        "DECLARE v INT DEFAULT 1;",
        f"SET v = (SELECT COUNT(*) FROM `migrations` WHERE `id`='{MIGRATION_ID}');",
        "IF v = 0 THEN",
        f"INSERT INTO `migrations` VALUES ('{MIGRATION_ID}');",
        "-- Add your query below.",
        "",
        "-- " + "-" * 98,
        "-- Wild Cards: Classes: each class's brand-new spells (generated by tools/build-class-spells.py)",
        "-- " + "-" * 98,
        "",
        f"DELETE FROM `spell_template` WHERE `entry` BETWEEN {SPELL_BASE} AND {HELPER2_BASE + 999};",
        f"DELETE FROM `spell_chain` WHERE `spell_id` BETWEEN {SPELL_BASE} AND {HELPER2_BASE + 999};",
        f"DELETE FROM `wildcards_ability` WHERE `card_id` BETWEEN {CARD_BASE} AND {CARD_BASE + 999};",
        f"DELETE FROM `creature_template` WHERE `entry` BETWEEN {CREATURE_BASE} AND {CREATURE_BASE + 98};",
        f"DELETE FROM `gameobject_template` WHERE `entry` BETWEEN {OBJECT_BASE} AND {OBJECT_BASE + 98};",
        "",
    ]
    client.append("id\tbase\tkind\tname\tlevel\tschool\tpower\tcost\tcooldown_ms\tbp1\tper_level1\tbp2\tper_level2\t"
                  "icon_from\tvisual_from\tevolve_a\tevolve_b\trarity\tdescription\textra\trank")
    fx_rows.append("kind\tfirst_id\tlast_id\tclass\tcolour\tcolour2\tspell\trecipe")
    creature_n = object_n = 0

    for ci, (cls_name, cls_id, colour, colour2) in enumerate(CLASSES):
        spells = SPELLS[ci]
        if len(spells) != 8:
            raise SystemExit(f"{cls_name}: {len(spells)} spells, not 8")
        sql.append(f"-- ==== {cls_name} ====")
        for si, spell in enumerate(spells):
            name = spell["name"]
            levels = ranks(spell["level"], spell["ult"])
            first = SPELL_BASE + ci * 100 + si * 10
            card = CARD_BASE + ci * 10 + si
            refs = {}
            if spell["summon"]:
                creature_n += 1
                refs["summon"] = CREATURE_BASE + creature_n - 1
                s = spell["summon"]
                sql.append(f"-- {s['name']}: the creature {name} summons")
                sql.append("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")
                sql.append(f"CREATE TEMPORARY TABLE `wc_creature` AS SELECT * FROM `creature_template` WHERE `entry` = {s['base']} ORDER BY `patch` DESC LIMIT 1;")
                sql.append(f"UPDATE `wc_creature` SET `entry` = {refs['summon']}, `patch` = 0, `name` = {q(s['name'])}, `subname` = '', "
                           "`level_min` = 1, `level_max` = 60, `faction` = 35, `npc_flags` = 0, `gossip_menu_id` = 0, `rank` = 0, `unit_class` = 1, "
                           f"`health_multiplier` = {s['health']}, `damage_multiplier` = {s['damage']}, `armor_multiplier` = {s['armor']}, "
                           "`loot_id` = 0, `pickpocket_loot_id` = 0, `skinning_loot_id` = 0, `gold_min` = 0, `gold_max` = 0, `xp_multiplier` = 0, "
                           "`script_name` = '', `ai_name` = '', `spell_list_id` = 0, `equipment_id` = 0, `vendor_id` = 0, `trainer_id` = 0;")
                sql.append("INSERT INTO `creature_template` SELECT * FROM `wc_creature`;")
                sql.append("DROP TEMPORARY TABLE IF EXISTS `wc_creature`;")

            for r, level in enumerate(levels, start=1):
                entry = first + r - 1
                helper_entry = HELPER_BASE + ci * 100 + si * 10 + r - 1
                values = Values(spell["values"], level, r)
                refs["helper"] = helper_entry
                if spell["trap"]:
                    object_n += 1
                    refs["trap"] = OBJECT_BASE + object_n - 1
                    sql.append(f"-- {spell['trap']['name']} rank {r}: the trap it places")
                    sql.append(f"DELETE FROM `gameobject_template` WHERE `entry` = {refs['trap']};")
                    sql.append("INSERT INTO `gameobject_template` (`entry`, `patch`, `type`, `displayId`, `name`, `icon`, `faction`, `flags`, `size`, "
                               "`data0`, `data1`, `data2`, `data3`, `data4`, `data5`, `data6`, `data7`, `data8`, `data9`, `data10`, `data11`, `data12`, "
                               "`data13`, `data14`, `data15`, `data16`, `data17`, `data18`, `data19`, `data20`, `data21`, `data22`, `data23`, "
                               "`mingold`, `maxgold`, `script_name`) "
                               f"SELECT {refs['trap']}, 0, 6, `displayId`, {q(spell['trap']['name'])}, '', 0, 0, 1, "
                               f"`data0`, 0, 5, {helper_entry}, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '' "
                               "FROM `gameobject_template` WHERE `entry` = 2561 ORDER BY `patch` DESC LIMIT 1;")

                power_type, cost = mana_cost(spell, cls_id, level)
                desc = spell["desc"](values)
                cols = dict(CLEAR)
                cols.update({
                    "entry": entry, "build": 5875, "name": q(name), "nameSubtext": q(f"Rank {r}"),
                    "description": q(desc), "auraDescription": q(desc), "school": spell["school"],
                    "powerType": power_type, "manaCost": cost,
                    "castingTimeIndex": lookup(CAST_TIME, spell["cast"], "cast time", name),
                    "recoveryTime": spell["cd"], "rangeIndex": lookup(RANGE, spell["range"], "range", name),
                    "durationIndex": lookup(DURATION, spell["dur"], "duration", name) if spell["dur"] else 0,
                    "speed": spell["speed"], "spellLevel": level, "baseLevel": level,
                    "maxLevel": 0, "equippedItemClass": -1, "equippedItemSubClassMask": 0, "equippedItemInventoryTypeMask": 0,
                })
                if spell["targets"] is not None:
                    cols["targets"] = spell["targets"]
                if spell["attributes"] is not None:
                    cols["attributes"] = spell["attributes"]
                    cols["attributesEx"] = 0
                if spell["attributes"] == ATTR_ABILITY and spell["range"] == 5:
                    # A melee strike: needs a melee weapon, as its base (Sinister Strike) does.
                    for column in ("equippedItemClass", "equippedItemSubClassMask", "equippedItemInventoryTypeMask"):
                        del cols[column]
                if spell["script"] == "swap_friendly":
                    cols["category"] = 1900 + ci * 10 + si
                    cols["categoryRecoveryTime"] = spell["cd"]
                    cols["recoveryTime"] = 0
                for i in (1, 2, 3):
                    if i <= len(spell["effects"]):
                        cols.update(effect_columns(i, spell["effects"][i - 1], values, name, refs))
                    else:
                        cols.update(empty_effect(i))
                cols.update(spell["extra"])
                kind = "ultimate" if spell["ult"] else "class"
                sql.append(f"-- {name} rank {r} (level {level})")
                spell_rows(sql, entry, spell["base"], cols, spell["icon"])
                prev = entry - 1 if r > 1 else 0
                sql.append(f"INSERT INTO `spell_chain` (`spell_id`, `prev_spell`, `first_spell`, `rank`, `req_spell`, `build_min`, `build_max`) "
                           f"VALUES ({entry}, {prev}, {first}, {r}, 0, 0, 5875);")
                client.append(client_row(entry, spell["base"], kind, name, level, spell["school"], power_type, cost,
                                         spell["cd"] or cols.get("categoryRecoveryTime", 0), spell["icon"], desc, cols, f"Rank {r}"))

                for helper_key, helper_base in (("helper", HELPER_BASE), ("helper2", HELPER2_BASE)):
                    helper = spell[helper_key]
                    if not helper:
                        continue
                    helper_entry = helper_base + ci * 100 + si * 10 + r - 1
                    hcols = dict(CLEAR)
                    hcols.update({
                        "entry": helper_entry, "build": 5875, "name": q(helper["name"]), "nameSubtext": q(f"Rank {r}"),
                        "description": q(helper["desc"] or desc), "auraDescription": q(helper["desc"] or desc),
                        "school": helper["school"], "powerType": 0, "manaCost": 0, "castingTimeIndex": 1,
                        "recoveryTime": 0, "rangeIndex": lookup(RANGE, helper["range"], "range", name),
                        "durationIndex": lookup(DURATION, helper["dur"], "duration", name) if helper["dur"] else 0,
                        "speed": 0, "spellLevel": level, "baseLevel": level, "maxLevel": 0, "targets": helper["targets"],
                        "equippedItemClass": -1, "equippedItemSubClassMask": 0, "equippedItemInventoryTypeMask": 0,
                        "startRecoveryCategory": 0, "startRecoveryTime": 0,
                        "channelInterruptFlags": 0, "interruptFlags": 0,
                    })
                    if spell["script"] == "swap_friendly":
                        # The friendly side of a two-way spell: cast in its place on an ally.
                        hcols.update({"castingTimeIndex": cols["castingTimeIndex"], "manaCost": cost, "powerType": power_type,
                                      "category": cols["category"], "categoryRecoveryTime": cols["categoryRecoveryTime"],
                                      "channelInterruptFlags": 16388, "interruptFlags": 15,
                                      "startRecoveryCategory": 133, "startRecoveryTime": 1500})
                    for i in (1, 2, 3):
                        if i <= len(helper["effects"]):
                            hcols.update(effect_columns(i, helper["effects"][i - 1], values, name, refs))
                        else:
                            hcols.update(empty_effect(i))
                    hcols.update(helper["extra"])
                    sql.append(f"-- {name} rank {r}: helper {helper['name']}")
                    spell_rows(sql, helper_entry, helper["base"], hcols, spell["icon"])
                    client.append(client_row(helper_entry, helper["base"], "helper", helper["name"], level, helper["school"],
                                             hcols["powerType"], hcols["manaCost"], 0, spell["icon"], desc, hcols, f"Rank {r}"))

            weight = 100
            sql.append(
                "INSERT INTO `wildcards_ability` (`card_id`, `spell_id`, `class_id`, `kind`, `rarity`, `min_level`, `weight`, `class_only`, `enabled`, `comment`) "
                f"VALUES ({card}, {first}, {cls_id}, {6 if spell['ult'] else 5}, {3 if spell['ult'] else min(2, si // 2)}, {spell['level']}, "
                f"{weight}, 1, 1, {q(name + ' (' + cls_name + (' ultimate' if spell['ult'] else ' class spell') + ')')});")
            sql.append("")

            last = first + len(levels) - 1
            fx_rows.append(f"spell\t{first}\t{last}\t{cls_id}\t{colour}\t{colour2}\t{name}\t{spell['fx']}")
            if spell["trap"]:
                fx_rows.append(f"object\t{refs['trap'] - len(levels) + 1}\t{refs['trap']}\t{cls_id}\t{colour}\t{colour2}\t{name}\t{spell['fx'].replace('trap=', 'aura=')}")
            if spell["summon"]:
                fx_rows.append(f"creature\t{refs['summon']}\t{refs['summon']}\t{cls_id}\t{colour}\t{colour2}\t{name}\t{spell['fx'].replace('summon=', 'aura=')}")
            for helper_key, helper_base in (("helper", HELPER_BASE), ("helper2", HELPER2_BASE)):
                if spell[helper_key]:
                    hfirst = helper_base + ci * 100 + si * 10
                    fx_rows.append(f"spell\t{hfirst}\t{hfirst + len(levels) - 1}\t{cls_id}\t{colour}\t{colour2}\t{name}\t{helper_fx(spell)}")

    sql += [
        "DROP TEMPORARY TABLE IF EXISTS `wc_spell`;",
        "",
        "-- End of migration.",
        "END IF;",
        "END??",
        "DELIMITER ;",
        "CALL add_migration();",
        "DROP PROCEDURE IF EXISTS add_migration;",
    ]
    with open(SQL, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(sql) + "\n")
    with open(CLIENT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(client) + "\n")
    os.makedirs(os.path.dirname(FX), exist_ok=True)
    with open(FX, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(fx_rows) + "\n")
    total = sum(len(ranks(s["level"], s["ult"])) for c in SPELLS for s in c)
    print(f"{sum(len(c) for c in SPELLS)} class spells, {total} ranks -> {os.path.relpath(SQL, ROOT)}, "
          f"{os.path.relpath(CLIENT, ROOT)} and {os.path.relpath(FX, ROOT)}")


def helper_fx(spell):
    """What the client draws when a spell's helper (its aura's or trap's spell) goes off."""
    recipe = spell["fx"]
    if "trap=" in recipe:
        return "burst=" + recipe.split("trap=")[1].split(";")[0]
    if spell["script"] == "swap_friendly":
        return recipe
    if spell["name"] == "Wings of Dawn":
        return "impact=sparkle"
    if spell["name"] == "Static Field":
        return "impact=sparks"
    if spell["name"] == "Bloom":
        return "impact=petals"
    if spell["name"] == "Nightshade Toxin":
        return "impact=poison"
    if spell["name"] == "Feral Pounce":
        return "impact=stars"
    if spell["name"] == "Radiant Charge":
        return "impact=flash"
    return "impact=burst"


if __name__ == "__main__":
    main()

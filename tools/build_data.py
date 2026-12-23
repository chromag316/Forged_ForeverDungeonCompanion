"""Build Data/Dungeons.lua: every WoW Forever dungeon, its bosses in kill order
and the loot each boss drops.

Sources (each passed on the command line):

  --wago      folder with CSV exports of the Forever client's tables from
              wago.tools (https://wago.tools/db2/<Table>/csv?build=<build>):
              DungeonEncounter.csv (the bosses, their names and order),
              ItemSparse.csv (item quality), WMOAreaTable_forever.csv (room names);
              UiMapAssignment_classic.csv and WMOAreaTable_classic.csv from a
              Burning Crusade Classic build (the dungeon maps' world bounds and the
              rooms on each floor, which Forever's client lacks). (c) Blizzard
              Entertainment, used as facts.
  --wmo-groups  the rooms' world boxes, from tools/wmo_groups.py
  --forevercore  ForeverCore's sql/custom/world folder, GPL-2.0
              https://github.com/advocaite/TrinityCore/tree/forever
              creature_loot_template and reference_loot_template: the world
              baseline (VMaNGOS 1.12 loot) and every Forever change after it,
              applied in file order
  --polestar  Polestar forever-db data folder (npc.jsonl, spawn.jsonl), GPL-3.0
              https://github.com/fitzforge/polestar/tree/main/forever-db
              Forever NPC names, levels and spawn maps, to find each boss's NPC
  --itemdb    Polestar's addon/Polestar_ItemDB folder (Items.lua, Forever.lua), GPL-3.0
              gear quality where the wago ItemSparse export lacks the item
  --eglink    EG Link output for WoW Forever, CC BY 4.0, data from Efficient Games
              https://github.com/JIVESCORP/eg-link-output-wowf (data/wowf/<build>/)
              encounters.json: the NPC of an encounter, where players fought it

Run:  python -I tools/build_data.py --wago ... --forevercore ... --polestar ... --itemdb ... --eglink ...
          --wmo-groups ... --out Data/Dungeons.lua
"""

import argparse
import csv
import glob
import json
import os
import re
import sys
from collections import defaultdict

# The dungeons: instance map ID, name, in no particular order (the
# addon sorts by name). Wings: the boss list's sections, each with its bosses' encounter names.
DUNGEONS = [
    (389, "Ragefire Chasm", None),
    (36, "The Deadmines", None),
    (43, "Wailing Caverns", None),
    (33, "Shadowfang Keep", None),
    (48, "Blackfathom Deeps", None),
    (34, "The Stockade", None),
    (90, "Gnomeregan", None),
    (47, "Razorfen Kraul", None),
    (189, "Scarlet Monastery", [
        ("Graveyard", ["Interrogator Vishas", "Bloodmage Thalnos"]),
        ("Library", ["Houndmaster Loksey", "Arcanist Doan"]),
        ("Armory", ["Herod"]),
        ("Cathedral", ["High Inquisitor Fairbanks", "High Inquisitor Whitemane"]),
    ]),
    (129, "Razorfen Downs", None),
    (70, "Uldaman", None),
    (209, "Zul'Farrak", None),
    (349, "Maraudon", None),
    (109, "Sunken Temple", None),
    (230, "Blackrock Depths", None),
    (229, "Blackrock Spire", [
        ("Lower", ["Highlord Omokk", "Shadow Hunter Vosh'gajin", "War Master Voone", "Mother Smolderweb",
                   "Urok Doomhowl", "Quartermaster Zigris", "Halycon", "Gizrul the Slavener",
                   "Overlord Wyrmthalak"]),
        ("Upper", ["Pyroguard Emberseer", "Warchief Rend Blackhand", "The Beast", "General Drakkisath",
                   "Lord Valthalak", "Mor Grayhoof"]),
    ]),
    (429, "Dire Maul", [
        ("East", ["Zevrim Thornhoof", "Hydrospawn", "Lethtendris", "Pusillin", "Alzzin the Wildshaper",
                  "Isalien", "Tsu'zee"]),
        ("West", ["Tendris Warpwood", "Illyanna Ravenoak", "Magister Kalendris", "Immol'thar",
                  "Prince Tortheldrin", "Lord Hel'nurath"]),
        ("North", ["Guard Mol'dar", "Stomper Kreeg", "Guard Fengus", "Guard Slip'kik", "Captain Kromcrush",
                   "Cho'Rush the Observer", "King Gordok"]),
    ]),
    (289, "Scholomance", None),
    (329, "Stratholme", [
        ("Main Gate", ["Hearthsinger Forresten", "Timmy the Cruel", "Malor the Zealous", "Cannon Master Willey",
                       "Archivist Galford", "Balnazzar", "The Unforgiven", "Crimson Hammersmith", "Ezra Grimm",
                       "Postmaster Malown", "Skul", "Jarien and Sothos"]),
        ("Service Entrance", ["Baroness Anastari", "Nerub'enkan", "Maleki the Pallid", "Magistrate Barthilas",
                              "Ramstein the Gorger", "Baron Rivendare", "Black Guard Swordsmith", "Stonespine"]),
    ]),
    # Forever's own dungeons
    (3065, "The Hall of Thanes", None),
    (2999, "Ruins of Lordaeron", None),
    (2998, "Excavation Site: Wetlands", None),
    (2959, "City of Dalaran", None),
    (2970, "The Drowned City", None),
    (3039, "Krol'dok Stronghold", None),
    (2994, "Alcaz Prison", None),
    (2974, "Blackmaw Hold", None),
    (3001, "The Shaper's Terrace", None),
]

# Encounters that are a group of NPCs, or whose NPC has another name.
ENCOUNTER_NPC_NAMES = {
    "The Lost Dwarves": ["Baelog", "Eric \"The Swift\"", "Olaf"],
    "Ring of Law": ["Gorosh the Dervish", "Grizzle", "Eviscerator", "Ok'thor the Breaker", "Anub'shiah",
                    "Hedrum the Creeper"],
    "The Vault": ["Watchman Doomgrip"],
    "The Seven": ["Anger'rel", "Seeth'rel", "Dope'rel", "Gloom'rel", "Vile'rel", "Hate'rel", "Doom'rel"],
    "Theldren": ["Theldren"],
    "Jarien and Sothos": ["Jarien", "Sothos"],
    "Geilhast": ["Gelihast"],
    "Kirtonos": ["Kirtonos the Herald"],
    "Ras Frostwhisperer": ["Ras Frostwhisper"],
    "Infurnus": ["Magmatus"],  # The Hall of Thanes' third boss is the NPC Magmatus
    "Deathless Guardians": ["Deathless Guardian", "Deathless Marrow", "Deathless Watcher", "Deathless Sorcerer"],
    "Ravasaur Hunters": ["Ravasaur Hunter"],
    "Handler Ashka": ["War Handler Ashka"],
    "Overseer Mugg": ["Overlord Mugg"],
}

# Rare elites inside the dungeons that have no encounter (those that have one
# are told by the client's rank, see read_rares): name and, in a
# dungeon with wings, the wing. (Outside the instance, so not here: Trigore,
# Boahn, Digmaster Shovelphlange, Marisa du'Paige, Dire Maul's arena.)
RARES = {
    33: [("Deathsworn Captain", None)],
    34: [("Bruegal Ironknuckle", None)],
    43: [("Deviate Faerie Dragon", None)],
    47: [("Blind Hunter", None), ("Earthcaller Halmgar", None)],
    90: [("Dark Iron Ambassador", None)],
    189: [("Fallen Champion", "Graveyard"), ("Ironspine", "Graveyard"), ("Azshir the Sleepless", "Graveyard")],
    209: [("Dustwraith", None), ("Sandarr Dunereaver", None), ("Zerillis", None)],
    229: [("Spirestone Lord Magus", "Lower"), ("Spirestone Battle Lord", "Lower"), ("Spirestone Butcher", "Lower"),
          ("Ghok Bashguud", "Lower"), ("Crystal Fang", "Lower"), ("Bannok Grimaxe", "Lower"),
          ("Burning Felguard", "Lower"), ("Jed Runewatcher", "Upper")],
    230: [("Panzor the Invincible", None)],
    349: [("Meshlok the Harvester", None)],
}

# NPCs fought in another boss's encounter, with loot of their own: it goes to
# that boss.
ENCOUNTER_PARTNERS = {
    "High Inquisitor Whitemane": ["Scarlet Commander Mograine"],
    "Warchief Rend Blackhand": ["Gyth"],
    "Jammal'an the Prophet": ["Ogom the Wretched"],
    "Warder Stilgiss": ["Verek"],
}
# Encounters whose NPC the names lead astray: Mana Elemental's boss was renamed
# Arcanic Enigma (EG Link's kills are of that NPC).
ENCOUNTER_NPC_IDS = {3301: [246016]}
# Encounters whose loot is in a chest: its gameobject_loot_template entry.
ENCOUNTER_CHESTS = {"The Seven": 12260}  # Chest of The Seven
# Boss drops players got (EG Link's loot.json) that ForeverCore's tables lack:
# listed with chance 0, shown as unknown.
OBSERVED_LOOT = {
    "Arcanist Doan": [274293, 274294],       # Spellsever Crossbow, Library Walkers
    "Plugger Spazzring": [276877],           # Brewmancer Nightcap
    "Golem Lord Argelmach": [273127],        # Golem Heart
    "Mother Smolderweb": [249521],           # Formula: Dormant Heart of the Mountain
    "Doctor Theolen Krastinov": [273118],    # Blueprint: Plague Doctor's Laboratory
}

# The uiMap each view in Data/Maps.lua shows, in its order (Blizzard's maps are
# the classic uiMaps' images; None = a painted map, which has no world bounds,
# so its bosses get no pin). Dungeons left out have only painted maps. Blackrock
# Spire's seventh level is from before the uiMaps and has none, but shares the
# other six's bounds.
VIEW_UIMAPS = {
    389: [213], 36: [291, 292], 43: [279], 33: [310, 311, 316, 313, 315], 48: [221, 222, 223],
    34: [225], 90: [226, 227, 228, 229], 47: [301], 189: [302, 303, 304, 305], 129: [300],
    70: [230, 231], 209: [219], 349: [280, 281], 109: [220], 230: [242, 243],
    229: [253, 252, 251, 250, 254, 255, 255], 429: [239, 240, 236, 237, 238, 235], 329: [317, 318],
}
# Bosses whose view the rooms can't tell (Blackrock Spire's seven floors share
# one box and Forever renumbered its rooms): the view, read off the skulls on
# Blizzard's maps, or None for no pin.
PIN_VIEWS = {
    (48, "Old Serra'kis"): 3,  # his pool is a room of both the second and third maps
    (229, "Highlord Omokk"): 2, (229, "Shadow Hunter Vosh'gajin"): 3, (229, "War Master Voone"): 4,
    (229, "Mother Smolderweb"): 3, (229, "Quartermaster Zigris"): 5, (229, "Halycon"): 5,
    (229, "Overlord Wyrmthalak"): 6, (229, "Pyroguard Emberseer"): 6,
    (229, "Warchief Rend Blackhand"): 7, (229, "The Beast"): 7, (229, "General Drakkisath"): 7,
    (33, "Odo the Blindwatcher"): 3, (90, "Crowd Pummeler 9-60"): 3, (230, "Fineous Darkvire"): 1, (230, "General Angerforge"): 2,
    # Rares, by their height and the floor each map draws there.
    (33, "Deathsworn Captain"): 3, (229, "Spirestone Lord Magus"): 2, (229, "Spirestone Battle Lord"): 2,
    (229, "Spirestone Butcher"): 2, (229, "Ghok Bashguud"): 5, (229, "Crystal Fang"): 3, (229, "Jed Runewatcher"): 7,
    # In caves Blizzard's map, drawn after they were closed off, doesn't show.
    (43, "Lord Pythas"): None, (43, "Skum"): None, (43, "Deviate Faerie Dragon"): None,
}
# Bosses without a spawn of their own (summoned, or an event): the view and the
# spot, in pixels of the 1002 x 668 map, of the skull Blizzard printed for them
# (Ring of Law and Theldren: the arena; Gahz'rilla: his gong; Gizrul comes to Halycon's
# lair). Bosses that share a spot are set side by side.
FIXED_PINS = {
    (36, "Sneed"): (1, 504, 578), (43, "Mutanus the Devourer"): (1, 344, 92), (90, "Grubbis"): (1, 775, 445),
    (129, "Tuten'kash"): (1, 592, 227), (109, "Avatar of Hakkar"): (1, 241, 304),
    (209, "Gahz'rilla"): (1, 328, 290), (209, "Nekrum Gutchewer"): (1, 280, 113),
    (209, "Shadowpriest Sezz'ziz"): (1, 308, 113), (230, "Ring of Law"): (2, 491, 597), (230, "Theldren"): (2, 519, 597),
    (229, "Urok Doomhowl"): (1, 454, 369), (229, "Gizrul the Slavener"): (5, 366, 559),
    (329, "Balnazzar"): (1, 204, 547), (329, "Ramstein the Gorger"): (2, 452, 133),
}
# DungeonEncounter difficulties a dungeon run has: 0 = all, 1 = Normal (the
# others are Season of Discovery's and raids').
DIFFICULTIES = ("0", "1")

GROUP_MARGIN = 2.0  # yards a spawn may lie outside a room's box and still be in it

# Loot: items under this quality (2 = Uncommon) aren't listed, nor items under
# this chance in percent.
MIN_QUALITY = 2
MIN_CHANCE = 0.5
# An item the dungeon's other creatures drop too, or many of its bosses, at a
# low chance, or any item under DUNGEON_DROP_CHANCE (Forever's dungeon-wide
# recipe drops, mostly) is listed once, under Dungeon drops.
SHARED_BOSSES = 3
SHARED_MAX_CHANCE = 5.0
DUNGEON_DROP_CHANCE = 2.0
# A reference loot table used by more loot tables than this is a pool of world
# drops, not the boss's own loot.
MAX_REFERENCE_USERS = 12

LOOT_COLUMNS = ["Entry", "ItemType", "Item", "Chance", "QuestRequired", "LootMode", "GroupId", "MinCount",
                "MaxCount", "Comment"]
LOOT_TABLES = ("creature_loot_template", "reference_loot_template")
CHEST_TABLE = "gameobject_loot_template"


# --- SQL -----------------------------------------------------------------------

def sql_values(text):
    """Every parenthesised value tuple in an INSERT ... VALUES text, values as
    Python ints, floats or strings."""
    rows, i, n = [], 0, len(text)
    while i < n:
        if text[i] != "(":
            i += 1
            continue
        i += 1
        row, cur, in_str, quoted = [], [], False, False
        while i < n:
            c = text[i]
            if in_str:
                if c == "\\" and i + 1 < n:
                    cur.append(text[i + 1])
                    i += 2
                    continue
                if c == "'":
                    if i + 1 < n and text[i + 1] == "'":
                        cur.append("'")
                        i += 2
                        continue
                    in_str = False
                else:
                    cur.append(c)
            elif c == "'":
                in_str, quoted = True, True
            elif c in ",)":
                row.append(convert("".join(cur).strip(), quoted))
                cur, quoted = [], False
                if c == ")":
                    i += 1
                    break
            else:
                cur.append(c)
            i += 1
        rows.append(row)
    return rows


def convert(v, quoted):
    if v.upper() == "NULL" and not quoted:
        return None
    try:
        return int(v)
    except ValueError:
        try:
            return float(v)
        except ValueError:
            return v


def statements(text):
    """Split a SQL file into statements (on ';' outside strings), comments gone."""
    out, cur, i, n, in_str = [], [], 0, len(text), False
    start = 0
    while i < n:
        c = text[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if c == "'":
                in_str = False
        elif c == "'":
            in_str = True
        elif c == "-" and text.startswith("--", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            cur.append(text[start:i])
            i, start = j, j
            continue
        elif c == "/" and text.startswith("/*", i):
            j = text.find("*/", i)
            j = n if j < 0 else j + 2
            cur.append(text[start:i])
            i, start = j, j
            continue
        elif c == ";":
            cur.append(text[start:i])
            out.append("".join(cur).strip())
            cur, start = [], i + 1
        i += 1
    cur.append(text[start:])
    rest = "".join(cur).strip()
    if rest:
        out.append(rest)
    return out


class LootDB:
    """creature_loot_template and reference_loot_template rows, keyed by
    (Entry, ItemType, Item) in each table."""

    def __init__(self):
        self.tables = {t: {} for t in LOOT_TABLES + (CHEST_TABLE,)}
        self.skipped = defaultdict(int)

    def apply_file(self, path):
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        if not any(t in text for t in self.tables):
            return
        temp = {}  # the file's temporary tables: name -> rows
        for stmt in statements(text):
            head = stmt[:200]
            verb = stmt.split(None, 1)[0].upper() if stmt else ""
            m = re.match(r"(?is)CREATE\s+TEMPORARY\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?`(\w+)`", stmt)
            if m:
                temp[m.group(1)] = []
                continue
            m = re.match(r"(?is)(?:INSERT(?:\s+IGNORE)?|REPLACE)\s+INTO\s+`(\w+)`\s*\(([^)]*)\)\s*VALUES\s*(.*)$", stmt)
            if m and m.group(1) in temp:
                cols = [c.strip(" `") for c in m.group(2).split(",")]
                temp[m.group(1)] += [dict(zip(cols, v)) for v in sql_values(m.group(3)) if len(v) == len(cols)]
                continue
            table = next((t for t in self.tables if "`%s`" % t in head), None)
            if not table:
                continue
            if verb in ("INSERT", "REPLACE"):
                self.insert(table, stmt, path, temp)
            elif verb == "DELETE":
                self.delete(table, stmt, path, temp)
            # UPDATEs only move chances of quest items and comments; skipped.

    def put(self, table, row, ignore):
        row.setdefault("GroupId", 0)
        row.setdefault("MaxCount", 1)
        row.setdefault("QuestRequired", 0)
        row.setdefault("ItemType", 0)
        rows = self.tables[table]
        key = (row["Entry"], row["ItemType"], row["Item"])
        if not (ignore and key in rows):
            rows[key] = row

    def insert(self, table, stmt, path, temp):
        ignore = "IGNORE" in stmt[:30].upper()
        m = re.match(r"(?is)(?:INSERT(?:\s+IGNORE)?|REPLACE)\s+INTO\s+`\w+`\s*(\(([^)]*)\))?\s*VALUES\s*(.*)$", stmt)
        if m:
            cols = [c.strip(" `") for c in m.group(2).split(",")] if m.group(2) else LOOT_COLUMNS
            for values in sql_values(m.group(3)):
                if len(values) == len(cols):
                    self.put(table, dict(zip(cols, values)), ignore)
            return
        # INSERT ... SELECT <columns or values> FROM <a temporary table, or a
        # UNION ALL of value rows>: its WHERE checks that the boss uses its own
        # loot id, taken as true; NOT EXISTS of the loot row makes it an INSERT IGNORE.
        m = re.match(r"(?is)(?:INSERT(?:\s+IGNORE)?|REPLACE)\s+INTO\s+`\w+`\s*\(([^)]*)\)\s*SELECT\s+(?:DISTINCT\s+)?(.*?)\s+FROM\s+(.*)$", stmt)
        if not m:
            self.skipped["insert-select " + os.path.basename(path)] += 1
            return
        ignore = ignore or bool(re.search(r"NOT\s+EXISTS\s*\(\s*SELECT\s+1\s+FROM\s+`creature_loot_template`", stmt, re.I))
        cols = [c.strip(" `") for c in m.group(1).split(",")]
        exprs = [e.strip() for e in split_commas(m.group(2))]
        source = m.group(3).lstrip()
        if source.startswith("("):
            inner = source[1:matching_paren(source, 0)]
            src_rows = union_rows(inner)
        else:
            t = re.match(r"`(\w+)`", source)
            src_rows = temp.get(t.group(1)) if t else None
        if src_rows is None or len(exprs) != len(cols):
            self.skipped["insert-select " + os.path.basename(path)] += 1
            return
        getters = []
        for e in exprs:
            g = re.fullmatch(r"(?:`?\w+`?\.)?`(\w+)`(?:\s+AS\s+`?\w+`?)?", e, re.I)
            if g:
                getters.append((lambda c: lambda r: r.get(c))(g.group(1)))
                continue
            g = re.fullmatch(r"(-?[0-9.]+|'(?:[^']|'')*')(?:\s+AS\s+`?\w+`?)?", e, re.I)
            if g:
                lit = g.group(1)
                v = lit[1:-1].replace("''", "'") if lit.startswith("'") else convert(lit, False)
                getters.append((lambda v: lambda r: v)(v))
                continue
            self.skipped["insert-select " + os.path.basename(path)] += 1
            return
        for src in src_rows:
            self.put(table, {c: get(src) for c, get in zip(cols, getters)}, ignore)

    def delete(self, table, stmt, path, temp):
        m = re.match(r"(?is)DELETE\s+FROM\s+`\w+`\s*(?:WHERE\s+(.*))?$", stmt)
        rows = self.tables[table]
        if not m:
            # DELETE l FROM <loot> l JOIN <temporary table> x ON x.`A` = l.`A` AND ...
            j = re.match(r"(?is)DELETE\s+(\w+)\s+FROM\s+`\w+`\s+(?:AS\s+)?\1\s+(?:INNER\s+)?JOIN\s+`(\w+)`\s+(?:AS\s+)?(\w+)\s+ON\s+(.*?)(?:\s+WHERE\s+.*)?$", stmt)
            if not j or j.group(2) not in temp:
                self.skipped["delete-join " + os.path.basename(path)] += 1
                return
            pairs = re.findall(r"(\w+)\.`(\w+)`\s*=\s*(\w+)\.`(\w+)`", j.group(4))
            keys = []
            for a, ca, b, cb in pairs:
                keys.append((ca, cb) if a == j.group(3) else (cb, ca))  # (temp column, loot column)
            if not keys:
                self.skipped["delete-join " + os.path.basename(path)] += 1
                return
            gone = {tuple(r.get(tc) for tc, _ in keys) for r in temp[j.group(2)]}
            for key in [k for k, row in rows.items() if tuple(row.get(lc) for _, lc in keys) in gone]:
                del rows[key]
            return
        if not m.group(1):
            rows.clear()
            return
        test = where(m.group(1))
        if test is None:
            self.skipped["where " + os.path.basename(path)] += 1
            return
        for key in [k for k, row in rows.items() if test(row)]:
            del rows[key]


def where(clause):
    """A test for a WHERE clause of simple conditions joined by AND and OR,
    or None when it has a form this doesn't know."""
    # A creature's loot id looked up in creature_template_difficulty: the
    # loot id is the creature's entry.
    clause = re.sub(r"\(\s*SELECT\s+`LootID`\s+FROM\s+`creature_template_difficulty`\s+WHERE\s+`Entry`\s*=\s*(\d+)[^)]*\)",
                    r"\1", clause, flags=re.I)
    return expr_test(clause.strip())


def expr_test(text):
    text = text.strip()
    while text.startswith("(") and matching_paren(text, 0) == len(text) - 1:
        text = text[1:-1].strip()
    for op in ("OR", "AND"):
        parts = split_op(text, op)
        if len(parts) > 1:
            tests = [expr_test(p) for p in parts]
            if any(t is None for t in tests):
                return None
            if op == "OR":
                return lambda r: any(t(r) for t in tests)
            return lambda r: all(t(r) for t in tests)
    p = text
    m = re.fullmatch(r"`(\w+)`\s*(=|<>|!=)\s*('?)([^']*)\3", p)
    if m:
        col, op, val = m.group(1), m.group(2), convert(m.group(4), m.group(3) == "'")
        return (lambda c, v, neg: lambda r: (r.get(c) == v) != neg)(col, val, op != "=")
    m = re.fullmatch(r"`(\w+)`\s+(NOT\s+)?IN\s*\(([^()]*)\)", p, re.I)
    if m:
        vals = {convert(v.strip().strip("'"), False) for v in m.group(3).split(",") if v.strip()}
        return (lambda c, vs, neg: lambda r: (r.get(c) in vs) != neg)(m.group(1), vals, bool(m.group(2)))
    m = re.fullmatch(r"`(\w+)`\s+LIKE\s+'(.*)'", p, re.I | re.S)
    if m:
        rx = re.compile("^" + ".*".join(re.escape(s) for s in m.group(2).replace("''", "'").split("%")) + "$", re.S)
        return (lambda c, x: lambda r: isinstance(r.get(c), str) and bool(x.match(r[c])))(m.group(1), rx)
    m = re.fullmatch(r"\(\s*((?:`\w+`\s*,\s*)+`\w+`)\s*\)\s+IN\s*\((.*)\)", p, re.S)
    if m:
        cols = re.findall(r"`(\w+)`", m.group(1))
        tuples = {tuple(int(x) for x in t.split(",")) for t in re.findall(r"\(\s*(-?\d+(?:\s*,\s*-?\d+)*)\s*\)", m.group(2))}
        return (lambda cs, ts: lambda r: tuple(r.get(c) for c in cs) in ts)(cols, tuples)
    return None


def split_op(text, op):
    parts, depth, cur, i, n = [], 0, [], 0, len(text)
    pat = re.compile(r"\s+%s\s+" % op, re.I)
    while i < n:
        c = text[i]
        if c == "'":
            j = i + 1
            while j < n and not (text[j] == "'" and not text.startswith("''", j)):
                j += 2 if text.startswith("''", j) else 1
            cur.append(text[i:j + 1])
            i = j + 1
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        if depth == 0:
            m = pat.match(text, i)
            if m:
                parts.append("".join(cur))
                cur = []
                i = m.end()
                continue
        cur.append(c)
        i += 1
    parts.append("".join(cur))
    return parts


def matching_paren(text, i):
    depth, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "'":
            i += 1
            while i < n and not (text[i] == "'" and not text.startswith("''", i)):
                i += 2 if text.startswith("''", i) else 1
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return n


def union_rows(text):
    """Rows of SELECT <value> AS `name`, ... UNION ALL SELECT <value>, ...;
    the names come from the first SELECT."""
    names, rows = None, []
    for part in re.split(r"(?i)\bUNION\s+ALL\b", text):
        part = re.sub(r"(?is)^\s*SELECT\s+", "", part.strip())
        exprs = [e.strip() for e in split_commas(part)]
        if names is None:
            names = [(re.search(r"(?i)\s+AS\s+`?(\w+)`?$", e) or [None, None])[1] for e in exprs]
        values = []
        for e in exprs:
            e = re.sub(r"(?i)\s+AS\s+`?\w+`?$", "", e)
            values.append(e[1:-1].replace("''", "'") if e.startswith("'") else convert(e, False))
        rows.append(dict(zip(names, values)))
    return rows


def split_commas(text):
    parts, depth, cur, in_str = [], 0, [], False
    for c in text:
        if c == "'":
            in_str = not in_str
        if in_str:
            cur.append(c)
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        if c == "," and depth == 0:
            parts.append("".join(cur))
            cur = []
        else:
            cur.append(c)
    parts.append("".join(cur))
    return parts


# --- Loot ----------------------------------------------------------------------

def group_chances(rows):
    """Each row's chance to drop when its table is rolled once, in percent."""
    out = []
    groups = defaultdict(list)
    for row in rows:
        if row["GroupId"]:
            groups[row["GroupId"]].append(row)
        else:
            out.append((row, float(row["Chance"] or 0)))
    for members in groups.values():
        explicit = sum(float(r["Chance"] or 0) for r in members)
        zero = [r for r in members if not r["Chance"]]
        share = max(0.0, 100.0 - explicit) / len(zero) if zero else 0.0
        for r in members:
            out.append((r, float(r["Chance"]) if r["Chance"] else share))
    return out


def boss_loot(db, entry, ref_users, quality, table="creature_loot_template"):
    """{ itemID: chance in percent } of a creature's (or, by table, a chest's) loot, without quest items,
    world-drop pools and items under MIN_QUALITY."""
    loot = defaultdict(float)
    creature = [r for (e, _, _), r in db.tables[table].items() if e == entry]

    def walk(rows, factor, depth):
        for row, chance in group_chances(rows):
            if row["QuestRequired"]:
                continue
            p = factor * chance / 100.0
            if row["ItemType"] == 1:
                ref = row["Item"]
                if depth > 3 or ref_users.get(ref, 0) > MAX_REFERENCE_USERS:
                    continue
                refrows = refs.get(ref, [])
                walk(refrows, p * max(1, row["MaxCount"] or 1), depth + 1)
            elif row["ItemType"] == 0:  # 2 and 3 are currencies and tracking quests
                item = row["Item"]
                if quality.get(item, MIN_QUALITY) < MIN_QUALITY:
                    continue
                loot[item] += p

    refs = db.refs
    walk(creature, 1.0, 0)
    return {i: min(100.0, c * 100.0) for i, c in loot.items() if c * 100.0 >= MIN_CHANCE}


# --- Inputs --------------------------------------------------------------------

def read_csv(path):
    with open(path, encoding="utf-8") as f:
        return list(csv.DictReader(f))


def read_jsonl(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def read_itemdb(folder):
    """{ itemID: quality } from Polestar's item stat lines ("<id>\t<inv> <ilvl> <req> <quality> ...");
    Forever.lua's lines win over Items.lua's."""
    quality = {}
    for name in ("Items.lua", "Forever.lua"):
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            for line in f:
                m = re.match(r"^(\d+)\t\d+ \d+ \d+ (\d) \d+ \d+", line)
                if m:
                    quality[int(m.group(1))] = int(m.group(2))
    return quality


def read_rares(folder):
    """The NPCs the live client was sent as rare elite (2) or rare (4)."""
    with open(os.path.join(folder, "creature_details.enUS.json"), encoding="utf-8") as f:
        return {int(i) for i, d in json.load(f)["creatures"].items() if d.get("classification") in (2, 4)}


def read_spawns(folder, npc_ids):
    """{ npcID: [(map, x, y, z)] } of each NPC's spawns in ForeverCore's world
    baseline (its creature table)."""
    out = {}
    for path in sorted(glob.glob(os.path.join(folder, "*_world_forever_baseline_*.sql"))):
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        # (guid, id, map, zoneId, areaId, 'spawnDifficulties', phaseUseFlags, PhaseId,
        #  PhaseGroup, terrainSwapMap, modelid, equipment_id, position_x, position_y, position_z, ...)
        for m in re.finditer(r"\(\d+,(\d+),(\d+),-?\d+,-?\d+,'[^']*',(?:-?\d+,){6}(-?[0-9.]+),(-?[0-9.]+),(-?[0-9.]+),", text):
            if int(m.group(1)) in npc_ids:
                out.setdefault(int(m.group(1)), []).append((int(m.group(2)),) + tuple(float(m.group(g)) for g in (3, 4, 5)))
    return out


def read_uimaps(path, classic_areas):
    """From UiMapAssignment: { uiMap: (minX, minY, maxX, maxY) } world yards (x north,
    y west), { (map, WMO group ID): set of uiMaps } and { (map, room name): set of
    uiMaps } (room names from WMOAreaTable: { WMO group ID: name })."""
    bounds, groups, names = {}, {}, {}
    for r in read_csv(path):
        ui, gid = int(r["UiMapID"]), int(r["WMOGroupID"])
        if ui not in bounds and float(r["Region_0"]) > -9000:
            bounds[ui] = tuple(float(r[k]) for k in ("Region_0", "Region_1", "Region_3", "Region_4"))
        groups.setdefault((int(r["MapID"]), gid), set()).add(ui)
        if classic_areas.get(gid):
            names.setdefault((int(r["MapID"]), classic_areas[gid]), set()).add(ui)
    return bounds, groups, names


def read_areas(path):
    """{ WMO group ID: room name } from WMOAreaTable."""
    return {int(r["WMOGroupID"]): r["AreaName_lang"].strip() for r in read_csv(path)}


def norm(name):
    return re.sub(r"[^a-z0-9]", "", name.lower())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--wago", required=True)
    ap.add_argument("--forevercore", required=True)
    ap.add_argument("--polestar", required=True)
    ap.add_argument("--itemdb", required=True)
    ap.add_argument("--eglink", required=True)
    ap.add_argument("--wmo-groups", required=True, help="WMO group boxes (JSON) from the client")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    encounters = read_csv(os.path.join(args.wago, "DungeonEncounter.csv"))
    quality = read_itemdb(args.itemdb)
    quality.update({int(r["ID"]): int(r["OverallQualityID"]) for r in read_csv(os.path.join(args.wago, "ItemSparse.csv"))})

    npcs = {r["id"]: r for r in read_jsonl(os.path.join(args.polestar, "npc.jsonl"))}
    on_map = defaultdict(set)
    for s in read_jsonl(os.path.join(args.polestar, "spawn.jsonl")):
        if s.get("kind") == "npc":
            on_map[s["map"]].add(s["id"])
    by_name = defaultdict(list)
    for npc in npcs.values():
        if "name" in npc:
            by_name[norm(npc["name"])].append(npc["id"])

    with open(os.path.join(args.eglink, "encounters.json"), encoding="utf-8") as f:
        eg = json.load(f)["encounters"]
    eg_bosses = {int(k): v["bosses"] for k, v in eg.items() if v.get("bosses")}

    print("Reading ForeverCore loot...", file=sys.stderr)
    db = LootDB()
    for path in sorted(glob.glob(os.path.join(args.forevercore, "*.sql"))):
        db.apply_file(path)
    if os.environ.get("LOOT_CACHE"):  # while working on the script: the tables, parsed once
        import pickle
        with open(os.environ["LOOT_CACHE"], "wb") as f:
            pickle.dump(db.tables, f)
    for k, v in sorted(db.skipped.items()):
        print("  skipped %d %s" % (v, k), file=sys.stderr)
    db.refs = defaultdict(list)
    for (e, _, _), row in db.tables["reference_loot_template"].items():
        db.refs[e].append(row)
    ref_users = defaultdict(set)
    for table in LOOT_TABLES:
        for (e, t, item), row in db.tables[table].items():
            if t == 1:
                ref_users[item].add((table, e))
    ref_users = {k: len(v) for k, v in ref_users.items()}
    has_loot = {e for (e, _, _) in db.tables["creature_loot_template"]}

    def find_npcs(map_id, enc_id, name):
        ids = ENCOUNTER_NPC_IDS.get(enc_id) or eg_bosses.get(enc_id) or named_npcs(map_id, ENCOUNTER_NPC_NAMES.get(name, [name]))
        return ids + [i for i in named_npcs(map_id, ENCOUNTER_PARTNERS.get(name, [])) if i not in ids]

    def named_npcs(map_id, names):
        found = []
        for n in names:
            ids = by_name.get(norm(n), [])
            here = [i for i in ids if i in on_map[map_id]]
            pick = here or [i for i in ids if i in has_loot] or ids
            # Several NPCs of the name: the one with loot, else the highest rank.
            pick = sorted(pick, key=lambda i: (i not in has_loot, -npcs[i].get("rank", 0), i))
            if pick:
                found.append(pick[0])
        return found

    ui_bounds, ui_groups, ui_names = read_uimaps(
        os.path.join(args.wago, "UiMapAssignment_classic.csv"),
        read_areas(os.path.join(args.wago, "WMOAreaTable_classic.csv")))
    forever_areas = read_areas(os.path.join(args.wago, "WMOAreaTable_forever.csv"))
    with open(args.wmo_groups, encoding="utf-8") as f:
        wmo_groups = {int(k): v for k, v in json.load(f).items()}
    pin_npcs = set()
    for map_id, _, _ in DUNGEONS:
        if map_id in VIEW_UIMAPS:
            for r in encounters:
                if int(r["MapID"]) == map_id and r["DifficultyID"] in DIFFICULTIES:
                    pin_npcs.update(find_npcs(map_id, int(r["ID"]), r["Name_lang"]))
            pin_npcs.update(named_npcs(map_id, [n for n, _ in RARES.get(map_id, [])]))
    spawns = read_spawns(args.forevercore, pin_npcs)

    def view_of(map_id, x, y, z):
        """The view (1-based) a spot is on: the uiMap of the smallest room (WMO
        group) around it, else the smallest of the views' uiMaps around it."""
        views = VIEW_UIMAPS[map_id]
        around = []
        for uid, x0, y0, z0, x1, y1, z1 in wmo_groups.get(map_id, []):
            m = GROUP_MARGIN
            if x0 - m <= x <= x1 + m and y0 - m <= y <= y1 + m and z0 - m <= z <= z1 + m:
                around.append(((x1 - x0) * (y1 - y0) * (z1 - z0), uid))
        for _, uid in sorted(around):
            # Forever rebuilt some dungeons (Blackrock Spire and Depths, Stratholme)
            # with new group IDs: those rooms are matched by name, when the name
            # is on only one of the dungeon's uiMaps.
            uis = ui_groups.get((map_id, uid)) or ui_names.get((map_id, forever_areas.get(uid)))
            if not uis or ((map_id, uid) not in ui_groups and len(uis) > 1):
                continue
            for ui in sorted(uis):
                if ui in views:
                    return views.index(ui) + 1
            return None  # a room of a uiMap without a view of ours (e.g. a painted map's)
        best = None
        for i, ui in enumerate(views):
            box = ui_bounds.get(ui) if ui else None
            if box and box[0] <= x <= box[2] and box[1] <= y <= box[3]:
                area = (box[2] - box[0]) * (box[3] - box[1])
                if best is None or area < best[0]:
                    best = (area, i + 1)
        return best and best[1]

    def pin_for(map_id, ids, name):
        if (map_id, name) in FIXED_PINS:
            view, x, y = FIXED_PINS[map_id, name]
            return view, x / 1002, y / 668
        if map_id not in VIEW_UIMAPS or PIN_VIEWS.get((map_id, name), 0) is None:
            return None
        for i in ids:
            for spawn_map, x, y, z in spawns.get(i, []):
                if spawn_map != map_id:
                    continue
                view = PIN_VIEWS.get((map_id, name)) or view_of(map_id, x, y, z)
                if not view:
                    continue
                min_x, min_y, max_x, max_y = ui_bounds[VIEW_UIMAPS[map_id][view - 1]]
                pin = (view, (max_y - y) / (max_y - min_y), (max_x - x) / (max_x - min_x))
                if 0 <= pin[1] <= 1 and 0 <= pin[2] <= 1:
                    return pin
        print("  no pin for NPC %s on map %d" % (ids, map_id), file=sys.stderr)
        return None

    rares = read_rares(args.eglink)
    out_dungeons = []
    for map_id, name, wings in DUNGEONS:
        rows = [r for r in encounters if int(r["MapID"]) == map_id and r["DifficultyID"] in DIFFICULTIES]
        rows.sort(key=lambda r: int(r["OrderIndex"]))
        wing_of = {}
        for wi, (_, names) in enumerate(wings or []):
            for n in names:
                wing_of[n] = wi
        bosses = []
        fights = [(int(r["ID"]), r["Name_lang"]) for r in rows]
        for rare, wing_name in RARES.get(map_id, []):
            fights.append((None, rare))
            if wing_name:
                wing_of[rare] = [w for w, _ in wings].index(wing_name)
        for enc_id, enc_name in fights:
            ids = find_npcs(map_id, enc_id, enc_name)
            if not ids:
                print("  %s: no NPC for %s (%s)" % (name, enc_name, enc_id), file=sys.stderr)
            loot = defaultdict(float)
            for i in ids:
                for item, chance in boss_loot(db, i, ref_users, quality).items():
                    loot[item] = max(loot[item], chance)
            if enc_name in ENCOUNTER_CHESTS:
                loot.update(boss_loot(db, ENCOUNTER_CHESTS[enc_name], ref_users, quality, CHEST_TABLE))
            levels = [lv for i in ids for lv in (npcs.get(i, {}).get("level_min"), npcs.get(i, {}).get("level_max")) if lv]
            wing = wing_of.get(enc_name)
            if wings and wing is None:
                print("  %s: %s is in no wing" % (name, enc_name), file=sys.stderr)
            bosses.append(dict(encounter=enc_id, rare=enc_id is None or bool(ids and ids[0] in rares), name=enc_name, npcs=ids, pin=pin_for(map_id, ids, enc_name), level=max(levels) if levels else None,
                               wing=wing, loot=sorted(loot.items(), key=lambda kv: (-quality.get(kv[0], 0), -kv[1], kv[0]))))
            if not loot:
                print("  %s: %s has no loot" % (name, enc_name), file=sys.stderr)
        if wings:
            bosses.sort(key=lambda b: (b["wing"] if b["wing"] is not None else 99))
        holders = defaultdict(list)
        for b in bosses:
            for item, chance in b["loot"]:
                holders[item].append(chance)
        boss_npcs = {i for b in bosses for i in b["npcs"]}
        trash = {row["Item"] for (e, t, _), row in db.tables["creature_loot_template"].items()
                 if t == 0 and e in on_map[map_id] and e not in boss_npcs and not row["QuestRequired"]}
        shared = {i for i, cs in holders.items()
                  if max(cs) < DUNGEON_DROP_CHANCE
                  or (max(cs) < SHARED_MAX_CHANCE and (len(cs) >= SHARED_BOSSES or i in trash))}
        for b in bosses:
            b["loot"] = [(i, c) for i, c in b["loot"] if i not in shared]
            b["loot"] += [(i, 0) for i in OBSERVED_LOOT.get(b["name"], []) if i not in holders]
        drops = sorted(((i, max(holders[i])) for i in shared), key=lambda kv: (-quality.get(kv[0], 0), kv[0]))
        out_dungeons.append(dict(map=map_id, name=name, wings=[w for w, _ in wings or []], bosses=bosses,
                                 drops=drops))

    write_lua(args.out, out_dungeons)
    print("%d dungeons, %d bosses, %d loot rows" % (
        len(out_dungeons), sum(len(d["bosses"]) for d in out_dungeons),
        sum(len(b["loot"]) for d in out_dungeons for b in d["bosses"])), file=sys.stderr)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_lua(path, dungeons):
    lines = [
        "-- Generated by tools/build_data.py. Do not edit: rebuild it.",
        "-- Bosses and their order: the WoW Forever client's DungeonEncounter table (c) Blizzard Entertainment.",
        "-- Loot: ForeverCore (advocaite/TrinityCore, branch forever, GPL-2.0), its world baseline and",
        "-- Forever changes, and boss spawns. Map bounds: Burning Crusade Classic's UiMapAssignment.",
        "-- NPCs: Polestar forever-db (GPL-3.0) and EG Link output for WoW Forever",
        "-- (CC BY 4.0, data from Efficient Games, https://efficient.games). See Data/LICENSE.",
        "",
        "local _, ns = ...",
        "",
        "-- ns.DUNGEONS[i] = { map = instance map ID, name, wings = { names } | nil, bosses = {",
        "--   { name, encounter = DungeonEncounter ID | nil, rare = true | nil, npc = NPC ID, level, wing = index | nil,",
        "--     pin = { map view, x, y } | nil: where the boss is on the map, 0-1 from its top left,",
        "--     loot = { itemID, chance in percent (0 = unknown), itemID, chance, ... } } },",
        "--   drops = { itemIDs } | nil: low-chance items many of its bosses drop }",
        "ns.DUNGEONS = {",
    ]
    for d in dungeons:
        lines.append("    { map = %d, name = %s," % (d["map"], lua_str(d["name"])))
        if d["wings"]:
            lines.append("      wings = { %s }," % ", ".join(lua_str(w) for w in d["wings"]))
        lines.append("      bosses = {")
        for b in d["bosses"]:
            loot = ", ".join("%d, %s" % (item, ("%.1f" % c).rstrip("0").rstrip(".")) for item, c in b["loot"])
            fields = ["name = %s" % lua_str(b["name"])]
            if b["encounter"]:
                fields.append("encounter = %d" % b["encounter"])
            if b["rare"]:
                fields.append("rare = true")
            if b["npcs"]:
                fields.append("npc = %d" % b["npcs"][0])
            if b["level"]:
                fields.append("level = %d" % b["level"])
            if b["wing"] is not None:
                fields.append("wing = %d" % (b["wing"] + 1))
            if b["pin"]:
                fields.append("pin = { %d, %.4f, %.4f }" % b["pin"])
            fields.append("loot = { %s }" % loot)
            lines.append("        { %s }," % ", ".join(fields))
        lines.append("      },")
        if d["drops"]:
            lines.append("      drops = { %s }," % ", ".join(str(i) for i, _ in d["drops"]))
        lines.append("    },")
    lines.append("}")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()

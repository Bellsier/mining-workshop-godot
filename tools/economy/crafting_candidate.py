"""Crafting economy candidate (design 5cd0614, v0.5): build the separate data table and check its arithmetic.

    python -I tools/economy/crafting_candidate.py build   # writes docs/economy/crafting-50-candidate.json
    python -I tools/economy/crafting_candidate.py check   # recomputes everything, prints ECONOMY CANDIDATE PASS

Nothing here is read by the game. The live catalog (data/web_catalog.json), save IDs, prices, times, regions
and recipes are only read, never written. The source document is kept verbatim in docs/economy/source/ and
its git blob id is checked, so the table cannot drift from what the director reviewed.
"""
import hashlib
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "docs/economy/source/CRAFTING_ECONOMY_INTEGRATED_VALIDATION_V0_5.md"
SOURCE_COMMIT = "5cd0614a4f809ad9b5e2e57e82723306e304a4a9"
SOURCE_BLOB = "cbd711e0e6c734ec351deabfb7a89433f815179c"
CATALOG = ROOT / "data/web_catalog.json"
ORES_GD = ROOT / "scripts/world/frontier_ores.gd"
OUT = ROOT / "docs/economy/crafting-50-candidate.json"

# Existing recipe keys in table order (rows 1-18 of the source), by their Korean names in the source.
EXISTING_KEYS = ["steel", "coalBrick", "alloy", "crystalAlloy", "specialAlloy", "precisionPart", "relicPart",
    "quantumCore", "plasmaCore", "ironTool", "manaLamp", "crystalLens", "steelGear", "relicOrnament",
    "manaEngine", "starLens", "plasmaCell", "precisionMachine"]

# Proposal only: the calculation mapping of the source (section 4). Status says what is settled.
MAPPING = [
    {"key": "iron", "ore": "철", "status": "aliased_in_preview", "proposal": "keep key; alias candidate once equal"},
    {"key": "coal", "ore": "석탄", "status": "aliased_in_preview", "proposal": "keep key; explicit alias candidate"},
    {"key": "mana", "ore": "마정석", "status": "aliased_in_preview", "proposal": "names match; check unlock/yield when regions change"},
    {"key": "crystal", "ore": "수정", "status": "aliased_in_preview_unconfirmed", "proposal": "keep separate until 결정 = 수정 is confirmed"},
    {"key": "rareMetal", "ore": "고대 합금석", "status": "calculation_only", "proposal": "keep; never auto-replace a generic rare metal"},
    {"key": "relic", "ore": "유물 결정", "status": "calculation_only", "proposal": "keep; separate raw relic from village/story relic"},
    {"key": "cosmicShard", "ore": "별빛 결정", "status": "calculation_only", "proposal": "keep separate until its role is known"},
    {"key": "plasma", "ore": "용암 결정", "status": "calculation_only", "proposal": "keep separate until its role is known"},
]


def num(text):
    return int(text.replace(",", "").replace("*", "").strip())


def pair(text):
    a, b = text.replace("*", "").split("/")
    return num(a), num(b)


def parse_source():
    text = SOURCE.read_text(encoding="utf-8")
    rows = []
    for line in text.splitlines():
        m = re.match(r"^\| (\d+) \|", line)
        if not m:
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) != 10:
            continue  # the appendix table has 6 columns
        inputs = {}
        for part in cells[2].split(","):
            name, qty = part.strip().rsplit("×", 1)
            inputs[name.strip()] = int(qty)
        rows.append({"no": int(cells[0]), "name": cells[1], "inputs": inputs, "ore_g": num(cells[3]),
            "input_g": num(cells[4]), "candidate": pair(cells[5]), "recommended": pair(cells[6]),
            "total_s": num(cells[7]), "g_per_min": num(cells[8]), "route": cells[9]})
    return text, rows


def ore_values():
    values = {}
    for m in re.finditer(r'^\t"([^"]+)": (\d+),$', ORES_GD.read_text(encoding="utf-8"), re.M):
        values[m.group(1)] = int(m.group(2))
    return values


def git_blob(data: bytes) -> str:
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def build():
    _, rows = parse_source()
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    recipes = {r["key"]: r for r in catalog["recipes"]}
    ores = ore_values()
    items = []
    for row in rows:
        entry = {"no": row["no"], "name": row["name"], "inputs": row["inputs"],
            "candidate": {"sell": row["candidate"][0], "craft_s": row["candidate"][1]},
            "recommended": {"sell": row["recommended"][0], "craft_s": row["recommended"][1]},
            "route": "card" if row["route"] == "카드" else "hut", "source_columns": {"ore_g": row["ore_g"],
                "input_g": row["input_g"], "total_s": row["total_s"], "g_per_min": row["g_per_min"]}}
        if row["no"] <= 18:
            key = EXISTING_KEYS[row["no"] - 1]
            live = recipes[key]
            entry["group"] = "existing"
            entry["key"] = key
            entry["live"] = {"need": live["need"], "sell": live["sell"], "craft_s": live["craftTime"],
                "workshop_only": bool(live.get("workshopOnly", False))}
            entry["note"] = "inputs written in ore terms for costing only (mapping proposal); live recipe unchanged"
        else:
            entry["group"] = "candidate"
            entry["key"] = None  # no save ID is proposed here
        items.append(entry)
    out = {
        "status": "design candidate - not read by the game, not applied",
        "source": {"commit": SOURCE_COMMIT, "path": "docs/CRAFTING_ECONOMY_INTEGRATED_VALIDATION_V0_5.md",
            "blob": SOURCE_BLOB, "copy": "docs/economy/source/CRAFTING_ECONOMY_INTEGRATED_VALIDATION_V0_5.md"},
        "confirmed_ores": ores,
        "existing_resources": [r["key"] for r in catalog["resources"]],
        "mapping_8_to_29": MAPPING,
        "unmatched_existing_keys": [m["key"] for m in MAPPING if m["status"] == "calculation_only"],
        "items": items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
    print("wrote", OUT.relative_to(ROOT))


def check():
    failures = []
    def ok(cond, what):
        if not cond:
            failures.append(what)

    raw = SOURCE.read_bytes()
    ok(git_blob(raw) == SOURCE_BLOB, "source copy is byte-identical to %s (blob %s)" % (SOURCE_COMMIT[:7], SOURCE_BLOB[:7]))
    _, rows = parse_source()
    data = json.loads(OUT.read_text(encoding="utf-8"))
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    recipes = {r["key"]: r for r in catalog["recipes"]}
    ores = ore_values()

    # 1. The 29 confirmed ores: the game's table, the data file and the source sum agree.
    ok(len(ores) == 29 and data["confirmed_ores"] == ores, "29 confirmed ore prices equal scripts/world/frontier_ores.gd")
    ok(sum(ores.values()) == 12776, "29 ore prices sum to 12,776 G as the source says (%d)" % sum(ores.values()))

    # 2. Groups: 18 existing (live recipes unchanged) + 32 candidates.
    items = {it["name"]: it for it in data["items"]}
    ok(len(rows) == 50 and len(data["items"]) == 50, "50 rows in source and data")
    existing = [it for it in data["items"] if it["group"] == "existing"]
    ok(len(existing) == 18 and sorted(it["key"] for it in existing) == sorted(recipes), "18 existing rows = the 18 live recipes")
    for it in existing:
        live = recipes[it["key"]]
        ok(it["live"] == {"need": live["need"], "sell": live["sell"], "craft_s": live["craftTime"],
            "workshop_only": bool(live.get("workshopOnly", False))}, "live values of %s copied unchanged" % it["key"])
        ok(it["candidate"]["sell"] >= 0 and it["candidate"]["craft_s"] == live["craftTime"],
            "existing candidate time of %s is the live craft time" % it["key"])
    for row in rows:
        it = items.get(row["name"])
        ok(it is not None and it["inputs"] == row["inputs"] and (it["recommended"]["sell"], it["recommended"]["craft_s"]) == row["recommended"]
            and (it["candidate"]["sell"], it["candidate"]["craft_s"]) == row["candidate"], "data row %d matches source" % row["no"])

    # 3. References, cycles and recursion.
    def kind(name):
        return "ore" if name in ores else ("item" if name in items else None)
    for it in data["items"]:
        for name in it["inputs"]:
            ok(kind(name) is not None, "%s: input %s is an ore or an item" % (it["name"], name))
    state = {}
    def visit(name, path):
        if state.get(name) == "done":
            return
        ok(state.get(name) != "open", "cycle through %s" % " > ".join(path + [name]))
        if state.get(name) == "open":
            return
        state[name] = "open"
        for child in items[name]["inputs"]:
            if kind(child) == "item":
                visit(child, path + [name])
        state[name] = "done"
    for name in items:
        visit(name, [])

    ore_g, total_s = {}, {}
    def cost(name):
        if name in ores:
            return ores[name], 0
        if name not in ore_g:
            it = items[name]
            g = s = 0
            for child, qty in it["inputs"].items():
                cg, cs = cost(child)
                g += qty * cg
                s += qty * cs
            ore_g[name] = g
            total_s[name] = it["recommended"]["craft_s"] + s
        return ore_g[name], total_s[name]
    for row in rows:
        g, s = cost(row["name"])
        rec_sell = row["recommended"][0]
        immediate = sum(q * (ores[c] if c in ores else items[c]["recommended"]["sell"]) for c, q in row["inputs"].items())
        gpm = round((rec_sell - g) * 60 / s) if s else None
        ok(g == row["ore_g"], "#%d %s ore cost %d = source %d" % (row["no"], row["name"], g, row["ore_g"]))
        ok(s == row["total_s"], "#%d %s total time %d = source %d" % (row["no"], row["name"], s, row["total_s"]))
        ok(immediate == row["input_g"], "#%d %s immediate input %d = source %d" % (row["no"], row["name"], immediate, row["input_g"]))
        ok(gpm is not None and abs(gpm - row["g_per_min"]) <= 1, "#%d %s G/min %s = source %d" % (row["no"], row["name"], gpm, row["g_per_min"]))
        # 4. Profit: the recommended price beats selling the inputs at once and the raw ore.
        ok(rec_sell > immediate and rec_sell > g, "#%d %s sells above its inputs (%d > %d)" % (row["no"], row["name"], rec_sell, immediate))

    # 5. The 32 candidates use all 29 confirmed ores.
    used = set()
    def ores_of(name):
        for child in items[name]["inputs"]:
            if child in ores:
                used.add(child)
            else:
                ores_of(child)
    for it in data["items"]:
        if it["group"] == "candidate":
            ores_of(it["name"])
    ok(used == set(ores), "the 32 candidates use all 29 ores (missing %s)" % sorted(set(ores) - used))

    # 6. The source's FAIL findings are reproduced (they stay proposals until the director decides).
    mapping = {m["key"]: m["ore"] for m in data["mapping_8_to_29"]}
    def live_raw(key):
        return sum(q * (ores[mapping[c]] if c in mapping else live_raw(c)) for c, q in recipes[key]["need"].items())
    below = [k for k, r in recipes.items() if r["sell"] < live_raw(k)]
    ok(sorted(below) == sorted(recipes) and live_raw("steel") == 35 and recipes["steel"]["sell"] == 5,
        "all 18 live prices sit below the mapped raw value (steel 5 G vs 35 G): %s" % below)
    inverted = [it["name"] for it in existing if it["candidate"]["sell"] < sum(
        q * (ores[c] if c in ores else items[c]["candidate"]["sell"]) for c, q in it["inputs"].items())]
    ok(sorted(inverted) == sorted(["마정 엔진", "정밀 기계"]), "draft candidates inverted vs their inputs: %s" % inverted)

    # 7. Nothing in the game reads the candidate file.
    for path in list((ROOT / "scripts").rglob("*.gd")) + [ROOT / "project.godot"]:
        ok("crafting-50-candidate" not in path.read_text(encoding="utf-8"), "%s does not read the candidate table" % path.name)

    if failures:
        for f in failures:
            print("FAIL:", f)
        sys.exit(1)
    print("live below mapped raw value: %d/18 (%s)" % (len(below), ", ".join(below)))
    print("draft candidates below their inputs: %s" % ", ".join(inverted))
    print("ECONOMY CANDIDATE PASS")


if __name__ == "__main__":
    {"build": build, "check": check}[sys.argv[1] if len(sys.argv) > 1 else "check"]()

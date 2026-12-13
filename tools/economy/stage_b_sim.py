"""Economy stage B simulation (design only): what the recommended prices would do to pacing.

    python -I tools/economy/stage_b_sim.py           # prints the tables and ECONOMY STAGE B SIM PASS
    python -I tools/economy/stage_b_sim.py --markdown  # the same tables as Markdown (for docs/economy/stage-b-sim.md)

Reads data/web_catalog.json (live prices, recipes, fixed gold costs), data/economy_values.json (stage A
permit/trade table) and docs/economy/crafting-50-candidate.json (recommended prices). Writes nothing and is
not read by the game. A model, not a play test:
  - Supply is counted in raw ore units (the 8 live resources, each sold at its live base price).
  - Gold per raw unit of a product = sell / raw units in its live recipe (recursive). Crafting time and
    worker throughput are left out: they are the same in both columns unless E8 (times) is also applied.
  - Pacing of a fixed gold cost = raw units you must turn into the reference product to pay it.
"""
import json
import sys
from pathlib import Path

# Always UTF-8: with "python -I" PYTHONIOENCODING is ignored, and a Windows console would write cp949
# (that is how the first markdown table in docs/economy/stage-b-sim.md came out broken).
sys.stdout.reconfigure(encoding="utf-8")

ROOT = Path(__file__).resolve().parents[2]
CATALOG = json.loads((ROOT / "data/web_catalog.json").read_text(encoding="utf-8"))
VALUES = json.loads((ROOT / "data/economy_values.json").read_text(encoding="utf-8"))["recipes"]
CANDIDATE = json.loads((ROOT / "docs/economy/crafting-50-candidate.json").read_text(encoding="utf-8"))

RECIPES = {r["key"]: r for r in CATALOG["recipes"]}
RESOURCES = {r["key"]: r for r in CATALOG["resources"]}
REC = {it["key"]: it["recommended"]["sell"] for it in CANDIDATE["items"] if it.get("group") == "existing"}
B = CATALOG["balance"]

# The product a player would sell to pay each fixed cost at that point of the game (an assumption, shown).
EARLY, MID, LATE = "steel", "alloy", "steelGear"


def raw_units(key, memo={}):
    if key in RESOURCES:
        return 1.0
    if key not in memo:
        r = RECIPES[key]
        memo[key] = sum(raw_units(k) * n for k, n in r["need"].items()) / r.get("out", 1)
    return memo[key]


def products_value(products, prices):
    return sum(prices[k] * n for k, n in products.items())


def fixed_costs():
    """(name, gold, products, reference product)."""
    rows = [("첫 가챠권 기준 골드", B["gacha"]["FIRST_TICKET_GOLD_THRESHOLD"], {}, EARLY),
            ("가챠 1회", B["gacha"]["PULL_COST_GOLD"], {}, EARLY)]
    for r in CATALOG["research"]:
        ref = EARLY if r["cost"]["gold"] <= 1200 else MID if r["cost"]["gold"] <= 80000 else LATE
        rows.append(("연구: " + r["name"], r["cost"]["gold"], r["cost"].get("products", {}), ref))
    w = B["workshop"]
    for n in range(3):
        rows.append(("제작소 %d번째 건설" % (n + 1), round(w["BUILD_COST_BASE"] * w["BUILD_COST_GROWTH"] ** n), {}, EARLY if n == 0 else MID))
    h = B["hq"]
    for n in range(3):
        rows.append(("본부 Lv.%d" % (n + 2), round(h["COST_BASE"] * h["COST_GROWTH"] ** n), {}, EARLY if n == 0 else MID))
    t = B["tunnel"]
    rows.append(("터널 의뢰", t["COMMISSION_GOLD"], t["COMMISSION_PRODUCTS"], MID))
    return rows


def tables():
    live = {k: RECIPES[k]["sell"] for k in RECIPES}
    rec = dict(live)
    rec.update(REC)
    prod = []
    for k in RECIPES:
        u = raw_units(k)
        prod.append({"key": k, "name": RECIPES[k]["name"], "raw": u, "live": live[k], "rec": rec[k],
                     "live_per_raw": live[k] / u, "rec_per_raw": rec[k] / u, "speed": rec[k] / live[k],
                     "permit": VALUES[k]["permitCost"], "trade": VALUES[k]["tradeValue"]})
    pace = []
    for name, gold, products, ref in fixed_costs():
        # Products a cost asks for are made, not bought: count their raw units the same in both columns.
        product_raw = sum(raw_units(k) * n for k, n in products.items())
        live_raw = gold / (live[ref] / raw_units(ref)) + product_raw
        rec_raw = gold / (rec[ref] / raw_units(ref)) + product_raw
        pace.append({"name": name, "gold": gold, "ref": RECIPES[ref]["name"], "live_raw": live_raw,
                     "rec_raw": rec_raw, "ratio": live_raw / rec_raw})
    return prod, pace


def check(prod, pace):
    fails = []
    if len(prod) != 18 or set(REC) != set(RECIPES):
        fails.append("the 18 live recipes and the 18 recommended prices line up")
    for p in prod:
        if p["permit"] != p["live"] * B["selling"]["AUTO_SELL_COST_MULTIPLIER"] or p["trade"] != p["live"]:
            fails.append("%s: stage A table still equals the live formulas" % p["key"])
        if p["rec"] < p["live"]:
            fails.append("%s: a recommended price is never below the live one" % p["key"])
    if any(r["ratio"] < 1.0 for r in pace):
        fails.append("pacing only gets faster with higher prices and the same fixed costs")
    return fails


def fmt(x):
    return "{:,.0f}".format(x) if x >= 100 else "{:,.1f}".format(x)


def main():
    prod, pace = tables()
    md = "--markdown" in sys.argv
    out = []
    if md:
        out.append("| 품목 | 원광 수 | 현행 판매가 | 권장 | 현행 G/원광 | 권장 G/원광 | 배율 | 허가비(A단계 고정) |")
        out.append("|---|---:|---:|---:|---:|---:|---:|---:|")
        for p in prod:
            out.append("| %s | %s | %d | %d | %s | %s | ×%.1f | %s |" % (p["name"], fmt(p["raw"]), p["live"], p["rec"],
                       fmt(p["live_per_raw"]), fmt(p["rec_per_raw"]), p["speed"], fmt(p["permit"])))
        out.append("")
        out.append("| 고정비 | 골드 | 기준 품목 | 현행 필요 원광 | 권장가 필요 원광 | 빨라지는 배율 |")
        out.append("|---|---:|---|---:|---:|---:|")
        for r in pace:
            out.append("| %s | %s | %s | %s | %s | ×%.1f |" % (r["name"], fmt(r["gold"]), r["ref"], fmt(r["live_raw"]),
                       fmt(r["rec_raw"]), r["ratio"]))
    else:
        for p in prod:
            out.append("%-18s raw=%6.1f live=%4d rec=%5d  G/raw %6.2f -> %7.2f  x%.1f" % (p["key"], p["raw"], p["live"], p["rec"],
                       p["live_per_raw"], p["rec_per_raw"], p["speed"]))
        for r in pace:
            out.append("%-24s %8s G  raw %10.0f -> %9.0f  x%.1f" % (r["name"], r["gold"], r["live_raw"], r["rec_raw"], r["ratio"]))
    print("\n".join(out))
    fails = check(prod, pace)
    if fails:
        for f in fails:
            print("FAIL: " + f)
        sys.exit(1)
    print("ECONOMY STAGE B SIM PASS")


if __name__ == "__main__":
    main()

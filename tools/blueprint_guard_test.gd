extends SceneTree
## Guards the BLUEPRINT_V3 values the user agreed (appendix B) and the rules for what is not decided yet
## (docs/qa/blueprint-v3-coverage.md): the build must not quietly change or invent them.
##   godot --headless --path . --script res://tools/blueprint_guard_test.gd
## Prints "BLUEPRINT GUARD PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const Ores = preload("res://scripts/world/frontier_ores.gd")

const RESOURCE_IDS := ["iron", "coal", "mana", "crystal", "rareMetal", "relic", "cosmicShard", "plasma"]
const UNMAPPED := ["rareMetal", "relic", "cosmicShard", "plasma"]
const RESEARCH_IDS := ["workshopBuild", "autoCraftDevice", "deliveryContract", "tunnelWork", "explorationGear",
	"geologicalSurvey", "workshopExpansion", "tradeExpansion", "fastTrade"]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/web_catalog.json"))

	# B.2.1: the eight existing resource IDs stay; four keep no counterpart among the 29 ores.
	_check(catalog.resources.map(func(r: Dictionary) -> String: return str(r.key)) == RESOURCE_IDS, "the eight resource IDs are kept in order")
	_check(Ores.EXISTING.values() == ["coal", "iron", "mana", "crystal"], "only coal, iron, mana and crystal are matched to table ores")
	for id: String in UNMAPPED:
		_check(not id in Ores.EXISTING.values() and not Ores.VALUES.has(id) and game.ore_sale_value(id) == 0, "%s is not matched to any table ore and has no ore price" % id)
	for ore: String in Ores.EXISTING:
		_check(game.ore_sale_value(ore) == 0, "%s keeps the existing sale path (no second price)" % ore)
	_check(Ores.VALUES.size() == 29, "the price table keeps 29 ores")

	# B.2: research IDs and the 18 recipe cards stay; no 50-product table exists, so none is invented.
	_check(catalog.research.map(func(r: Dictionary) -> String: return str(r.key)) == RESEARCH_IDS, "the nine research IDs are kept")
	_check(catalog.recipes.size() == 18 and game.data.recipes.size() == 18, "the 18 recipe cards are kept and no products are added")

	# B.2: no depletion yet, so no depletion reward: veins carry no reserve to run out.
	var world: RefCounted = game.world
	var vein: Dictionary = world.mines[0] if not world.mines.is_empty() else {}
	for key: String in ["reserve", "remaining", "depleted", "depletionReward"]:
		_check(not vein.has(key), "veins have no %s field (depletion is not decided)" % key)

	# B.3: 270-day year in seasons of 68/67/68/67, 15 real minutes a day.
	var expect := {0: "1년 봄 1일", 67: "1년 봄 68일", 68: "1년 여름 1일", 134: "1년 여름 67일", 135: "1년 가을 1일",
		202: "1년 가을 68일", 203: "1년 겨울 1일", 269: "1년 겨울 67일", 270: "2년 봄 1일"}
	for day: int in expect:
		game.state.active_seconds = day * 900.0 + 899.0
		_check(game.calendar_caption() == expect[day], "day %d reads %s (got %s)" % [day, expect[day], game.calendar_caption()])

	# B.3: sleep recovers 0/10/25/60 % for under 1 h, 1-3 h, 3-6 h, 6 h or more.
	_check(Workshop.REST_RECOVERY == {0.5: 0, 1.0: 10, 3.0: 25, 6.0: 60}, "rest recovery stays 0/10/25/60 %")

	# 3.1.1: the tunnel takes 600 s of work.
	game.state.gold = 100000.0
	game.state.inventory["alloy"] = 50.0
	game.state.completed_research["tunnelWork"] = true
	_check(game.order_tunnel() and is_equal_approx(game.tunnel_remaining_sec(), 600.0), "the tunnel job is 600 s of work")

	game.queue_free()
	if _failures.is_empty():
		print("BLUEPRINT GUARD PASS")
		quit(0)
	else:
		print("BLUEPRINT GUARD FAIL %d" % _failures.size())
		quit(1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("BLUEPRINT GUARD FAIL ", what)

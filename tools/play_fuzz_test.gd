extends SceneTree
## Random play: the actions the buttons call, in random order with random (also wrong) targets, while time runs.
## After every step gold and stock are finite and not negative, levels stay within their limits and a refused
## action took nothing; every 50 steps the save is loaded back and must hold exactly the same game.
##   godot --headless --path . --script res://tools/play_fuzz_test.gd [-- --trace]
## Same seeds every run. Prints "PLAY FUZZ PASS (<steps> steps)" and exits 0, or the first failures and exits 1.

const Workshop = preload("res://scripts/workshop.gd")
const World = preload("res://scripts/world/world_state.gd")
const SEEDS := [1, 2, 3, 4]
const STEPS := 2500

var _failures := 0
var _steps := 0
var _rng := RandomNumberGenerator.new()
var game: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	game = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	for number: int in SEEDS:
		_rng.seed = number
		seed(number)
		var large := number % 2 == 0
		var world := World.new_game(number, large, 12345)
		if large:
			world.seeded["size"] = World.LARGE_SEEDED_SIZE
		game._restore({"world": world.to_dict()})
		for i in STEPS:
			_step(number, i)
			if _failures > 10:
				break
	print("PLAY FUZZ PASS (%d steps)" % _steps if _failures == 0 else "PLAY FUZZ FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("PLAY FUZZ FAIL ", what)


func _any(list: Array) -> Variant:
	return list[_rng.randi() % list.size()] if not list.is_empty() else ""


func _ids(list: Array, key := "id") -> Array:
	return list.map(func(e: Dictionary) -> String: return str(e[key])) + ["nothing"]


func _action() -> Array:
	var recipes := _ids(game.data.recipes, "key")
	var resources := _ids(game.data.resources, "key")
	var sites := _ids(game.data.sites, "key")
	var companies := _ids(game.data.companies, "key")
	var huts := _ids(game.world.workshops)
	var veins := _ids(game.world.mines)
	var workers := _ids(game.state.characters)
	var yes := _rng.randf() < 0.7
	return _any([
		["mine", [_any(resources)]], ["mine", ["iron"]], ["mine", ["coal"]],
		["secure_vein", [_any(veins)]], ["mine_vein", [_any(veins)]],
		["craft", [_any(recipes)]], ["craft", ["steel"]], ["sell", [_any(recipes)]], ["sell", ["steel"]],
		["hire", [_any(["ticket", "gold", "nothing"])]], ["assign_worker", [_any(workers), _any(resources)]],
		["upgrade_worker", [_any(workers), _any(["mining", "carry", "move", "nothing"])]],
		["unlock", [_any(_ids(game.data.research, "key") + game.PREVIEW_STUDIES.keys())]],
		["open_site", [_any(sites)]], ["expand_base", []], ["upgrade", [_any(_ids(game._upgrade_options()))]],
		["set_auto_craft", [_any(recipes), yes]], ["set_craft_target", [_any(recipes), _rng.randi_range(-5, 40)]],
		["buy_auto_sell", [_any(recipes)]], ["set_auto_sell", [_any(recipes), yes]],
		["plan_hut", []], ["build_hut", [_any(["", "plan"])]], ["upgrade_hut", [_any(huts)]],
		["set_hut_recipe", [_any(huts), _any(recipes + [""])]], ["set_hut_auto", [_any(huts), yes]], ["craft_hut", [_any(huts)]],
		["ship_free", [_any(companies), _any(recipes), _rng.randi_range(-1, 30)]],
		["deliver", [_any(_ids(game.Delivery.offers(game.data, game.state)))]],
		["order_tunnel", []], ["restore_facility", [_any(["appraiser", "museum"])]], ["appraise_relic", [""]],
		["donate_relic", [_any(_ids(game.data.village_relics, "key"))]], ["donate_all_relics", []],
		["donate_specimen", [_any(_ids(game.data.village_specimens, "key"))]],
		["decor_place", [_any(_ids(game.data.village.DECOR, "key")), _rng.randi_range(-1, 30)]],
		["decor_move", [_rng.randi_range(-1, 30), _rng.randi_range(-1, 30)]], ["decor_remove", [_rng.randi_range(-1, 30)]],
		["torch_act", [Vector2(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9)), _any(["up", "down", "left", "right"])]],
		["begin_rest", [_any(["0.5", "1", "3", "6", "2"])]],
		["village_activity", [_any(["freight", "generate", "heat_cook", "plant", "harvest", "fish", "cook", "nothing"])]],
		["visit_frontier", [_any(World.FRONTIER_STOPS.keys())]], ["observe_wildlife", [_any(["moss", "mist", "frost"])]],
		["sell_ore", [_any(World.Ores.VALUES.keys())]], ["record_ore_sample", [_any(World.Ores.VALUES.keys())]],
		["change_travel", [_any(["walk", "horse"])]], ["set_guide_company", [_any(["join", "leave"])]],
	])


func _holdings() -> String:
	return JSON.stringify([game.state.gold, game.state.inventory, game.state.tickets])


func _step(number: int, i: int) -> void:
	_steps += 1
	var action := _action()
	var name := "seed %d step %d %s%s" % [number, i, action[0], action[1]]
	if "--trace" in OS.get_cmdline_user_args():
		print("CASE ", name)
	var before := _holdings()
	var result: Variant = game.callv(action[0], action[1])
	if result is bool and not result:
		_check(_holdings() == before, name + ": refused, but gold, stock or tickets changed")
	_sound(name)
	if i % 40 == 0:
		# The player walks: hidden veins come into view.
		game.world.explore(Vector2(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9)))
	if i % 250 == 0:
		# Wealth comes in so the late systems are reached too.
		game.state.gold += pow(10.0, _rng.randi_range(2, 6))
		for row: Dictionary in game.data.resources + game.data.recipes:
			game._add(row.key, float(_rng.randi_range(0, 30)))
	for t in _rng.randi_range(0, 6):
		game._process(_rng.randf_range(0.0, 0.5))
	_sound(name + " and time")
	if i % 50 == 49:
		_same_after_load(name)


func _sound(name: String) -> void:
	var gold := float(game.state.gold)
	_check(is_finite(gold) and gold >= 0.0, "%s: gold %s" % [name, gold])
	for id: String in game.state.inventory:
		var have := float(game.state.inventory[id])
		_check(is_finite(have) and have >= 0.0, "%s: %s %s" % [name, id, have])
	_check(game.state.characters.size() <= game.worker_cap() and int(game.state.tickets) >= 0, name + ": workers or tickets")
	_check(game.world.workshops.size() <= game.CraftHuts.max_count(game.data, game.state.completed_research), name + ": too many huts")


func _same_after_load(name: String) -> void:
	var text: String = game.export_save()
	if text.is_empty() or not game.import_save(text):
		_check(false, name + ": the save does not load")
		return
	var a: Dictionary = JSON.parse_string(text).state
	var b: Dictionary = JSON.parse_string(game.export_save()).state
	for key: String in a.keys() + b.keys():
		# The ticket clock starts again at every load on purpose, as in the web original.
		if key != "ticket_elapsed":
			_check(a.get(key) == b.get(key), "%s: %s changed by loading: %s -> %s" % [name, key, JSON.stringify(a.get(key)).left(400), JSON.stringify(b.get(key)).left(400)])
	game.snapshot()

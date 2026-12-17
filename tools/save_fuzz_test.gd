extends SceneTree
## Damaged saves never break the running game. Every value of a rich save is taken out, then replaced in turn by values
## of the wrong type or range; the save must then either be refused (the running game stays as it was) or be taken,
## played for a while, drawn (snapshot) and exported to a save that loads again.
##   godot --headless --path . --script res://tools/save_fuzz_test.gd [-- --trace --all]
## Prints "SAVE FUZZ PASS (<cases> cases, <taken> taken)" and exits 0. Script errors fail the run through
## run_godot_qa.sh; --trace names each case first, so an error can be placed. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const World = preload("res://scripts/world/world_state.gd")
## Not a value: the entry is taken out, as in a save from a build that did not have it yet.
const MISSING := "<missing>"
const BAD := [MISSING, null, "x", -1, {}]
## With --all: every kind of wrong value (about four minutes).
const MORE_BAD := [true, "", 2.5, 1e300, [], [1], {"x": 1}, [null]]
const MAX_DEPTH := 5

var _failures := 0
var _cases := 0
var _taken := 0
var _trace := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_trace = "--trace" in OS.get_cmdline_user_args()
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	var seen := {}
	for large: bool in [false, true]:
		var text := _rich_save(game, large)
		var envelope: Dictionary = JSON.parse_string(text)
		_check(game.import_save(text), "the rich save itself loads")
		var paths: Array = []
		_collect(envelope.state, [], paths)
		for path: Array in paths:
			# The 1024 world's save differs from the main one only in some places: those are enough.
			if seen.has(str(path)):
				continue
			seen[str(path)] = true
			for bad: Variant in (BAD + MORE_BAD if "--all" in OS.get_cmdline_user_args() else BAD):
				_case(game, envelope, path, bad)
	if _failures == 0:
		print("SAVE FUZZ PASS (%d cases, %d taken)" % [_cases, _taken])
	else:
		print("SAVE FUZZ FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("SAVE FUZZ FAIL ", what)


## Every system in use: workers, huts, torches, deliveries, village, garden, queue, automation, a rest.
func _rich_save(game: Node, large: bool) -> String:
	var world := World.new_game(42, large, 12345)
	if large:
		world.seeded["size"] = World.LARGE_SEEDED_SIZE
	var inventory := {}
	for row: Dictionary in game.data.resources + game.data.recipes:
		inventory[row.key] = 500.0
	game._restore({"world": world.to_dict(), "gold": 5000000.0, "inventory": inventory, "tickets": 5, "first_ticket": true})
	for row: Dictionary in game.data.research:
		game.unlock(row.key)
	game._ensure_village()
	game.expand_base()
	for i in 3:
		game.hire("gold")
	for i in 2:
		game.build_hut()
	for hut: Dictionary in game.world.workshops:
		game.set_hut_recipe(hut.id, "steelGear")
		game.set_hut_auto(hut.id, true)
	game.craft("ironTool")
	game.buy_auto_sell("steel")
	game.set_auto_craft("coalBrick", true)
	game.set_craft_target("coalBrick", 600)
	game.upgrade("facility:iron")
	game.upgrade("workforce:coal")
	for id: String in ["appraiser", "appraiser", "museum", "museum"]:
		game.restore_facility(id)
	game.state.village.unidentified = 3
	var relic: Dictionary = game.data.village_relics[0]
	game.appraise_relic("")
	game.state.village.owned[relic.key] = 2
	game.donate_relic(relic.key)
	game.donate_specimen(game.data.village_specimens[0].key)
	for cell in 12:
		if game.decor_place(game.decor_selected(), cell):
			break
	game.world.torches.append({"x": 0.5, "y": 3.5})
	game.order_tunnel()
	game.village_activity("fish")
	game.village_activity("plant")
	game.begin_rest("3")
	game.deliver(str(game.snapshot().deliveries[0].id))
	for i in 5:
		game._tick()
	return game.export_save()


func _collect(value: Variant, path: Array, out: Array) -> void:
	if not path.is_empty():
		out.append(path)
	if path.size() >= MAX_DEPTH:
		return
	if value is Dictionary:
		for key: String in value:
			_collect(value[key], path + [key], out)
	elif value is Array:
		# One entry of each list: the others have the same shape.
		for index in mini(1, value.size()):
			_collect(value[index], path + [index], out)


func _case(game: Node, envelope: Dictionary, path: Array, bad: Variant) -> void:
	_cases += 1
	var changed := envelope.duplicate(true)
	var at: Variant = changed.state
	for i in path.size() - 1:
		at = at[path[i]]
	if bad is String and bad == MISSING:
		if at is Array:
			at.remove_at(path[-1])
		else:
			at.erase(path[-1])
	else:
		at[path[-1]] = bad
	var name := "%s = %s" % ["/".join(path.map(func(p: Variant) -> String: return str(p))), JSON.stringify(bad)]
	if _trace:
		print("CASE ", name)
	var before: String = game.export_save()
	var taken: Variant = game.import_save(JSON.stringify(changed))
	if taken != true:
		_check(game.export_save() == before, name + ": a refused save changed the running game")
		return
	_taken += 1
	for i in 12:
		game._process(0.1)
	var shown: Variant = game.snapshot()
	_check(shown is Dictionary and not shown.is_empty(), name + ": the game cannot be drawn")
	game.hire("gold")
	game.deliver("")
	game.unlock("geologicalSurvey")
	var text: String = game.export_save()
	_check(not text.is_empty() and game.import_save(text), name + ": the game cannot save and load again")
	_check(float(game.state.gold) >= 0.0 and is_finite(float(game.state.gold)), name + ": gold %s" % game.state.gold)

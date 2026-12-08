extends SceneTree
## The 18 existing recipe cards: missing materials, one payout per craft, and a restart mid-craft.
##   godot --headless --path . --script res://tools/craft_queue_test.gd
## Prints "CRAFT QUEUE PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := _game()
	_check(game.data.recipes.size() == 18, "the catalogue keeps 18 recipes (got %d)" % game.data.recipes.size())
	var recipe := _timed_recipe(game)
	_check(not recipe.is_empty(), "a timed recipe card exists")
	if recipe.is_empty():
		_finish()
		return
	var id := str(recipe.key)

	# Missing materials: nothing is taken and nothing starts.
	game.state.inventory = {}
	var before: Dictionary = game.state.inventory.duplicate()
	_check(not game.craft(id), "a craft without materials is refused")
	_check(game.state.inventory == before and not game.state.queue.has(id), "a refused craft takes nothing")

	# Enough for exactly one craft.
	for need: String in recipe.need:
		game.state.inventory[need] = float(recipe.need[need])
	_check(game.craft(id), "a craft with materials starts")
	_check(not game.craft(id), "the same card cannot start twice")
	for need: String in recipe.need:
		_check(float(game.state.inventory.get(need, 0)) == 0.0, "%s was taken once" % need)

	# Restart mid-craft: the queue comes back and finishes once.
	var copy := _game()
	_check(copy.import_save(game.export_save()), "the save with a running craft imports")
	_check(copy.state.queue.has(id), "the running craft survives the restart")
	var ticks := int(ceil(float(recipe.craftTime) / Workshop.TICK)) + 20
	for i in ticks:
		copy._tick()
	_check(not copy.state.queue.has(id), "the craft finishes")
	_check(is_equal_approx(float(copy.state.inventory.get(id, 0)), float(recipe.out)), "the craft pays out exactly once (%s)" % copy.state.inventory.get(id, 0))
	for i in 50:
		copy._tick()
	_check(is_equal_approx(float(copy.state.inventory.get(id, 0)), float(recipe.out)), "no second payout after more ticks")
	copy.queue_free()
	game.queue_free()
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("CRAFT QUEUE PASS")
		quit(0)
	else:
		print("CRAFT QUEUE FAIL %d" % _failures.size())
		quit(1)


func _game() -> Node:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	return game


func _timed_recipe(game: Node) -> Dictionary:
	for row: Dictionary in game.data.recipes:
		if float(row.craftTime) > 0.0 and not row.get("workshopOnly", false) and not row.need.is_empty():
			return row
	return {}


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("CRAFT QUEUE FAIL ", what)

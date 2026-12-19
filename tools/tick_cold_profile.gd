extends SceneTree
## COLD TICK PROFILE (measurement only, no budget): where save_performance_test.gd's "first tick" and "1000 ticks
## with 8 huts" spend their time. Same setup (8 automatic huts, plenty of stock). The first tick is split into the
## village layout (_ensure_village) and the rest; the 1000 ticks are timed whole, then each part of _tick is timed
## alone 1000 times on its own copy of the game (the village check, the technology record, the mining rates, the
## recipe cards, the huts, trade and orders, auto-sell).
##   MINING_QA_ISOLATED=1 XDG_DATA_HOME=<empty temp dir> godot --headless --path . --script res://tools/tick_cold_profile.gd
## Prints the times in ms, then "TICK COLD PROFILE DONE".

const Workshop = preload("res://scripts/workshop.gd")
const Delivery = preload("res://scripts/workshop_delivery.gd")


func _initialize() -> void:
	call_deferred("_run")


func _ms(since: int) -> float:
	return (Time.get_ticks_usec() - since) / 1000.0


func _game() -> Node:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game.state.completed_research.merge({"workshopBuild": true, "autoCraftDevice": true, "workshopExpansion": true}, true)
	game.state.gold = 1e9
	game.state.inventory.merge({"iron": 1e6, "coal": 1e6, "steelGear": 2.0, "manaEngine": 1.0}, true)
	for i in 8:
		game.build_hut()
		var hut: Dictionary = game.world.workshops.back()
		game.set_hut_recipe(hut.id, "steel" if i % 2 == 0 else "ironTool")
		game.set_hut_auto(hut.id, true)
	game.state.inventory.coalBrick = 1e5
	return game


func _part(name: String, work: Callable) -> void:
	var game := _game()
	game._tick()
	var started := Time.get_ticks_usec()
	for i in 1000:
		work.call(game)
	print("  %s x1000: %.0f ms" % [name, _ms(started)])
	game.free()


func _run() -> void:
	var isolated := OS.get_environment("XDG_DATA_HOME")
	if OS.get_environment("MINING_QA_ISOLATED") != "1" or isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		printerr("Requires a dedicated XDG_DATA_HOME and MINING_QA_ISOLATED=1; no files touched")
		quit(1)
		return
	for run in 2:
		print("run %d%s" % [run + 1, " (cold process)" if run == 0 else " (warm)"])
		var game := _game()
		var started := Time.get_ticks_usec()
		game._ensure_village()
		var layout := _ms(started)
		started = Time.get_ticks_usec()
		game._tick()
		print("  first tick: village layout %.0f ms, rest of the tick %.0f ms" % [layout, _ms(started)])
		started = Time.get_ticks_usec()
		for i in 1000:
			game._tick()
		print("  1000 ticks: %.0f ms" % _ms(started))
		game.free()
	_part("village check (_ensure_village)", func(g: Node) -> void: g._ensure_village())
	_part("technology record (_record_tech, every 10th tick in play)", func(g: Node) -> void: g._record_tech())
	_part("mining rates (auto_rate per resource)", func(g: Node) -> void:
		for row: Dictionary in g.data.resources:
			g.auto_rate(str(row.key)))
	_part("recipe cards (_at_craft_target per recipe)", func(g: Node) -> void:
		for row: Dictionary in g.data.recipes:
			g._at_craft_target(str(row.key)))
	_part("huts (_tick_huts)", func(g: Node) -> void: g._tick_huts())
	_part("trade and orders (Delivery.tick)", func(g: Node) -> void: Delivery.tick(g.data, g.state, g.TICK, g._multiplier()))
	print("TICK COLD PROFILE DONE")
	quit(0)

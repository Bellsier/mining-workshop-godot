extends SceneTree
## ASTRA RESTORE FLOW (review run; needs a window, writes no save): at 960x540 and 568x320, walks to the appraiser
## and the museum with the arrow keys and restores each with E, step by step, as a player would. The one thing
## not played is earning the cost: each step's gold and products are put in the stock first.
##   godot --path . --rendering-driver opengl3 --script res://tools/astra_restore_flow.gd -- --slice=1 --astra=1 --out=<folder>
## Point APPDATA at a temporary folder. Prints "ASTRA RESTORE FLOW PASS (n checks)" or the failures.

const Village := preload("res://scripts/workshop_village.gd")
var _out := ""
var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
		printerr("ASTRA RESTORE FLOW FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: Key, hold := 0) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)
		await _frames(hold if down else 3)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_out.path_join("%s-%dx%d.png" % [name, root.size.x, root.size.y]))


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	var game: Node = root.get_node("Game")
	if _out.is_empty() or not preload("res://scripts/lab/gfx_lab.gd").astra() or game.workshop.persistence_enabled:
		printerr("ASTRA RESTORE FLOW needs --slice=1 --astra=1 and --out")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	for size: Vector2i in [Vector2i(960, 540), Vector2i(568, 320)]:
		root.size = size
		game.go(game.SURFACE, "Start")
		await _frames(150)
		var map: Node = current_scene.get_node("World")
		var eco: Node = game.workshop
		eco.state.village.stage = {}
		map.objects._refresh()
		var sites: Dictionary = eco.state.village.sites
		for key: String in ["appraiser", "museum"]:
			var box: Dictionary = eco.data.village.FACILITIES[key].box
			# stand a little south-west of the door, then walk to it with the keys
			map.player.position = Vector2(sites[key].x - 0.6, sites[key].y + float(box.maxY) + 0.9) * 64.0
			await _frames(20)
			await _key(KEY_RIGHT, 14)
			await _key(KEY_UP, 6)
			await _frames(10)
			for step in 2:
				var target: Dictionary = eco.village_target(key)
				var next: Dictionary = Village.next_stage(eco.data, eco.state.village, key)
				_check(target.get("action") == "restore", "%s %s: E offers a restore step (%s)" % [size, key, target])
				var cost: Dictionary = next.get("cost", {})
				eco.state.gold = float(eco.state.gold) + float(cost.get("gold", 0))
				for id: String in (cost.get("products", {}) as Dictionary):
					eco.state.inventory[id] = int(eco.state.inventory.get(id, 0)) + int(cost.products[id])
				var before := int(eco.state.village.get("stage", {}).get(key, 0))
				await _shot("%s-%d-before" % [key, step])
				await _key(KEY_E)
				await _frames(30)
				var after := int(eco.state.village.get("stage", {}).get(key, 0))
				_check(after == before + 1, "%s %s: E restores one step (%d -> %d)" % [size, key, before, after])
				await _shot("%s-%d-after" % [key, step])
	for f in _failures:
		print("  ", f)
	if _failures.is_empty():
		print("ASTRA RESTORE FLOW PASS (%d checks)" % _checks)
	quit(0 if _failures.is_empty() else 1)

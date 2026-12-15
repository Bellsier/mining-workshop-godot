extends SceneTree
## START VILLAGE SLICE: real-window pictures at 960x540 and 568x320. Needs a window and --out outside the project:
##   godot --path . --rendering-driver opengl3 --script res://tools/village_slice_capture.gd -- --slice=1 --out=<folder>
## Run with APPDATA / XDG_DATA_HOME pointed at a temporary folder; the slice never saves.

const Layout := preload("res://scripts/village_layout.gd")
var _out := ""


func _initialize() -> void:
	call_deferred("_run")


func _shot(name: String, settle := 60) -> void:
	for size: Vector2i in [Vector2i(960, 540), Vector2i(568, 320)]:
		root.size = size
		for i in settle:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_out.path_join("%s-%dx%d.png" % [name, size.x, size.y]))


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	var game: Node = root.get_node("Game")
	if _out.is_empty() or not preload("res://scripts/lab/gfx_lab.gd").slice() or game.workshop.persistence_enabled:
		printerr("VILLAGE SLICE CAPTURE needs --slice=1 and --out")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	game.go(game.SURFACE, "Start")
	for i in 150:
		await process_frame
	var map: Node = current_scene.get_node("World")
	var view: Node = map.get_node("HudLab")
	var base := Vector2(map.state.base) * 64.0
	var parts := Layout.district_parts(game.workshop.state.village.district)
	var house := Vector2(parts.house.x, parts.house.y) * 64.0
	var sprite: AnimatedSprite2D = map.player.get_node("Sprite")
	for item: Array in [["workshop-door", base + Vector2(0, 14)], ["workshop-front", base + Vector2(10, 70)], ["workshop-view", base + Vector2(-70, 30)], ["workshop-right", base + Vector2(90, 34)], ["workshop-behind", base + Vector2(20, -40)],
			["house-door", house + Vector2(0, 14)], ["house-front", house + Vector2(0, 80)], ["house-view", house + Vector2(-60, 30)], ["house-behind", house + Vector2(24, -44)],
			["plaza", Vector2(parts.plaza.x, parts.plaza.y) * 64.0 + Vector2(30, 30)]]:
		map.player.position = item[1]
		await _shot(item[0])
	map.player.position = base + Vector2(10, 70)
	view.choose("house")
	await _shot("goal-house")
	view.toggle_map()
	await _shot("map")
	view.window.close()
	for dir: String in ["left", "right", "up"]:
		map.player.set_physics_process(false)
		sprite.play("idle_" + dir)
		await _shot("idle-" + dir, 20)
	sprite.play("walk_right")
	await _shot("walk-right", 20)
	map.player.set_physics_process(true)
	for item: Array in [["iron", "mine_start_iron"], ["coal", "mine_start_coal"], ["crystal", ""]]:
		var vein: Dictionary = map.state.mine_by_id(item[1]) if not item[1].is_empty() else map.state.mines.filter(func(m: Dictionary) -> bool: return m.resource == "crystal")[0]
		map.player.position = Vector2(vein.x, vein.y + 0.8) * 64.0
		await _shot(item[0] + "-found", 30)
		game.workshop.secure_vein(str(vein.id)) if game.workshop.has_method("secure_vein") else map.interact(map.context_at(map.player.position))
		await _shot(item[0] + "-secured", 90)
	game.go("res://scenes/world/house.tscn", "Start")
	for i in 120:
		await process_frame
	await _shot("inside-house")
	print("VILLAGE SLICE CAPTURE DONE")
	quit(0)

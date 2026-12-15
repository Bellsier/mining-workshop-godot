extends SceneTree
## HUD LAB: real-window pictures of the trial HUD. Needs a window and --out outside the project:
##   godot --path . --rendering-driver opengl3 --script res://tools/hud_compass_capture.gd -- --hud-lab --out=<folder> [--world=1024]
## Run with APPDATA / XDG_DATA_HOME pointed at a temporary folder; the trial never saves.

const Lab := preload("res://scripts/lab/hud_lab.gd")
const Goals := preload("res://scripts/lab/hud_goals.gd")
var _out := ""


func _initialize() -> void:
	call_deferred("_run")


func _shot(name: String) -> void:
	for size: Vector2i in [Vector2i(960, 540), Vector2i(568, 320)]:
		root.size = size
		for i in 40:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_out.path_join("%s-%dx%d.png" % [name, size.x, size.y]))


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	var game: Node = root.get_node("Game")
	if _out.is_empty() or not Lab.active() or game.workshop.persistence_enabled:
		printerr("HUD COMPASS CAPTURE needs --hud-lab and --out")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	change_scene_to_file(game.SURFACE)
	for i in 120:
		await process_frame
	var map: Node = current_scene.get_node("World")
	var view: Node = map.get_node("HudLab")
	var large := Goals.is_large(map.state)
	var tag := "1024" if large else "small"
	map.player.position = Vector2(2.0, 0.6) * 64.0
	await _shot(tag + "-north-only")
	view.choose("zone:frost" if large else "mine:mine_start_coal")
	await _shot(tag + "-goal")
	view.toggle_map()
	await _shot(tag + "-map")
	if large:
		view.window._switch_view()
		await _shot(tag + "-map-whole")
	view.window.close()
	game._hud.open_inventory()
	await _shot(tag + "-bag")
	game._hud.close_workshop()
	print("HUD COMPASS CAPTURE DONE")
	quit(0)

extends SceneTree
## GRAPHICS LAB, environment hand-off round 2: real-window captures, play checks and numbers
## (docs/art/gfx-lab.md). Needs a window:
##   godot --path . --rendering-driver opengl3 --script res://tools/gfx_env_capture.gd -- --gfx-lab --gfx=B \
##     --zoom=72 --size=72 --out=<folder outside the repo> [--quick] [--art=r1|off]
## Run with APPDATA / XDG_DATA_HOME pointed at a temporary folder; the lab never saves.
## Scenes (player placed, camera settled): the workshop front, the west approach, the iron vein, the east edge
## forest, the forest past the tunnel, behind the workshop (it is drawn over the player), under a canopy; in
## 960x540 and 568x320. Then the options: base=large, yard=square, char=player, size 96, linear, light off.
## Play checks on the real map: walking (speed, the lab walls), the workshop's E target at the door, the iron and
## coal veins' targets from their fronts, decoration never in the obstacle list. One second without vsync per shot
## (FPS, frame times, memory). Writes env-metrics-<art>.json next to the PNGs. --quick: 960x540 only, no timing.

const Lab := preload("res://scripts/lab/gfx_lab.gd")
const SIZES := [Vector2i(960, 540), Vector2i(568, 320)]

var _metrics := {}
var _quick := false
var _out := ""
var _tag := ""


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg == "--quick":
			_quick = true
	if _out.is_empty() or ProjectSettings.globalize_path("res://").begins_with(_out) or not Lab.active():
		printerr("GFX ENV CAPTURE needs --gfx-lab and --out outside the project")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	var game: Node = root.get_node("Game")
	var eco: Node = game.workshop
	if eco.persistence_enabled:
		printerr("GFX ENV CAPTURE: persistence must be off in the lab")
		quit(1)
		return
	_tag = str(Lab._options.get("art", "on"))
	eco._restore({"world": Lab.lab_world()})
	change_scene_to_file(game.SURFACE)
	await _frames(10)
	var map: Node = current_scene.get_node("World")
	var base := Vector2(map.state.base)
	var ground: Node = current_scene.get_node_or_null("LabGround")
	_metrics["ground"] = ground.summary() if ground != null else {}
	_metrics["manifest"] = Lab.ArtManifest.summary()
	var sizes: Array = [Vector2i(960, 540)] if _quick else SIZES
	var iron := _mine(map, "mine_start_iron")
	var coal := _mine(map, "mine_start_coal")
	await _scene("workshop", base + Vector2(0.0, 0.55), sizes)
	await _scene("approach", base + Vector2(-2.2, 0.5), sizes)
	await _scene("iron", iron + Vector2(-0.45, 0.25), sizes)
	await _scene("east-edge", Vector2(8.6, 1.5), sizes)
	await _scene("forest", Vector2(-8.3, 1.2), sizes)
	await _scene("behind-workshop", base + Vector2(0.1, -0.47), [Vector2i(960, 540)])
	await _scene("under-canopy", Vector2(9.6, -2.0), [Vector2i(960, 540)])
	# Options, one at a time, back to the defaults after each.
	Lab.base_mode = "large"
	Lab.apply_base(map)
	await _scene("workshop-large", base + Vector2(0.0, 0.55), sizes)
	await _scene("behind-workshop-large", base + Vector2(0.1, -0.47), [Vector2i(960, 540)])
	Lab.base_mode = "slot"
	Lab.apply_base(map)
	Lab.yard_mode = "square"
	Lab.rebuild_art(map)
	await _scene("workshop-square-yard", base + Vector2(0.0, 0.55), [Vector2i(960, 540)])
	Lab.yard_mode = "round"
	Lab.rebuild_art(map)
	Lab.char_mode = "player"
	Lab.dress_player(map.player)
	await _scene("workshop-protagonist", base + Vector2(0.0, 0.55), sizes)
	Lab.char_mode = "artisan"
	Lab.dress_player(map.player)
	var size := Lab.size_px
	# The designer's 96-px figure at camera x1.5 (size 64), then size 96 (144 px on screen).
	for big in [64, 96]:
		Lab.size_px = big
		Lab.apply_size(map.player)
		await _scene("workshop-size%d" % big, base + Vector2(0.0, 0.55), [Vector2i(960, 540)])
		await _scene("behind-workshop-size%d" % big, base + Vector2(0.1, -0.47), [Vector2i(960, 540)])
	Lab.size_px = size
	Lab.apply_size(map.player)
	Lab.filter = "linear"
	Lab.apply_filter(root)
	await _scene("workshop-linear", base + Vector2(0.0, 0.55), [Vector2i(960, 540)])
	Lab.filter = "nearest"
	Lab.apply_filter(root)
	Lab.light = false
	map.get_node("LabPanel")._apply_light()
	await _scene("workshop-lightoff", base + Vector2(0.0, 0.55), [Vector2i(960, 540)])
	Lab.light = true
	map.get_node("LabPanel")._apply_light()
	_metrics["play"] = await _play(map, base, iron, coal)
	_metrics["saves_written"] = FileAccess.file_exists("user://workshop_save.json")
	var file := FileAccess.open(_out.path_join("env-metrics-%s.json" % _tag), FileAccess.WRITE)
	file.store_string(JSON.stringify(_metrics, "  "))
	file.close()
	print("GFX ENV CAPTURE DONE %s %s" % [_tag, _out])
	quit(0)


func _mine(map: Node, id: String) -> Vector2:
	for m: Dictionary in map.state.mines:
		if str(m.id) == id:
			return Vector2(float(m.x), float(m.y))
	return Vector2.ZERO


func _place(at: Vector2) -> void:
	var map: Node = current_scene.get_node("World")
	map.player.position = map.to_px(at)
	var cam := map.player.get_node_or_null("Camera2D") as Camera2D
	if cam != null:
		cam.reset_smoothing()


func _scene(name: String, at: Vector2, sizes: Array) -> void:
	var map: Node = current_scene.get_node("World")
	_place(at)
	await _frames(12)
	for size: Vector2i in sizes:
		root.size = size
		DisplayServer.window_set_size(size)
		await _frames(8)
		var image := root.get_texture().get_image()
		image.save_png(_out.path_join("%s-%s-%dx%d.png" % [name, _tag, size.x, size.y]))
		var metrics: Dictionary = {} if _quick else await _measure()
		metrics["report"] = Lab.report(map)
		_metrics["%s-%dx%d" % [name, size.x, size.y]] = metrics
	root.size = Vector2i(960, 540)
	DisplayServer.window_set_size(Vector2i(960, 540))


## Walks and uses, on the real map: E targets at the workshop door and in front of the veins, the player's
## speed, decoration never in the obstacle bodies, the lab walls.
func _play(map: Node, base: Vector2, iron: Vector2, coal: Vector2) -> Dictionary:
	var out := {}
	var player: Node2D = map.player
	_place(base + Vector2(0.0, 0.45))
	await _frames(6)
	out["door_target"] = str(map.find_target(map.to_units(player.position), "up").get("id", ""))
	_place(iron + Vector2(-0.35, 0.0))
	await _frames(6)
	out["iron_target"] = str(map.find_target(map.to_units(player.position), "right").get("id", ""))
	_place(coal + Vector2(0.0, 0.3))
	await _frames(6)
	out["coal_target"] = str(map.find_target(map.to_units(player.position), "up").get("id", ""))
	# Walk right for 0.5 s from the west approach (through decoration and the yard): distance per second.
	_place(base + Vector2(-2.6, 0.5))
	await _frames(4)
	var start := player.position
	Input.action_press("move_right")
	var t0 := Time.get_ticks_usec()
	await _frames(30)
	var secs := (Time.get_ticks_usec() - t0) / 1000000.0
	Input.action_release("move_right")
	out["walk_px"] = snappedf(player.position.x - start.x, 0.1)
	out["walk_px_per_s"] = snappedf((player.position.x - start.x) / secs, 0.1)
	out["walk_dy"] = snappedf(player.position.y - start.y, 0.01)
	out["obstacle_bodies"] = map.get_node("Obstacles").get_child_count()
	var ground: Node = current_scene.get_node_or_null("LabGround")
	out["decor_standing"] = ground.standing.size() if ground != null else 0
	out["decor_bodies"] = 0
	for body in map.get_node("Obstacles").get_children():
		if str(body.name).contains("decor"):
			out["decor_bodies"] += 1
	return out


func _measure() -> Dictionary:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(10)
	var times: Array[float] = []
	var started := Time.get_ticks_usec()
	var last := started
	while Time.get_ticks_usec() - started < 1000000:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	var total := 0.0
	var worst := 0.0
	for t in times:
		total += t
		worst = maxf(worst, t)
	return {
		"fps": snappedf(times.size() / ((last - started) / 1000000.0), 0.1),
		"frame_ms_mean": snappedf(total / times.size(), 0.01), "frame_ms_worst": snappedf(worst, 0.01),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"static_mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"window": [root.size.x, root.size.y],
	}

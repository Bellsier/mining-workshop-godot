extends SceneTree
## LANDSCAPE LAB: real-window captures, play checks and numbers for plans A and B (docs/art/landscape-lab.md).
## Needs a window:
##   godot --path . --rendering-driver opengl3 --script res://tools/landscape_capture.gd -- --gfx-lab --gfx=B \
##     --zoom=72 --out=<folder outside the repo> [--world=1024] [--seed=<n>] [--quick]
## Run with APPDATA / XDG_DATA_HOME pointed at a temporary folder; the lab never saves.
## For A, B low, B mid and B high: the workshop front, a grove (the tree nearest the workshop), under a grove
## canopy, and the iron vein; 960x540 and 568x320; camera 72 and 96 px. Play checks on the real map for each plan:
## the E targets at the workshop door and the iron and coal veins, a walk into the nearest grove trunk (stopped in B),
## a walk along the workshop's west approach. Then the designer's workshop candidate (base=blueprint) beside the
## slot picture. One second without vsync per shot (FPS, frame times, draw calls, texture memory).
## Writes landscape-metrics-<world>-seed<n>.json next to the PNGs. --quick: 960x540, camera 72, no timing.

const Lab := preload("res://scripts/lab/gfx_lab.gd")
const Grove := preload("res://scripts/lab/lab_grove.gd")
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
		printerr("LANDSCAPE CAPTURE needs --gfx-lab and --out outside the project")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	var game: Node = root.get_node("Game")
	var eco: Node = game.workshop
	if eco.persistence_enabled:
		printerr("LANDSCAPE CAPTURE: persistence must be off in the lab")
		quit(1)
		return
	_tag = "%s-seed%d" % [Lab.lab_world_kind(), Lab.lab_seed()]
	eco._restore({"world": Lab.lab_world()})
	change_scene_to_file(game.SURFACE)
	await _frames(10)
	var map: Node = current_scene.get_node("World")
	for frame in 600:
		if map._stream_complete:
			break
		await process_frame
	var base := Vector2(map.state.base)
	var grove: Node = map.get_node("LabGrove")
	var iron := _mine(map, "mine_start_iron")
	var coal := _mine(map, "mine_start_coal")
	var sizes: Array = [Vector2i(960, 540)] if _quick else SIZES
	var zooms: Array = [72] if _quick else [72, 96]
	# The grove spot: the high plan's tree nearest the workshop (the same spot for every plan).
	var high: Array = Grove.plan(map.state, grove._village(), "high").trees
	var near := Vector2.ZERO
	var best := INF
	for t: Dictionary in high:
		var d := Vector2(t.x, t.y).distance_to(base)
		if d < best:
			best = d
			near = Vector2(t.x, t.y)
	_metrics["grove_spot"] = [near.x, near.y]
	for plan: Array in [["A", "mid"], ["B", "low"], ["B", "mid"], ["B", "high"]]:
		Lab.land_mode = plan[0]
		Lab.grove_density = plan[1]
		grove.mode = plan[0]
		grove.density = plan[1]
		_place(base + Vector2(0.0, 0.55))
		await _frames(2)
		grove.relay(true)
		Lab.rebuild_art(map)
		var name: String = "A" if plan[0] == "A" else "B-" + str(plan[1])
		_metrics[name] = {"grove": grove.summary(), "play": await _play(map, base, iron, coal, near)}
		for zoom: int in zooms:
			Lab.zoom_px = zoom
			Lab.apply_camera(map.player)
			await _scene(name, "workshop", base + Vector2(0.0, 0.55), sizes, zoom)
			await _scene(name, "grove", near + Vector2(0.0, 0.7), sizes, zoom)
			await _scene(name, "under-canopy", near + Vector2(0.05, -0.2), [Vector2i(960, 540)], zoom)
			await _scene(name, "iron", iron + Vector2(-0.45, 0.25), [Vector2i(960, 540)], zoom)
	Lab.zoom_px = 72
	Lab.apply_camera(map.player)
	# The designer's workshop candidate (plan B mid): same frame, same ground point.
	Lab.land_mode = "B"
	Lab.grove_density = "mid"
	grove.mode = "B"
	grove.density = "mid"
	grove.relay(true)
	Lab.rebuild_art(map)
	for b: String in ["slot", "blueprint"]:
		Lab.base_mode = b
		Lab.apply_base(map)
		_metrics["base-" + b] = {"rect": Lab._base_rect(map), "door_target": await _door(map, base)}
		await _scene("B-mid", "workshop-base-" + b, base + Vector2(0.0, 0.55), sizes, 72)
	Lab.base_mode = "slot"
	Lab.apply_base(map)
	_metrics["saves_written"] = FileAccess.file_exists("user://workshop_save.json")
	var file := FileAccess.open(_out.path_join("landscape-metrics-%s.json" % _tag), FileAccess.WRITE)
	file.store_string(JSON.stringify(_metrics, "  "))
	file.close()
	print("LANDSCAPE CAPTURE DONE %s %s" % [_tag, _out])
	quit(0)


func _mine(map: Node, id: String) -> Vector2:
	for m: Dictionary in map.state.mines:
		if str(m.id) == id:
			return Vector2(float(m.x), float(m.y))
	return Vector2.ZERO


func _place(at: Vector2) -> void:
	var map: Node = current_scene.get_node("World")
	map.player.position = map.to_px(at)
	map.player.velocity = Vector2.ZERO
	var cam := map.player.get_node_or_null("Camera2D") as Camera2D
	if cam != null:
		cam.reset_smoothing()


func _scene(plan: String, name: String, at: Vector2, sizes: Array, zoom: int) -> void:
	var map: Node = current_scene.get_node("World")
	_place(at)
	await _frames(12)
	for size: Vector2i in sizes:
		root.size = size
		DisplayServer.window_set_size(size)
		await _frames(8)
		var image := root.get_texture().get_image()
		image.save_png(_out.path_join("%s-%s-%s-z%d-%dx%d.png" % [_tag, plan, name, zoom, size.x, size.y]))
		var metrics: Dictionary = {} if _quick else await _measure()
		var r: Dictionary = Lab.report(map)
		metrics["canopies"] = r.canopies
		metrics["person_screen_px"] = r.person_screen_px
		_metrics[plan]["%s-z%d-%dx%d" % [name, zoom, size.x, size.y]] = metrics
	root.size = Vector2i(960, 540)
	DisplayServer.window_set_size(Vector2i(960, 540))


func _door(map: Node, base: Vector2) -> String:
	_place(base + Vector2(0.0, 0.45))
	await _frames(6)
	return str(map.find_target(map.to_units(map.player.position), "up").get("id", ""))


## E targets, a walk into the grove trunk nearest the workshop, and a walk along the west approach.
func _play(map: Node, base: Vector2, iron: Vector2, coal: Vector2, near: Vector2) -> Dictionary:
	var out := {}
	var player: CharacterBody2D = map.player
	out["door_target"] = await _door(map, base)
	_place(iron + Vector2(-0.35, 0.0))
	await _frames(6)
	out["iron_target"] = str(map.find_target(map.to_units(player.position), "right").get("id", ""))
	_place(coal + Vector2(0.0, 0.3))
	await _frames(6)
	out["coal_target"] = str(map.find_target(map.to_units(player.position), "up").get("id", ""))
	# Into the trunk: from 0.4 units left of it, at its base line, walking right for 0.5 s.
	_place(near + Vector2(-0.4, -0.03))
	await _frames(4)
	var start := player.position
	Input.action_press("move_right")
	await _frames(30)
	Input.action_release("move_right")
	await _frames(2)
	out["trunk_walk_px"] = snappedf(player.position.x - start.x, 0.1)
	out["trunk_passed"] = map.to_units(player.position).x > near.x + 0.1
	_place(base + Vector2(-2.6, 0.5))
	await _frames(4)
	start = player.position
	Input.action_press("move_right")
	var t0 := Time.get_ticks_usec()
	await _frames(30)
	var secs := (Time.get_ticks_usec() - t0) / 1000000.0
	Input.action_release("move_right")
	out["approach_px_per_s"] = snappedf((player.position.x - start.x) / secs, 0.1)
	out["obstacle_bodies"] = map.get_node("Obstacles").get_child_count()
	out["grove_bodies"] = map.get_node("LabGrove/GroveBodies").get_child_count()
	return out


func _measure() -> Dictionary:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(10)
	var times: Array[float] = []
	var draws: Array[float] = []
	var started := Time.get_ticks_usec()
	var last := started
	while Time.get_ticks_usec() - started < 1000000:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		last = now
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	var total := 0.0
	var worst := 0.0
	for t in times:
		total += t
		worst = maxf(worst, t)
	times.sort()
	draws.sort()
	return {
		"fps": snappedf(times.size() / ((last - started) / 1000000.0), 0.1),
		"frame_ms_mean": snappedf(total / times.size(), 0.01), "frame_ms_p95": snappedf(times[int(times.size() * 0.95)], 0.01),
		"frame_ms_worst": snappedf(worst, 0.01),
		"draw_calls_median": draws[draws.size() / 2],
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"window": [root.size.x, root.size.y],
	}

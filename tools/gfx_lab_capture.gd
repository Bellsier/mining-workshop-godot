extends SceneTree
## GRAPHICS LAB captures and numbers (docs/art/gfx-lab.md). Needs a window:
##   godot --path . --rendering-driver opengl3 --script res://tools/gfx_lab_capture.gd -- --gfx-lab --gfx=B --out=<folder outside the repo>
## Run with APPDATA/XDG_DATA_HOME pointed at a temporary folder; the lab never saves. For the workshop and the
## nearest tree group inside the lab area, at zoom 48 / 72 / 96, in 960x540 and 568x320, it saves a PNG and
## measures one second without vsync (FPS, frame times, texture/video/static memory). Also: the workshop with the
## light off and with the linear filter at zoom 72. Writes lab-metrics-<gfx>.json next to the PNGs.
## Temporary art only (the current pictures and painted sprites); no final visual judgement from these.

const World := preload("res://scripts/world/world_state.gd")
const Lab := preload("res://scripts/lab/gfx_lab.gd")
const SIZES := [Vector2i(960, 540), Vector2i(568, 320)]

var _metrics := {}


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	if out.is_empty() or ProjectSettings.globalize_path("res://").begins_with(out) or not Lab.active():
		printerr("GFX LAB CAPTURE needs --gfx-lab and --out outside the project")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out)
	var game: Node = root.get_node("Game")
	var eco: Node = game.workshop
	if eco.persistence_enabled:
		printerr("GFX LAB CAPTURE: persistence must be off in the lab")
		quit(1)
		return
	var gfx := Lab.gfx()
	eco._restore({"world": Lab.lab_world()})
	change_scene_to_file(game.SURFACE)
	await _frames(10)
	var map: Node = current_scene.get_node("World")
	var base := Vector2(map.state.base)
	var area := Lab.area_px(base, map.UNIT)
	var trees := Vector2.ZERO
	var best := INF
	for p: Dictionary in map._scenery():
		if str(p.get("kind", "")) in ["bigTree", "sparseTree"]:
			var at := Vector2(float(p.x), float(p.y))
			if area.has_point(at * map.UNIT) and at.distance_to(base) > 2.0 and at.distance_to(base) < best:
				best = at.distance_to(base)
				trees = at
	_metrics["area_units"] = [area.position.x / map.UNIT, area.position.y / map.UNIT, area.size.x / map.UNIT, area.size.y / map.UNIT]
	_metrics["nearest_tree_units"] = [trees.x, trees.y, snappedf(best, 0.01)]
	_metrics["scenery_count"] = map._scenery().size()
	_metrics["tunnel_unlocked"] = map.state.tunnel_unlocked
	for zoom in Lab.ZOOMS:
		Lab.zoom_px = zoom
		Lab.apply_camera(map.player)
		await _scene(out, gfx, "workshop-z%d" % zoom, base + Vector2(0.9, 0.45))
		if best < INF:
			await _scene(out, gfx, "forest-z%d" % zoom, trees + Vector2(0.0, 0.9))
	# Picture size instead of camera zoom: same view of the world, only the artisan drawn taller.
	Lab.zoom_px = 48
	Lab.apply_camera(map.player)
	for size in [72, 96]:
		Lab.size_px = size
		Lab.apply_size(map.player)
		await _scene(out, gfx, "workshop-size%d" % size, base + Vector2(0.9, 0.45))
		if best < INF:
			await _scene(out, gfx, "forest-size%d" % size, trees + Vector2(0.0, 0.9), [Vector2i(960, 540)])
	Lab.size_px = 48
	Lab.apply_size(map.player)
	Lab.zoom_px = 72
	Lab.apply_camera(map.player)
	if best < INF:
		# Feet just above the tree's foot: the tree is drawn over the player (layering by feet).
		await _scene(out, gfx, "forest-behind-z72", trees + Vector2(0.0, -0.15), [Vector2i(960, 540)])
	Lab.light = false
	current_scene.get_node("World").get_node("LabPanel")._apply_light()
	await _scene(out, gfx, "workshop-z72-lightoff", base + Vector2(0.9, 0.45), [Vector2i(960, 540)])
	Lab.light = true
	current_scene.get_node("World").get_node("LabPanel")._apply_light()
	Lab.filter = "linear"
	Lab.apply_filter(root)
	await _scene(out, gfx, "workshop-z72-linear", base + Vector2(0.9, 0.45), [Vector2i(960, 540)])
	Lab.filter = "nearest"
	Lab.apply_filter(root)
	_metrics["saves_written"] = FileAccess.file_exists("user://workshop_save.json")
	var file := FileAccess.open(out.path_join("lab-metrics-%s.json" % gfx), FileAccess.WRITE)
	file.store_string(JSON.stringify(_metrics, "  "))
	file.close()
	print("GFX LAB CAPTURE DONE %s %s" % [gfx, out])
	quit(0)


func _scene(out: String, gfx: String, name: String, at: Vector2, sizes: Array = SIZES) -> void:
	var map: Node = current_scene.get_node("World")
	map.player.position = map.to_px(at)
	var cam := map.player.get_node_or_null("Camera2D") as Camera2D
	if cam != null:
		cam.reset_smoothing()
	await _frames(20)
	for size: Vector2i in sizes:
		root.size = size
		DisplayServer.window_set_size(size)
		await _frames(8)
		var image := root.get_texture().get_image()
		image.save_png(out.path_join("%s-%s-%dx%d.png" % [name, gfx, size.x, size.y]))
		var metrics: Dictionary = await _measure()
		metrics["rendered"] = [image.get_width(), image.get_height()]
		metrics["report"] = Lab.report(map)
		_metrics["%s-%dx%d" % [name, size.x, size.y]] = metrics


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
		"logical": [root.get_visible_rect().size.x, root.get_visible_rect().size.y],
		"window": [root.size.x, root.size.y],
	}

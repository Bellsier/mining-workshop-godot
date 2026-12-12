extends SceneTree
## GRAPHICS SCALE SPIKE: same scenes at one internal resolution (docs/art/graphics-scale-spike.md). Needs a window:
##   godot --path . --rendering-driver opengl3 --script res://tools/gfx_scale_capture.gd -- --gfx=B --out=<folder outside the repo>
## Run with APPDATA/XDG_DATA_HOME pointed at a temporary folder; saves are off. For each scene (village plaza,
## workshop base, frost lodge, Ui at the water rest) and each window size (568x320 phone, 960x540, 1440x810, 1920x1080)
## it saves a PNG, then measures one second without vsync and writes metrics-<gfx>.json next to the PNGs:
## frames per second, mean/worst frame time, texture and video memory, and the logical view size (must stay
## 480-ish x 270 so the camera sees the same area in A, B and C).

const World := preload("res://scripts/world/world_state.gd")
const Layout := preload("res://scripts/village_layout.gd")
const GfxScale := preload("res://scripts/gfx_scale.gd")
const SIZES := [Vector2i(568, 320), Vector2i(960, 540), Vector2i(1440, 810), Vector2i(1920, 1080)]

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
	if out.is_empty() or ProjectSettings.globalize_path("res://").begins_with(out) or not GfxScale.active():
		printerr("GFX CAPTURE needs --gfx=A|B|C and --out outside the project")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out)
	var game: Node = root.get_node("Game")
	var eco: Node = game.workshop
	eco.persistence_enabled = false
	var gfx := GfxScale.mode()

	var village := World.new_game(42)
	eco._restore({"world": village.to_dict()})
	eco._ensure_village()
	change_scene_to_file(game.SURFACE)
	await _frames(8)
	var plaza: Dictionary = Layout.district_parts(eco.state.village.district).plaza
	await _scene(out, gfx, "village", Vector2(plaza.x, plaza.y) + Vector2(0.4, 1.2))
	await _scene(out, gfx, "workshop", Vector2(current_scene.get_node("World").state.base) + Vector2(0.2, 1.4))

	var large := World.new_game(42, true, 12345)
	large.seeded["size"] = World.LARGE_SEEDED_SIZE
	eco._restore({"world": large.to_dict()})
	change_scene_to_file(game.SURFACE)
	await _frames(8)
	await _scene(out, gfx, "frost", World.frontier_stop("frost") + Vector2(0.3, 1.3))
	var map: Node = current_scene.get_node("World")
	await _scene(out, gfx, "ui", map._resident_position(eco, "ui") + Vector2(0.9, 0.3))

	var file := FileAccess.open(out.path_join("metrics-%s.json" % gfx), FileAccess.WRITE)
	file.store_string(JSON.stringify(_metrics, "  "))
	file.close()
	print("GFX CAPTURE DONE %s %s" % [gfx, out])
	quit(0)


func _scene(out: String, gfx: String, name: String, at: Vector2) -> void:
	var map: Node = current_scene.get_node("World")
	map.player.position = map.to_px(at)
	var cam := map.player.get_node_or_null("Camera2D") as Camera2D
	if cam != null:
		cam.reset_smoothing()
	await _frames(20)
	for size: Vector2i in SIZES:
		root.size = size
		DisplayServer.window_set_size(size)
		await _frames(8)
		var image := root.get_texture().get_image()
		image.save_png(out.path_join("%s-%s-%dx%d.png" % [name, gfx, size.x, size.y]))
		var metrics: Dictionary = await _measure()
		metrics["rendered"] = [image.get_width(), image.get_height()]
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

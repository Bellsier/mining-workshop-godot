extends SceneTree
## ASTRA REVIEW (review capture; needs a window, writes no save): real-window pictures of the Astra slots at 960x540 and 568x320.
##   godot --path . --rendering-driver opengl3 --script res://tools/astra_review_capture.gd -- --slice=1 --astra=1 --light_test=day --out=<folder>
##   add --world=1024 for the frontier stops (they only exist in the 1024 world). Point APPDATA at a temp folder.

const Layout := preload("res://scripts/village_layout.gd")
const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const WorldState := preload("res://scripts/world/world_state.gd")
var _out := ""


func _initialize() -> void:
	call_deferred("_run")


func _shot(name: String, settle := 45) -> void:
	for size: Vector2i in [Vector2i(960, 540), Vector2i(568, 320)]:
		root.size = size
		for i in settle:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_out.path_join("%s-%dx%d.png" % [name, size.x, size.y]))


func _redraw(map: Node) -> void:
	for n: Node in map.find_children("*", "CanvasItem", true, false):
		(n as CanvasItem).queue_redraw()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	var game: Node = root.get_node("Game")
	if _out.is_empty() or not preload("res://scripts/lab/gfx_lab.gd").astra() or game.workshop.persistence_enabled:
		printerr("ASTRA REVIEW CAPTURE needs --slice=1 --astra=1 and --out")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	game.go(game.SURFACE, "Start")
	for i in 150:
		await process_frame
	var map: Node = current_scene.get_node("World")
	if preload("res://scripts/lab/gfx_lab.gd").lab_world_kind() == "1024":
		for zone: String in WorldState.FRONTIER_STOPS:
			if zone == "meadow":
				continue
			map.player.position = map.to_px(WorldState.frontier_stop(zone) + Vector2(0, 1.0))
			await _shot("stop-" + zone, 40)
		print("ASTRA REVIEW CAPTURE DONE")
		quit(0)
		return
	var village: Dictionary = game.workshop.state.village
	var parts := Layout.district_parts(village.district)
	var base := Vector2(map.state.base) * 64.0
	print("ASTRA REVIEW kept=", ArtManifest.astra_kept(), " summary=", ArtManifest.summary())
	map.player.position = base + Vector2(10, 70)
	await _shot("workshop")
	map.player.position = Vector2(parts.plaza.x, parts.plaza.y) * 64.0 + Vector2(30, 40)
	await _shot("plaza-residents-board")
	map.player.position = Vector2(parts.garden.x, parts.garden.y) * 64.0 + Vector2(0, 90)
	await _shot("garden")
	map.player.position = Vector2(parts.house.x, parts.house.y) * 64.0 + Vector2(0, 80)
	await _shot("house-front")
	var sites: Dictionary = village.get("sites", {})
	if not village.has("stage"):
		village["stage"] = {}
	for key: String in ["appraiser", "museum"]:
		if not sites.get(key) is Dictionary:
			print("ASTRA REVIEW no site for ", key)
			continue
		for stage in 3:
			village.stage[key] = stage
			var box: Dictionary = Layout.V().FACILITIES[key].box
			map.player.position = Vector2(sites[key].x, sites[key].y + float(box.maxY) + 0.9) * 64.0
			map.objects._refresh()
			_redraw(map)
			for i in 30:
				await process_frame
			print("ASTRA REVIEW ", key, stage, " site=", sites[key], " player=", map.player.position)
			await _shot("%s-%d" % [key, stage])
	for res: String in ["mana", "rareMetal"]:
		var veins: Array = map.state.mines.filter(func(m: Dictionary) -> bool: return m.resource == res)
		if veins.is_empty():
			print("ASTRA REVIEW no vein ", res)
			continue
		map.player.position = Vector2(veins[0].x, veins[0].y + 0.8) * 64.0
		await _shot(res + "-vein", 30)
	game.go("res://scenes/world/house.tscn", "Start")
	for i in 120:
		await process_frame
	await _shot("inside-house")
	print("ASTRA REVIEW CAPTURE DONE")
	quit(0)

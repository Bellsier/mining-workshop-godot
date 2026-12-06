extends SceneTree
const World = preload("res://scripts/world/world_state.gd")
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var game = root.get_node("Game")
	game.workshop._restore({"world": World.new_game(42, true, 12345).to_dict()})
	change_scene_to_file("res://scenes/world/world_map.tscn")
	await process_frame
	await process_frame
	var map = current_scene.get_node("World")
	map._fill_seeded_near(Vector2(16,0))
	var readable: bool = map.get_node("WorldUI/Region").get_theme_font("font").resource_path == "res://fonts/Galmuri9.ttf" and map.get_node("WorldUI/Toast").get_theme_font("font").resource_path == "res://fonts/Galmuri9.ttf"
	var before: int = map.ground.get_cell_source_id(Vector2i(64,0))
	map._fill_seeded_near(Vector2(-20, -20))
	if map.ground.get_cell_source_id(Vector2i(64, 0)) != -1 or map.ground.get_cell_source_id(Vector2i.ZERO) == -1:
		printerr("WORLD SCENE FAIL evicted terrain or legacy center")
		quit(1)
		return
	map._fill_seeded_near(Vector2(16, 0))
	if map.ground.get_cell_source_id(Vector2i(64, 0)) != before:
		printerr("WORLD SCENE FAIL re-entry lost terrain")
		quit(1)
		return
	map._refresh_terrain()
	map._fill_seeded_near(Vector2(16,0))
	var after: int = map.ground.get_cell_source_id(Vector2i(64,0))
	if not readable:
		printerr("WORLD SCENE FAIL Korean region and discovery labels lack the bundled font")
		quit(1)
	elif before == -1 or after != before:
		printerr("WORLD SCENE FAIL visited chunk lost after terrain refresh: ", before, " -> ", after)
		quit(1)
	else:
		# Exercise the larger extent in the actual scene without writing a new save format.
		map.state.seeded["size"] = 1024
		map._fill_seeded_near(Vector2(119, 119), 0)
		if map.state.map_rect() != Rect2(-128, -128, 256, 256) or map.ground.get_cell_source_id(Vector2i(476, 476)) == -1:
			printerr("WORLD SCENE FAIL outer 1024 terrain")
			quit(1)
			return
		var partial: int = map._filled_chunks.size()
		var active: Rect2i = map._stream_window.intersection(map.state.chunk_bounds())
		if partial >= active.get_area():
			printerr("WORLD SCENE FAIL distant terrain was not deferred")
			quit(1)
			return
		for expected in range(partial + 1, active.get_area() + 1):
			map._fill_seeded_near(Vector2(119, 119), 1)
			if map._filled_chunks.size() != expected:
				printerr("WORLD SCENE FAIL expected one background chunk per step")
				quit(1)
				return
		if not map._stream_complete:
			printerr("WORLD SCENE FAIL deferred terrain did not load on the same window")
			quit(1)
			return
		if not map.state.chunk_at(16, 16).is_empty():
			printerr("WORLD SCENE FAIL exclusive 1024 boundary")
			quit(1)
			return
		map._fill_seeded_near(Vector2.ZERO)
		for key: Vector2i in map.state._chunks:
			if not map._stream_window.grow(1).has_point(key):
				printerr("WORLD SCENE FAIL distant generated chunk retained")
				quit(1)
				return
		if map.ground.get_cell_source_id(Vector2i(476, 476)) != -1:
			printerr("WORLD SCENE FAIL distant 1024 cell retained")
			quit(1)
			return
		# A grid path well outside the legacy 256 extent must be traversable.
		if map.state.tile_type(464, 476) != 0 or map.state.tile_type(511, 476) != 4:
			printerr("WORLD SCENE FAIL outer path or perimeter collision")
			quit(1)
			return
		var serialized: Dictionary = map.state.to_dict()
		serialized["workshops"] = [{"id": "outer", "x": -127, "y": 119, "level": 1}]
		serialized["torches"] = [{"x": 126.5, "y": -126.75}, {"x": 128, "y": 0}]
		var restored = World.from_dict(JSON.parse_string(JSON.stringify(serialized)))
		if restored.seeded["size"] != 1024 or restored.workshops[0].x != -127 or restored.workshops[0].y != 119 or restored.torches != [{"x": 126.5, "y": -126.75}]:
			printerr("WORLD SCENE FAIL outer objects changed on reload")
			quit(1)
			return
		map.state.seeded["size"] = 256
		print("WORLD SCENE PASS")
		quit(0)

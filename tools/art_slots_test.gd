extends SceneTree
## Art replacement slots (docs/art/art-slots.md), with pictures written to a scratch folder of its own under
## user:// (a new name each run, removed at the end; run it with a throwaway APPDATA as CI and tools/ do).
##   godot --headless --path . --script res://tools/art_slots_test.gd
## 1. No picture: every sprite and the ground are painted exactly as before.
## 2. A picture for a sprite key is drawn instead, standing on the same ground point (ANCHOR); other keys stay
##    painted. NPC and stop slots return the picture only when one exists.
## 3. Ground pictures replace the base looks or one region's looks; a wrong-sized picture is ignored; the
##    collision columns are the same with or without pictures.
## 3b. A stop's name moves above a taller replacement picture and stays where it was without one.
## 4. The 1024 map with pictures in every new slot draws without errors and has the same obstacles and the
##    same action next to Ui as without them.
## Prints "ART SLOTS PASS" and exits 0, or lists the failures and exits 1.

const Sprites := preload("res://scripts/world/world_sprites.gd")
const Tiles := preload("res://scripts/world/world_tiles.gd")
const World := preload("res://scripts/world/world_state.gd")
const MapScript := preload("res://scripts/world/world_map.gd")

var SCRATCH := "user://art_slots_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var sprite_dir: String = Sprites.art_dir
	var tile_dir: String = Tiles.art_dir
	DirAccess.make_dir_recursive_absolute(SCRATCH + "/sprites")
	DirAccess.make_dir_recursive_absolute(SCRATCH + "/tiles")

	# 1. Nothing to replace.
	Sprites.art_dir = SCRATCH + "/sprites"
	Tiles.art_dir = SCRATCH + "/tiles"
	Sprites.clear_cache()
	_check(_same(Sprites.prop("bigTree"), Sprites._paint_prop("bigTree")) and _same(Sprites.ore("iron", "discovered"),
		Sprites._paint_ore("iron", "discovered")) and _same(Sprites.base(), Sprites._paint_base()),
		"no pictures: sprites are painted as before")
	_check(Sprites.art("npc:ui") == null and Sprites.art("stop:frost") == null, "no pictures: no NPC or stop art")
	var plain := _atlas(Tiles.make_tileset([Color.RED, Color.BLUE], ["canyon", "frost"]))

	# 2. Sprite pictures.
	_png(SCRATCH + "/sprites/prop__bigTree.png", Vector2i(20, 30), Color("#d04040"))
	_png(SCRATCH + "/sprites/npc__ui.png", Vector2i(12, 20), Color("#4040d0"))
	_png(SCRATCH + "/sprites/stop__frost.png", Vector2i(40, 32), Color("#e0f0ff"))
	Sprites.clear_cache()
	var tree := Sprites.prop("bigTree")
	_check(tree.get_size() == Vector2(20, 30) and tree.get_image().get_pixel(5, 5).is_equal_approx(Color("#d04040")),
		"prop:bigTree uses its picture (%s)" % tree.get_size())
	var at := Vector2(100, 200)
	var origin := Sprites.origin(tree, at, Sprites.ANCHOR.prop)
	_check(origin.y + tree.get_height() - Sprites.ANCHOR.prop == at.y and origin.x + tree.get_width() / 2.0 == at.x,
		"the picture stands on the same ground point (%s)" % origin)
	_check(_same(Sprites.prop("rock"), Sprites._paint_prop("rock")) and _same(Sprites.base(), Sprites._paint_base()),
		"other sprites stay painted")
	_check(Sprites.art("npc:ui") != null and Sprites.art("npc:guide") == null and Sprites.art("stop:frost") != null,
		"NPC and stop slots find only the pictures that exist")

	# 3. Ground pictures.
	_png(SCRATCH + "/tiles/ground__frost.png", Vector2i(64, 96), Color("#f4f8ff"))
	_png(SCRATCH + "/tiles/ground.png", Vector2i(10, 10), Color.BLACK)
	var ts := Tiles.make_tileset([Color.RED, Color.BLUE], ["canyon", "frost"])
	var atlas := _atlas(ts)
	var block := 96
	_check(_region(atlas, 0, block) == _region(plain, 0, block), "a wrong-sized ground.png is ignored")
	_check(_region(atlas, block, block) == _region(plain, block, block), "the canyon looks stay painted and tinted")
	_check(atlas.get_pixel(3, 2 * block + 3).is_equal_approx(Color("#f4f8ff"))
		and atlas.get_pixel(64 + 3, 2 * block + 3).is_equal_approx(Color("#f4f8ff")),
		"ground__frost.png replaces the frost looks in both halves")
	var src := ts.get_source(0) as TileSetAtlasSource
	var shapes_ok := true
	for row in 3 * 6:
		for col in 8:
			var polys := src.get_tile_data(Vector2i(col, row), 0).get_collision_polygons_count(0)
			if polys != (1 if col >= 4 else 0):
				shapes_ok = false
	_check(shapes_ok, "collision columns are unchanged with pictures")

	# 3b. Stop names and tall pictures.
	_check(MapScript.stop_label_offset(null) == Vector2(-27, -24), "no stop picture: the name stays at the old spot")
	var lodge := Sprites.art("stop:frost")
	var lodge_top := Sprites.origin(lodge, Vector2.ZERO, Sprites.ANCHOR.stop).y
	_check(MapScript.stop_label_offset(lodge).y <= lodge_top - 3.0, "the name sits above the 40x32 lodge picture")
	var tall := ImageTexture.create_from_image(Image.create_empty(48, 48, false, Image.FORMAT_RGBA8))
	_check(MapScript.stop_label_offset(tall).y <= Sprites.origin(tall, Vector2.ZERO, Sprites.ANCHOR.stop).y - 3.0,
		"the name sits above a 48x48 picture")

	# 4. The map with pictures.
	Sprites.art_dir = sprite_dir
	Sprites.clear_cache()
	Tiles.art_dir = tile_dir
	var without := await _map_facts()
	Sprites.art_dir = SCRATCH + "/sprites"
	Tiles.art_dir = SCRATCH + "/tiles"
	Sprites.clear_cache()
	var with_art := await _map_facts()
	_check(without.streamed and int(without.obstacles) > 0 and without.ui_action == ["resident", "ui"],
		"the map check sees obstacles and Ui (%s)" % [without])
	_check(with_art == without, "obstacles and the action next to Ui are the same with pictures (%s / %s)" % [without, with_art])

	Sprites.art_dir = sprite_dir
	Tiles.art_dir = tile_dir
	Sprites.clear_cache()
	for f in ["sprites/prop__bigTree.png", "sprites/npc__ui.png", "sprites/stop__frost.png", "tiles/ground__frost.png", "tiles/ground.png"]:
		DirAccess.remove_absolute(SCRATCH + "/" + f)
	for d in ["sprites", "tiles", ""]:
		DirAccess.remove_absolute(SCRATCH + "/" + d if not d.is_empty() else SCRATCH)
	_check(not DirAccess.dir_exists_absolute(SCRATCH), "the scratch folder is removed")
	if _failures.is_empty():
		print("ART SLOTS PASS")
		quit(0)
	else:
		for f in _failures:
			printerr("ART SLOTS FAIL " + f)
		quit(1)


func _map_facts() -> Dictionary:
	var game := root.get_node("Game")
	var economy: Node = game.workshop
	economy.persistence_enabled = false
	var world := World.new_game(42, true, 12345)
	world.seeded["size"] = 1024
	economy._restore({"world": world.to_dict()})
	change_scene_to_file(game.SURFACE)
	for frame in 6:
		await process_frame
	var map: Node = current_scene.get_node("World")
	# Obstacles are added as chunks stream in; count them only once streaming is done.
	for frame in 600:
		if map._stream_complete:
			break
		await process_frame
	await process_frame
	var ui: Vector2 = map._resident_position(economy, "ui")
	map.queue_redraw()
	await process_frame
	var found: Dictionary = map.find_target(ui + Vector2(0.3, 0.3), "down")
	var boxes: Array = []
	for body: Node in map._bodies.get_children():
		boxes.append((body as Node2D).position if body is Node2D else Vector2.ZERO)
	boxes.sort()
	return {"streamed": map._stream_complete, "obstacles": boxes.size(), "boxes": boxes, "ui_action": [found.get("type"), found.get("id")]}


func _png(path: String, size: Vector2i, color: Color) -> void:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	image.save_png(path)


func _atlas(ts: TileSet) -> Image:
	return (ts.get_source(0) as TileSetAtlasSource).texture.get_image()


func _region(image: Image, row: int, height: int) -> PackedByteArray:
	return image.get_region(Rect2i(0, row, image.get_width(), height)).get_data()


func _same(a: Texture2D, b: Texture2D) -> bool:
	return a.get_image().get_data() == b.get_image().get_data() and a.get_size() == b.get_size()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)

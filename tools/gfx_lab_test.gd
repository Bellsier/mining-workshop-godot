extends SceneTree
## GRAPHICS LAB (docs/art/gfx-lab.md). Pictures and a manifest go to a scratch folder of its own under user://
## (a new name each run, removed at the end; run with a throwaway APPDATA as CI and tools/ do).
##   godot --headless --path . --script res://tools/gfx_lab_test.gd
## 1. Lab off: density 1, camera zoom 1, sprites drawn at their pixel size as before (#19 slots unchanged).
## 2. Texel scale: a slot picture "<key>@2x.png" and a manifest picture are drawn at their logical size, on the
##    same ground point as a 1x picture of that logical size.
## 3. Manifest acceptance: good entries load; wrong logical size, too-large stop, missing file and a size that is
##    not a whole number of logical pixels are left out and listed; ground pictures at 1x and 2x; a character
##    sheet becomes the player's eight animations (4 directions, walk and idle).
## 4. Options: zoom 48 / 72 / 96 -> camera zoom 1 / 1.5 / 2; gfx A / B / C -> density 1 / 2 / 3; bad values fall
##    back to 48 and B.
## 5. The lab map (B, zoom 72, manifest): ground 32-texel tiles at half scale, camera zoom 1.5, lab walls stop
##    the player at the area's edge, the player wears the manifest sheet with the feet on the same spot, and the
##    obstacles, buildings' drawn areas and feet lines, the player's speed and collision box are exactly the
##    same as on the map outside the lab.
## Prints "GFX LAB PASS" and exits 0, or lists the failures and exits 1.

const Sprites := preload("res://scripts/world/world_sprites.gd")
const Tiles := preload("res://scripts/world/world_tiles.gd")
const Lab := preload("res://scripts/lab/gfx_lab.gd")
const Manifest := preload("res://scripts/lab/art_manifest.gd")
const World := preload("res://scripts/world/world_state.gd")
const LabGround := preload("res://scripts/lab/lab_ground.gd")

var SCRATCH := "user://gfx_lab_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var _failures: Array[String] = []
var _files: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var sprite_dir: String = Sprites.art_dir
	var tile_dir: String = Tiles.art_dir
	DirAccess.make_dir_recursive_absolute(SCRATCH + "/sprites")
	DirAccess.make_dir_recursive_absolute(SCRATCH + "/lab")

	# 1. Lab off.
	Lab.configure({})
	Manifest.clear()
	_check(not Lab.active() and Lab.density() == 1 and Lab.camera_zoom() == 1.0 and Lab.gfx() == "-", "lab off: density 1, zoom 1")
	Sprites.art_dir = SCRATCH + "/sprites"
	Sprites.clear_cache()
	var painted := Sprites.prop("bigTree")
	_check(Sprites.texel_scale(painted) == 1 and Sprites.logical_size(painted) == painted.get_size(), "painted sprites are 1x")
	var at := Vector2(100, 200)
	var o1 := Sprites.origin(painted, at, Sprites.ANCHOR.prop)
	_check(o1 == Vector2(roundf(at.x - painted.get_width() / 2.0), roundf(at.y - painted.get_height() + Sprites.ANCHOR.prop)),
		"lab off: the ground point is computed exactly as before (%s)" % o1)

	# 2. A @2x slot picture of the same logical size stands on the same spot.
	var logical := Vector2i(painted.get_size())
	_png(SCRATCH + "/sprites/prop__bigTree@2x.png", logical * 2, Color("#30a040"))
	Sprites.clear_cache()
	var fine := Sprites.prop("bigTree")
	_check(fine.get_size() == Vector2(logical * 2) and Sprites.texel_scale(fine) == 2 and Sprites.logical_size(fine) == Vector2(logical),
		"prop__bigTree@2x.png is 2 texels per logical pixel (%s, %s)" % [fine.get_size(), Sprites.logical_size(fine)])
	_check(Sprites.origin(fine, at, Sprites.ANCHOR.prop) == o1, "the 2x picture stands on the same ground point")
	DirAccess.remove_absolute(SCRATCH + "/sprites/prop__bigTree@2x.png")

	# 3. Manifest.
	_png(SCRATCH + "/lab/base.png", Vector2i(128, 116), Color("#a06040"))
	_png(SCRATCH + "/lab/base_wrong.png", Vector2i(120, 116), Color.BLACK)
	_png(SCRATCH + "/lab/lodge.png", Vector2i(100, 100), Color.WHITE)
	_png(SCRATCH + "/lab/ui_odd.png", Vector2i(33, 49), Color.WHITE)
	_png(SCRATCH + "/lab/ground.png", Vector2i(128, 192), Color("#507040"))
	_png(SCRATCH + "/lab/ground_one.png", Vector2i(64, 96), Color("#c0c0f0"))
	var sheet := Image.create_empty(16 * 2 * 4, 24 * 2 * 4, false, Image.FORMAT_RGBA8)
	for row in 4:
		for col in 4:
			sheet.fill_rect(Rect2i(col * 32, row * 48, 32, 48), Color8(40 * row + 40, 40 * col + 40, 120))
	sheet.save_png(SCRATCH + "/lab/player.png")
	_files.append("lab/player.png")
	var doc := {"format": Manifest.FORMAT, "version": 1, "temporary": true,
		"sprites": {"base": {"file": "base.png", "texel_scale": 2}, "prop:bigTree": {"file": "missing.png", "texel_scale": 2},
			"stop:frost": {"file": "lodge.png", "texel_scale": 2}, "npc:ui": {"file": "ui_odd.png", "texel_scale": 2},
			"prop:rock": {"file": "../escape.png", "texel_scale": 2}},
		"ground": {"ground": {"file": "ground.png", "texel_scale": 2}, "ground__frost": {"file": "ground_one.png", "texel_scale": 1}},
		"characters": {"player": {"file": "player.png", "texel_scale": 2, "frame": [16, 24], "frames": 4, "fps": 8}}}
	var bad := doc.duplicate(true)
	bad.sprites = {"base": {"file": "base_wrong.png", "texel_scale": 2}}
	_json(SCRATCH + "/lab/bad.json", bad)
	Manifest.load_manifest(SCRATCH + "/lab/bad.json")
	_check(Manifest.sprite("base").is_empty() and str(Manifest.summary().errors).contains("logical size must be (64, 58)"),
		"a base picture of the wrong logical size is left out (%s)" % [Manifest.summary().errors])
	_json(SCRATCH + "/lab/manifest.json", doc)
	var count := Manifest.load_manifest(SCRATCH + "/lab/manifest.json")
	var s := Manifest.summary()
	_check(count == 4 and s.sprites == ["base"] and s.ground.size() == 2 and s.characters == ["player"] and s.temporary,
		"good entries load (%s)" % [s])
	var errors := str(s.errors)
	_check(errors.contains("prop:bigTree") and errors.contains("stop:frost") and errors.contains("npc:ui") and errors.contains("prop:rock")
		and s.errors.size() == 4, "missing file, too-large stop, odd size and a path out of the folder are listed (%s)" % [s.errors])
	Sprites.clear_cache()
	var cabin := Sprites.base()
	_check(cabin.get_size() == Vector2(128, 116) and Sprites.logical_size(cabin) == Vector2(64, 58)
		and Sprites.origin(cabin, at, Sprites.ANCHOR.base) == Sprites.origin(Sprites._paint_base(), at, Sprites.ANCHOR.base),
		"the manifest cabin is 2x, 64x58 logical, on the painted cabin's ground point")
	_check(Manifest.ground_image("ground", 2).get_size() == Vector2i(128, 192) and Manifest.ground_image("ground__frost", 2).get_size() == Vector2i(128, 192)
		and Manifest.ground_image("ground", 1).get_size() == Vector2i(64, 96), "ground pictures come at the asked density")
	var frames := Manifest.sprite_frames("player")
	var names := Array(frames.get_animation_names())
	names.sort()
	_check(names == ["idle_down", "idle_left", "idle_right", "idle_up", "walk_down", "walk_left", "walk_right", "walk_up"]
		and frames.get_frame_count("walk_left") == 4 and frames.get_frame_count("idle_up") == 1
		and (frames.get_frame_texture("walk_up", 2) as AtlasTexture).region == Rect2(64, 144, 32, 48),
		"the player sheet becomes the eight animations, rows down-left-right-up (%s)" % [names])

	# 4. Options.
	for pair in [["48", 1.0], ["72", 1.5], ["96", 2.0], ["50", 1.0]]:
		Lab.configure({"lab": "1", "zoom": pair[0]})
		_check(Lab.camera_zoom() == pair[1], "zoom %s -> camera zoom %s (got %s)" % [pair[0], pair[1], Lab.camera_zoom()])
	for pair in [["A", 1], ["B", 2], ["c", 3], ["X", 2]]:
		Lab.configure({"lab": "1", "gfx": pair[0]})
		_check(Lab.density() == pair[1], "gfx %s -> density %d" % [pair[0], pair[1]])

	# 5. The lab map against the same map outside the lab.
	Lab.configure({})
	Manifest.clear()
	Sprites.art_dir = sprite_dir
	Sprites.clear_cache()
	var outside := await _map_facts()
	Lab.configure({"lab": "1", "gfx": "B", "zoom": "72"})
	Manifest.load_manifest(SCRATCH + "/lab/manifest.json")
	Sprites.clear_cache()
	var inside := await _map_facts()
	_check(outside.obstacles > 0 and inside.obstacles == outside.obstacles and inside.boxes == outside.boxes,
		"the same obstacles in the lab (%d / %d)" % [inside.obstacles, outside.obstacles])
	_check(inside.occluders == outside.occluders, "buildings' drawn areas and feet lines are the same (%s)" % [inside.occluders.slice(0, 2)])
	_check(inside.speed == outside.speed and inside.feet == outside.feet, "speed and the feet box are the same (%s / %s)" % [inside.feet, outside.feet])
	_check(outside.zoom == 1.0 and inside.zoom == 1.5 and outside.ground_scale == 1.0 and inside.ground_scale == 0.5
		and inside.tile == 32 and outside.tile == 16, "lab: zoom 1.5, ground at 2 texels (%s)" % [inside])
	_check(not outside.walls and inside.walls and inside.blocked_out and not inside.blocked_in,
		"lab walls stop the player at the area's edge, not inside it")
	_check(inside.sprite_scale == 0.5 and inside.feet_y == 0.0 and outside.feet_y == 0.0 and inside.lab_art.begins_with("manifest"),
		"the player wears the manifest sheet with the feet on the same spot (%s)" % [inside.lab_art])

	# 6. The graphics owner's hand-off (art/lab/workshop-forest), as delivered.
	Lab.configure({"lab": "1", "gfx": "B", "zoom": "48", "size": "96"})
	Sprites.art_dir = "res://art/sprites/"
	_check(Manifest.load_manifest(Manifest.HANDOFF_PATH) > 0, "the hand-off manifest loads")
	var hs := Manifest.summary()
	_check(hs.errors.is_empty() and hs.temporary, "hand-off: no refused entry, marked temporary (%s)" % [hs.errors])
	for key in ["base", "prop:bigTree", "prop:sparseTree", "prop:rock"]:
		_check(key in hs.sprites, "hand-off fills slot " + key)
	_check(hs.terrain == 17 and hs.layers.size() == 4 and "player" in hs.characters, "hand-off: 17 ground cells, canopy and 3 shadows, the artisan (%s)" % [hs])
	Sprites.clear_cache()
	var hbase := Sprites.base()
	_check(Vector2i(Sprites.logical_size(hbase)) == Vector2i(64, 58) and Sprites.texel_scale(hbase) == 2,
		"hand-off workshop: 128x116 drawn at 64x58 logical")
	_check(Sprites.origin(hbase, Vector2(100, 100), Sprites.ANCHOR.base) == Vector2(68, 46), "hand-off workshop: same ground point as the painted one")
	var trunk := Sprites.prop("bigTree")
	_check(Vector2i(Sprites.logical_size(trunk)) == Vector2i(18, 27), "hand-off trunk fills prop:bigTree at 18x27 logical")
	var hframes := Manifest.sprite_frames("player")
	_check(hframes.get_frame_count("walk_left") == 4 and hframes.get_frame_count("idle_up") == 1
		and (hframes.get_frame_texture("walk_up", 2) as AtlasTexture).region == Rect2(576, 672, 192, 224)
		and (hframes.get_frame_texture("idle_right", 0) as AtlasTexture).region == Rect2(0, 448, 192, 224),
		"hand-off atlas: idle column 0, walk columns 1-4, rows down/left/right/up")
	var handoff := await _map_facts()
	_check(handoff.obstacles == outside.obstacles and handoff.boxes == outside.boxes and handoff.occluders == outside.occluders,
		"hand-off art: the same obstacles and building feet lines")
	_check(handoff.speed == outside.speed and handoff.feet == outside.feet and handoff.zoom == 1.0, "hand-off art: speed, feet box, camera 1")
	_check(not handoff.centered and handoff.offset == Vector2(-96, -208) and is_equal_approx(handoff.sprite_scale, 0.25),
		"size 96: the 192-px artisan at 1/4 (48 logical px), pivot (96, 208) on the feet (%s)" % [[handoff.offset, handoff.sprite_scale]])
	_check(handoff.ground.get("cells", {}).get("grass", 0) > 100 and handoff.ground.get("overlays", 0) > 0
		and handoff.ground.get("shadows", 0) > 10 and handoff.lab_ground_flag, "hand-off ground cells, path overlays and shadows (%s)" % [handoff.ground])
	_check(handoff.canopy and handoff.canopy_faded, "the canopy layer is there and goes faint over the player under a tree")
	Lab.configure({"lab": "1", "art": "off"})
	_check(Lab.active() and not Lab.art_on(), "art=off: the lab without the hand-off")
	Lab.configure({"lab": "1", "art": "r1"})
	_check(Lab.manifest_path() == Manifest.HANDOFF_PATH, "art=r1: the first hand-off")

	# 7. The designer's environment hand-off, round 2 (art/lab/workshop-forest-r2), as delivered.
	Lab.configure({"lab": "1", "gfx": "B", "zoom": "72", "size": "48", "land": "A"})  # plan A: the round-2 rule (no tree on walkable ground); plan B: tools/landscape_lab_test.gd
	_check(Lab.manifest_path() == "" and Lab.char_mode == "artisan" and Lab.base_mode == "slot" and Lab.yard_mode == "round",
		"round 2 is the default (artisan marker, slot workshop, round yard)")
	_check(Manifest.load_manifest() > 0 and Manifest.summary().path == Manifest.ENV_PATH, "round 2: the environment manifest loads by default")
	var es := Manifest.summary()
	_check(es.errors.is_empty() and es.temporary and es.env, "round 2: no refused entry, marked temporary (%s)" % [es.errors])
	for key in ["base", "ore:iron:discovered", "ore:coal:discovered", "prop:bigTree", "prop:sparseTree", "prop:rock"]:
		_check(key in es.sprites, "round 2 fills slot " + key)
	_check(es.terrain == 42 and es.layers.size() == 43 and "player" in es.characters,
		"round 2: 42 terrain cells, 43 pictures, the temporary artisan from round 1 (%s)" % [[es.terrain, es.layers.size(), es.characters]])
	_check(Manifest.group("grass-edge-v2").size() == 10 and Manifest.group("lab-15-masks").size() == 15
		and Manifest.group("generic-apron").size() == 8 and Manifest.group("workshop-specific").size() == 6,
		"round 2: 10 ground variants, 15 path masks, 8 yard edges, 6 workshop cells")
	var scene := Manifest.env_scene_cells()
	_check(scene.size() == 6 and ["workshop-apron-nw", Vector2(-64, -64)] in scene and ["workshop-approach-a", Vector2(-192, 0)] in scene
		and ["workshop-apron-se", Vector2(0, 0)] in scene, "the workshop cells sit where the composite puts them (%s)" % [scene])
	Sprites.clear_cache()
	var ebase := Sprites.base()
	_check(Vector2i(Sprites.logical_size(ebase)) == Vector2i(64, 58) and Sprites.origin(ebase, Vector2(100, 100), Sprites.ANCHOR.base) == Vector2(68, 46),
		"round 2 workshop: 128x116 at 64x58 logical on the same ground point")
	var iron := Sprites.ore("iron", "discovered")
	var hidden := Sprites.ore("iron", "undiscovered")
	_check(Sprites.logical_size(iron) == Vector2(24, 20) and Sprites.texel_scale(iron) == 2 and Sprites.texel_scale(hidden) == 1
		and Sprites.origin(iron, Vector2(100, 100), Sprites.ANCHOR.ore) == Sprites.origin(hidden, Vector2(100, 100), Sprites.ANCHOR.ore),
		"found iron: the sample at the painted vein's size and ground point; hidden veins unchanged")
	var env := await _map_facts()
	_check(env.obstacles == outside.obstacles and env.boxes == outside.boxes and env.occluders == outside.occluders,
		"round 2: the same obstacles and building feet lines (%d)" % env.obstacles)
	_check(env.speed == outside.speed and env.feet == outside.feet, "round 2: speed and the feet box unchanged")
	var ef: Dictionary = env.env
	_check(ef.ground_ids.size() >= 8 and ef.same_neighbour == 0, "ground: %d variants, no cell next to the same picture (%d)" % [ef.ground_ids.size(), ef.same_neighbour])
	_check("path-ew" in ef.overlays and ef.scene.size() == 6, "path masks and the 6 workshop cells are laid (%s)" % [ef.overlays])
	_check(ef.near_vein == 0 and ef.in_yard.all(func(id: String) -> bool: return id in ["ore-crate", "workbench", "timber"]),
		"decoration keeps clear of every vein and the yard (work props aside) (%s)" % [[ef.near_vein, ef.in_yard]])
	_check(ef.walk_trees == 0 and ef.trees > 50 and ef.standing > 100 and ef.low > 50, "decoration trees only where nobody walks (%s)" % [[ef.walk_trees, ef.trees, ef.standing, ef.low]])
	_check(ef.stable, "the same layout every time")
	_check(ef.bodies == env.obstacles and ef.boxes_large == env.obstacles, "decoration and the large workshop add no body")
	var slot_rect: Rect2 = ef.base_slot[0]
	var large_rect: Rect2 = ef.base_large[0]
	_check(ef.base_slot[1] == ef.base_large[1] and large_rect.size == Vector2(76, 69) and large_rect.end.y == slot_rect.end.y
		and is_equal_approx(large_rect.get_center().x, slot_rect.get_center().x) and ef.base_back == ef.base_slot,
		"base=large: 76x69 on the same ground point, same feet line (%s / %s)" % [slot_rect, large_rect])
	_check(ef.protagonist[0] and is_equal_approx(ef.protagonist[1], 1.0) and ef.protagonist[2] == Vector2(0, -12)
		and str(ef.protagonist[3]).begins_with("protagonist") and str(ef.artisan_back).begins_with("temporary artisan"),
		"char=player: the game's own 16x24 sheet at the size option; back to the artisan (%s)" % [ef.protagonist])
	_check(ef.square.size() == 12 and "yard-nw" in ef.square and "yard-es" in ef.square and "yard-fill" in ef.square and "yard-n" in ef.square
		and ef.square_scene == 0 and ef.round_back == 6, "yard=square: generic edges and corners; back to round (%s)" % [ef.square])
	_check(ef.variant_rock.begins_with("props/") and ef.variant_tree.ends_with("-trunk.png"), "each rock and tree its own picture (%s)" % [[ef.variant_rock, ef.variant_tree]])
	Lab.configure({})
	_check(not Sprites.lab_variant.is_valid(), "lab off: no picture variants")

	Lab.configure({})
	Manifest.clear()
	Sprites.art_dir = sprite_dir
	Tiles.art_dir = tile_dir
	Tiles.density = 1
	Sprites.clear_cache()
	for f in ["lab/base.png", "lab/base_wrong.png", "lab/lodge.png", "lab/ui_odd.png", "lab/ground.png", "lab/ground_one.png",
			"lab/player.png", "lab/manifest.json", "lab/bad.json"]:
		DirAccess.remove_absolute(SCRATCH + "/" + f)
	for d in ["lab", "sprites", ""]:
		DirAccess.remove_absolute(SCRATCH + "/" + d if not d.is_empty() else SCRATCH)
	_check(not DirAccess.dir_exists_absolute(SCRATCH), "the scratch folder is removed")
	if _failures.is_empty():
		print("GFX LAB PASS")
		quit(0)
	else:
		for f in _failures:
			printerr("GFX LAB FAIL " + f)
		quit(1)


func _map_facts() -> Dictionary:
	var game := root.get_node("Game")
	var economy: Node = game.workshop
	economy.persistence_enabled = false
	# The lab's own world both times (fixed layout, tunnel open so the forest is there).
	economy._restore({"world": Lab.lab_world()})
	change_scene_to_file(game.SURFACE)
	for frame in 6:
		await process_frame
	var map: Node = current_scene.get_node("World")
	for frame in 600:
		if map._stream_complete:
			break
		await process_frame
	for frame in 3:
		await process_frame
	var player: CharacterBody2D = map.player
	var boxes: Array = []
	for body: Node in map._bodies.get_children():
		boxes.append((body as Node2D).position if body is Node2D else Vector2.ZERO)
	boxes.sort()
	var occluders: Array = []
	for o: Dictionary in map.objects._occluders:
		occluders.append([o.rect, o.foot])
	var feet := player.get_node("Feet") as CollisionShape2D
	var sprite := player.get_node("Sprite") as AnimatedSprite2D
	var frame_tex := sprite.sprite_frames.get_frame_texture(sprite.animation, 0)
	var walls := map.has_node("LabWalls")
	var blocked_out := false
	var blocked_in := false
	if walls:
		var area := Lab.area_px(Vector2(map.state.base), map.UNIT)
		var start := player.global_transform
		# Just inside the right edge, moving right, then from the middle moving the same distance.
		player.global_position = Vector2(area.end.x - 8, area.get_center().y)
		blocked_out = player.test_move(player.global_transform, Vector2(64, 0))
		player.global_transform = start
		# No wall reaches into the area.
		for shape: CollisionShape2D in map.get_node("LabWalls").get_children():
			var size: Vector2 = (shape.shape as RectangleShape2D).size
			if Rect2(shape.position - size / 2.0, size).grow(-0.5).intersects(area):
				blocked_in = true
	var ground: Dictionary = current_scene.get_node("LabGround").summary() if current_scene.has_node("LabGround") else {}
	var canopy := map.has_node("Objects/LabCanopy")
	var faded := false
	if canopy:
		var tree_at := Vector2.ZERO
		var tree_p := {}
		for p: Dictionary in map.scenery_now:
			if str(p.kind) == "bigTree":
				tree_at = Vector2(float(p.x), float(p.y)) * map.UNIT
				tree_p = p
				break
		var start := player.position
		player.position = tree_at + Vector2(0, -20) # behind the trunk, under the crown
		(player.get_node("Camera2D") as Camera2D).reset_smoothing()
		for frame in 6:
			await process_frame
		var layer: Node2D = map.get_node("Objects/LabCanopy")
		var crown: Rect2 = layer.canopy_rect(tree_at, layer.canopy_layer(LabGround.species(tree_p)))
		faded = layer.faded > 0 or crown.intersects(layer.player_rect())
		if not faded:
			print("canopy: tree ", tree_at, " drawn ", layer.drawn, " rect ", crown, " player ", layer.player_rect())
		player.position = start
	var env := {}
	if Manifest.is_env() and current_scene.has_node("LabGround"):
		env = await _env_facts(map, current_scene.get_node("LabGround"))
	return {"env": env, "ground": ground, "canopy": canopy, "canopy_faded": faded, "lab_ground_flag": map.objects.lab_ground,
		"centered": sprite.centered, "offset": sprite.offset,
		"obstacles": boxes.size(), "boxes": boxes, "occluders": occluders,
		"speed": player.speed, "feet": [feet.position, (feet.shape as RectangleShape2D).size],
		"zoom": (player.get_node("Camera2D") as Camera2D).zoom.x, "ground_scale": map.ground.scale.x,
		"tile": map.ground.tile_set.tile_size.x, "walls": walls, "blocked_out": blocked_out, "blocked_in": blocked_in,
		"sprite_scale": sprite.scale.x, "feet_y": sprite.offset.y * sprite.scale.y + frame_tex.get_height() * sprite.scale.y / 2.0,
		"lab_art": str(sprite.get_meta("lab_art", ""))}


## Round 2 layout on the real lab map: ground variants, masks, decoration placement, options.
func _env_facts(map: Node, g: Node) -> Dictionary:
	var out := {}
	var unit: float = map.UNIT
	var same_neighbour := 0
	var used := {}
	for c: Vector2i in g.cells:
		used[g.cells[c]] = true
		for n in [Vector2i(1, 0), Vector2i(0, 1)]:
			if g.cells.get(c + n, "") == g.cells[c]:
				same_neighbour += 1
	out["ground_ids"] = used.keys()
	out["same_neighbour"] = same_neighbour
	out["overlays"] = g.overlays.values()
	out["scene"] = g.scene_cells.map(func(s: Array) -> String: return str(s[0]))
	var veins: Array = []
	for m: Dictionary in map.state.mines:
		veins.append(Vector2(float(m.x), float(m.y)) * unit)
	var near_vein := 0
	var in_yard := []
	for s: Dictionary in g.standing:
		for v: Vector2 in veins:
			if (s.at as Vector2).distance_to(v) < g.VEIN_CLEAR * unit:
				near_vein += 1
		if g.yard_cells.has(Vector2i(((s.at as Vector2) / unit).floor())):
			in_yard.append(s.id)
	for l: Array in g.low:
		for v: Vector2 in veins:
			if (l[1] as Vector2).distance_to(v) < g.VEIN_CLEAR_LOW * unit:
				near_vein += 1
	out["near_vein"] = near_vein
	out["in_yard"] = in_yard
	var walk_trees := 0
	for t: Dictionary in g.trees:
		if g.kinds.get(Vector2i(((t.at as Vector2) / unit).floor()), "") != "blocked":
			walk_trees += 1
	out["walk_trees"] = walk_trees
	out["trees"] = g.trees.size()
	out["standing"] = g.standing.size()
	out["low"] = g.low.size()
	# The same layout again from scratch (coordinates only, no randomness).
	var again: Node2D = load("res://scripts/lab/lab_ground.gd").new()
	again.map = map
	again.area = g.area
	again.yard_mode = g.yard_mode
	again.build()
	out["stable"] = again.cells == g.cells and again.overlays == g.overlays and again.standing.size() == g.standing.size() \
		and again.standing.map(func(s: Dictionary) -> Vector2: return s.at) == g.standing.map(func(s: Dictionary) -> Vector2: return s.at)
	again.free()
	# Decoration never adds a body: the obstacle list is the map's own.
	out["bodies"] = map._bodies.get_child_count()
	var objects: Node = map.objects
	var base_occ := func() -> Array:
		for o: Dictionary in objects._occluders:
			if str(o.name[1]) == "공방":
				return [o.rect, o.foot]
		return []
	out["base_slot"] = base_occ.call()
	Lab.base_mode = "large"
	Lab.apply_base(map)
	out["base_large"] = base_occ.call()
	out["boxes_large"] = map._bodies.get_child_count()
	Lab.base_mode = "slot"
	Lab.apply_base(map)
	out["base_back"] = base_occ.call()
	# A taller drawn person is "behind" the workshop from further north (its picture reaches the roof).
	out["person_24"] = objects.lab_person
	var player: Node2D = map.player
	var sprite := player.get_node("Sprite") as AnimatedSprite2D
	Lab.char_mode = "player"
	Lab.dress_player(player)
	out["protagonist"] = [sprite.sprite_frames == (sprite.get_meta("lab_own") as Array)[0], sprite.scale.x, sprite.offset, str(sprite.get_meta("lab_art", ""))]
	Lab.char_mode = "artisan"
	Lab.dress_player(player)
	out["artisan_back"] = str(sprite.get_meta("lab_art", ""))
	Lab.yard_mode = "square"
	Lab.rebuild_art(map)
	await process_frame
	var square: Node = map.get_parent().get_node("LabGround")
	out["square"] = square.yard_cells.values()
	out["square_scene"] = square.scene_cells.size()
	Lab.yard_mode = "round"
	Lab.rebuild_art(map)
	await process_frame
	out["round_back"] = map.get_parent().get_node("LabGround").scene_cells.size()
	out["variant_rock"] = str(LabGround.variant({"kind": "rock", "x": 1.0, "y": 2.0}).get("file", ""))
	out["variant_tree"] = str(LabGround.variant({"kind": "bigTree", "x": -7.0, "y": -2.36}).get("file", ""))
	return out


func _png(path: String, size: Vector2i, color: Color) -> void:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	image.save_png(path)
	_files.append(path)


func _json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)

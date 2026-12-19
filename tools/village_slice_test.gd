extends SceneTree
## START VILLAGE SLICE (docs/art/village-slice.md): the approved-design candidate pictures, the plan B landscape and
## the HUD trial in one place, and the play through it. Everything is walked and pressed, nothing is teleported
## except where a line says so.
##   godot --headless --path . --fixed-fps 60 --script res://tools/village_slice_test.gd
## Prints "VILLAGE SLICE PASS". Writes only wrong sample sheets under user://slice-test.

const Lab := preload("res://scripts/lab/gfx_lab.gd")
const Hud := preload("res://scripts/lab/hud_lab.gd")
const Goals := preload("res://scripts/lab/hud_goals.gd")
const Manifest := preload("res://scripts/lab/art_manifest.gd")
const Grove := preload("res://scripts/lab/lab_grove.gd")
const Layout := preload("res://scripts/village_layout.gd")
const WorldData := preload("res://scripts/world/world_data.gd")

var _failures: Array[String] = []
var _checks := 0
var game: Node
var eco: Node
var map: Node
var view: Node


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)
	await _frames(2)


func _options(extra := {}) -> void:
	var given := {"slice": "1"}
	given.merge(extra)
	Lab.configure(Lab.slice_defaults(given))
	Hud.configure({"hud": "lab"})
	Manifest.load_manifest(Lab.manifest_path())
	Manifest.load_slice()


func _load(world := "small") -> void:
	_options({"world": world})
	eco._restore({"world": Lab.lab_world()})
	game.go(game.SURFACE, "Start")
	await _arrive("WorldMap")


func _arrive(scene: String) -> bool:
	for i in 240:
		await process_frame
		if current_scene != null and current_scene.name == scene and current_scene.has_node("Player"):
			await _frames(8)
			map = current_scene.get_node_or_null("World")
			view = map.get_node_or_null("HudLab") if map != null else null
			return true
	return false


func _hold(direction: Vector2) -> void:
	for item: Array in [["move_left", -direction.x], ["move_right", direction.x], ["move_up", -direction.y], ["move_down", direction.y]]:
		if item[1] > 0.35:
			Input.action_press(item[0])
		else:
			Input.action_release(item[0])


## Walks with the move keys to a place, along the grid way round every wall (the landscape's own reach grid).
func _walk(to: Vector2, reach: float) -> bool:
	var route := _route(map.player.position / 64.0, to)
	for spot: Vector2 in route:
		for i in 90:
			var at: Vector2 = map.player.position / 64.0
			if at.distance_to(to) <= reach:
				_hold(Vector2.ZERO)
				await _frames(3)
				return true
			var step := spot - at
			if step.length() < 0.12:
				break
			_hold(Vector2(signf(step.x) if absf(step.x) > 0.06 else 0.0, signf(step.y) if absf(step.y) > 0.06 else 0.0))
			await physics_frame
			await process_frame
	_hold(Vector2.ZERO)
	await _frames(3)
	return (map.player.position / 64.0).distance_to(to) <= reach


func _route(from: Vector2, to: Vector2) -> Array:
	var space: PhysicsDirectSpaceState2D = map.get_world_2d().direct_space_state
	var feet: CollisionShape2D = map.player.get_node("Feet")
	var shape := RectangleShape2D.new()
	shape.size = feet.shape.size + Vector2(4, 4)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.exclude = [map.player.get_rid()]
	query.collision_mask = map.player.collision_mask
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(-48, -48, 112, 96)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	for y in range(-48, 48):
		for x in range(-48, 64):
			query.transform = Transform2D(0.0, Vector2(x, y) * 16.0 + feet.position)
			if not space.intersect_shape(query, 1).is_empty():
				grid.set_point_solid(Vector2i(x, y))
	var start := Vector2i((from * 4.0).round())
	var goal := Vector2i((to * 4.0).round())
	grid.set_point_solid(start, false)
	if grid.is_point_solid(goal):
		# a vein or a wall: the free spot nearest to it
		var best := goal
		var near := INF
		for dy in range(-6, 7):
			for dx in range(-6, 7):
				var c := goal + Vector2i(dx, dy)
				if not grid.is_point_solid(c) and Vector2(c).distance_to(to * 4.0) < near and not grid.get_id_path(start, c).is_empty():
					near = Vector2(c).distance_to(to * 4.0)
					best = c
		goal = best
	return Array(grid.get_id_path(start, goal)).map(func(c: Vector2i) -> Vector2: return Vector2(c) / 4.0)


func _run() -> void:
	game = root.get_node("Game")
	eco = game.workshop
	eco.persistence_enabled = false
	_options_given()
	_pictures()
	_wrong_pictures()
	await _places()
	await _play()
	await _large()
	await _off()
	_check(not FileAccess.file_exists("user://workshop_save.json"), "no save file")
	for line in _failures:
		print("FAIL " + line)
	print("%d checks" % _checks)
	print("VILLAGE SLICE PASS" if _failures.is_empty() else "VILLAGE SLICE FAILED %d" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


## The pictures still to come (the sites, the board, the garden, the house inside), tried with plain samples at
## their exact sizes: each stands where the game paints its own, a wrong size is refused alone, and walls, doors and
## what E does stay the same.
func _places() -> void:
	var dir := "user://slice-test"
	await _load()
	var boxes: Array = map.objects.get_node("VillageBodies").get_children().map(func(b: Node2D) -> Vector2: return b.position)
	var answers := _answers()
	_check(map.objects._standing.filter(func(s: Dictionary) -> bool: return s.kind == "board").is_empty(), "without a picture the board is the game's")
	var places := {"moon": {"file": "small.png"}}
	for id: String in Manifest.PLACES:
		var file := "place-%s.png" % id.replace(":", "-")
		var size: Vector2i = Manifest.PLACES[id] if id != "shelf" else Vector2i(64, 58)
		var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
		image.fill(Color.STEEL_BLUE)
		image.save_png(dir.path_join(file))
		places[id] = {"file": file}
	var f := FileAccess.open(dir + "/places.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"format": "mining-workshop-slice-art", "version": 1, "temporary": true, "places": places}))
	f.close()
	Manifest.load_slice(dir + "/places.json")
	_check(Manifest.summary().errors.size() == 2 and Manifest.place("shelf").is_empty() and Manifest.place("moon").is_empty(), "only the wrong two refused: %s" % [Manifest.summary().errors])
	_check(Manifest.summary().slice.places.size() == Manifest.PLACES.size() - 1, "the others taken")
	game.go(game.SURFACE, "Start")
	await _frames(2)
	await _arrive("WorldMap")
	_check(map.objects.get_node("VillageBodies").get_children().map(func(b: Node2D) -> Vector2: return b.position) == boxes, "the walls did not move")
	_check(_answers() == answers, "E answers the same everywhere")
	var sites: Dictionary = eco.state.village.sites
	for key: String in ["appraiser", "museum"]:
		var at := Vector2(sites[key].x, sites[key].y) * 64.0
		var found: Array = map.objects._occluders.filter(func(o: Dictionary) -> bool: return o.name[1] == Layout.V().FACILITIES[key].name)
		_check(found.size() == 1 and found[0].rect.end.y == at.y - 6.0 and found[0].rect.size == Vector2(Manifest.PLACES[key + ":0"]) / 2.0, "%s stands on its ground point" % key)
		_check(found[0].name[0].y < found[0].rect.position.y, "%s: the name is above the picture" % key)
	_check(map.objects._standing.filter(func(s: Dictionary) -> bool: return s.kind == "board").size() == 1, "the board stands in ground order")
	game.go("res://scenes/world/house.tscn", "Start")
	await _arrive("House")
	_check(map.pictures.size() == map.H.FURNITURE.size() - 1, "furniture pictures, the refused shelf painted")
	await _frames(2)
	_check(not game._hud._hint_card.visible, "the next-step card waits outside, off the bed")
	var person: Node2D = current_scene.get_node("Player")
	var table: Dictionary = map.pictures.filter(func(p: Dictionary) -> bool: return p.key == "table")[0]
	for south: bool in [false, true]:
		person.position = Vector2(2.25, 2.0 if south else 1.2) * 64.0
		await _frames(2)
		_check((table.sprite.z_index > person.z_index) != south, "the table is %s the person" % ("behind" if south else "in front of"))
	game.go(game.SURFACE, "Start")
	await _arrive("WorldMap")
	_check(game._hud._hint_card.visible, "the next-step card is back outside")
	Manifest.clear()


## What E does around the village. Residents walk with the clock, so they are left out: pictures must not change
## what stands still.
func _answers() -> Array:
	var out: Array = []
	var people: Array = map.residents.view if is_instance_valid(map.residents) else []
	if is_instance_valid(map.residents):
		map.residents.view = []
	for y in range(-16, 8):
		for x in range(-4, 20):
			out.append(map.context_at(Vector2(x, y) * 32.0))
	if is_instance_valid(map.residents):
		map.residents.view = people
	return out


func _options_given() -> void:
	var d := Lab.slice_defaults({"slice": "1"})
	_check([d.lab, d.gfx, d.zoom, d.char, d.land, d.grove] == ["1", "B", "72", "hero", "B", "mid"], "slice defaults: %s" % [d])
	_check(Lab.slice_defaults({"slice": "1", "grove": "low", "char": "artisan"}).grove == "low", "an option given wins")
	Lab.configure({"lab": "1"})
	_check(not Lab.slice(), "?lab=1 alone is not the slice")


func _pictures() -> void:
	_options()
	_check(Lab.slice() and Manifest.summary().errors.is_empty(), "no picture refused: %s" % [Manifest.summary().errors])
	for key: String in ["base", "house"]:
		_check(Manifest.sprite(key).get("file", "") in ["workshop.png", "house.png"], "the slice's %s" % key)
	_check(Manifest.sprite("base").logical == Vector2i(64, 58) and Manifest.sprite("house").logical == Vector2i(72, 58), "building sizes")
	_check(Manifest.is_env() and Manifest.has_terrain() and not Manifest.layer("oak-canopy").is_empty() and not Manifest.sprite("prop:rock").is_empty(),
		"the environment stays under it")
	_check(Manifest.has_hero() and Manifest.character("player").cell == Manifest.HERO_CELL and Manifest.character("player").columns == 5, "standing hero, artisan walk underneath")
	var frames := Manifest.hero_frames()
	var own: bool = Manifest.hero_walk() == "hero"
	for dir: String in ["down", "left", "right", "up"]:
		var idle: AtlasTexture = frames.get_frame_texture("idle_" + dir, 0)
		var walk: AtlasTexture = frames.get_frame_texture("walk_" + dir, 0)
		_check(frames.get_frame_count("idle_" + dir) == 1 and frames.get_frame_count("walk_" + dir) == 4, "frames %s" % dir)
		_check(idle.atlas != walk.atlas, "a standing picture is never used as a step (%s)" % dir)
		_check(own or walk.atlas == Manifest.character("player").texture, "the fallback walk is the artisan's own (%s)" % dir)


## Each wrong entry is refused alone, and what was there before is shown.
func _wrong_pictures() -> void:
	var dir := "user://slice-test"
	DirAccess.make_dir_recursive_absolute(dir)
	for item: Array in [["small", Vector2i(64, 58)], ["walk", Vector2i(768, 896)], ["holes", Vector2i(960, 896)], ["tile", Vector2i(128, 128)], ["wide", Vector2i(200, 40)]]:
		var image := Image.create_empty(item[1].x, item[1].y, false, Image.FORMAT_RGBA8)
		if item[0] != "holes":
			image.fill(Color.RED)
		image.save_png("%s/%s.png" % [dir, item[0]])
	var wrong := {"format": "mining-workshop-slice-art", "version": 1, "temporary": true,
		"sprites": {"base": {"file": "small.png", "texel_scale": 2}, "house": {"file": "none.png", "texel_scale": 2}},
		"hero": {"idle": {"file": "small.png"}, "walk": {"file": "walk.png"}},
		"layers": {"oak-canopy": {"file": "small.png"}, "grass-base": {"file": "tile.png"}, "unknown": {"file": "tile.png"}},
		"props": [{"id": "wide", "file": "wide.png", "anchor": "base", "offset": [50, 0]}, {"id": "nowhere", "file": "tile.png", "anchor": "moon", "offset": [0, 0]}]}
	var write := func(m: Dictionary) -> void:
		var f := FileAccess.open(dir + "/m.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(m))
		f.close()
	Manifest.load_manifest()
	var env_base: String = Manifest.sprite("base").file
	var oak: Texture2D = Manifest.layer("oak-canopy").texture
	var grass := Manifest.terrain("grass-base")
	write.call(wrong)
	Manifest.load_slice(dir + "/m.json")
	_check(Manifest.summary().errors.size() == 8, "eight refused: %s" % [Manifest.summary().errors])
	_check(Manifest.sprite("base").file == env_base and Manifest.sprite("house").is_empty() and Manifest.layer("oak-canopy").texture == oak, "what was there stays")
	_check(Manifest.terrain("grass-base") != grass, "a ground cell of the right size is swapped")
	_check(not Manifest.has_hero() and Manifest.slice_props().is_empty(), "no hero, no prop")
	wrong.hero = {"walk": {"file": "holes.png"}}
	write.call(wrong)
	Manifest.load_manifest()
	Manifest.load_slice(dir + "/m.json")
	_check(not Manifest.has_hero() and Manifest.hero_walk() == "artisan (fallback)", "an empty step is refused")
	write.call({"format": "other"})
	Manifest.load_manifest()
	_check(Manifest.load_slice(dir + "/m.json") == 0 and Manifest.is_env(), "another format leaves the environment")
	Manifest.load_manifest()
	Manifest.load_slice("res://none.json")
	_check(Manifest.is_env() and not Manifest.has_hero(), "a missing file leaves the environment")


func _standing_order() -> void:
	var parts := Layout.district_parts(eco.state.village.district)
	var house := Vector2(parts.house.x, parts.house.y)
	var names: Array = map.objects._occluders.map(func(o: Dictionary) -> String: return o.name[1])
	for item: Array in [["공방", Vector2(map.state.base)], ["내 집", house]]:
		var o: Dictionary = map.objects._occluders[names.find(item[0])]
		map.player.position = item[1] * 64.0 + Vector2(0, 14) # placed by the test: in front, then behind
		_check(not map.objects.covering().has(names.find(item[0])), "%s: in front of the door, drawn over the wall" % item[0])
		map.player.position = Vector2(item[1].x * 64.0 + 20.0, float(o.foot) - 24.0)
		_check(map.objects.covering().has(names.find(item[0])), "%s: behind it, hidden by the wall" % item[0])
	map.player.position = Vector2(map.state.base) * 64.0


func _play() -> void:
	await _load()
	_check(map != null and view != null and map.has_node("LabGrove") and current_scene.has_node("LabGround"), "art, grove and HUD together")
	_check(not eco.persistence_enabled and not map.get_node("WorldUI/Minimap").visible, "nothing saved, no minimap")
	_check(map.get_node("LabGrove").summary().get("status") == "ok", "the grove is laid, all reachable: %s" % [map.get_node("LabGrove").summary()])
	var sprite: AnimatedSprite2D = map.player.get_node("Sprite")
	_check(str(sprite.get_meta("lab_art", "")).begins_with("hero candidate"), "the hero stands")
	_standing_order()
	var ground: Node = current_scene.get_node("LabGround")
	var placed: Dictionary = ground.summary()
	_check(int(placed.tracks) >= 1 and placed.props.has("repair-spares"), "roads, plaza and the house's prop from the first picture: %s" % [placed])
	_check(ground.on_track(Vector2(Layout.district_parts(map.get_node("LabGrove")._village().district).plaza.x, Layout.district_parts(map.get_node("LabGrove")._village().district).plaza.y) * 64.0), "the plaza is dirt")
	_check(ground.low.all(func(l: Array) -> bool: return not ground.on_track(l[1])), "no plant on a road")
	_check(placed.props.size() + placed.props_skipped.size() == Manifest.slice_props().size(), "every prop placed or explained: %s" % [placed.props_skipped])
	print("props placed %s skipped %s" % [placed.props, placed.props_skipped])
	for e: Dictionary in Goals.list(map.state, eco.state):
		_check(Lab.area_px(Vector2(map.state.base), 1.0).has_point(e.at), "no destination behind the lab's walls: %s" % e.id)

	# to the iron and the coal by the needle's goal, securing and mining with E
	for item: Array in [["mine_start_iron", "iron", 6], ["mine_start_coal", "coal", 3]]:
		var vein: Dictionary = map.state.mine_by_id(item[0])
		view.choose("mine:" + item[0])
		_check(Hud.goal.get("id") == "mine:" + item[0], "chosen: %s" % item[0])
		var reached := await _walk(Vector2(vein.x, vein.y), 0.95)
		_check(reached and Hud.goal.is_empty(), "walked to %s, arrival clears it (%s)" % [item[0], map.player.position / 64.0])
		await _frames(50)
		_check(view.compass.extend == 0.0, "the blue needle is stowed")
		for i in int(item[2]) + 1:
			await _key(KEY_E)
		_check(str(map.state.mine_by_id(item[0]).developmentState) == "secured" and Manifest.sprite("ore:%s:secured" % item[1]).get("file", "") == "ore-%s-secured.png" % item[1],
			"%s keeps its new picture once secured" % item[1])
		_check(float(eco.state.inventory.get(item[1], 0)) >= float(item[2]), "%s mined: %s" % [item[1], eco.state.inventory])
	# choose, then clear
	view.choose("base")
	_check(not Hud.goal.is_empty(), "the workshop is chosen")
	view.choose("")
	_check(Hud.goal.is_empty(), "and cleared")
	# the workshop: door, craft, sell
	_check(await _walk(Vector2(map.state.base) + Vector2(0, 0.25), 0.3), "back at the workshop door: %s" % (map.player.position / 64.0))
	await _key(KEY_E)
	_check(game._hud.is_workshop_open(), "E at the door opens the workshop")
	var gold := float(eco.state.gold)
	_check(eco.craft("steel") and float(eco.state.inventory.get("steel", 0)) >= 1.0, "steel crafted")
	_check(eco.sell("steel") and float(eco.state.gold) == gold + 5.0, "sold at the game's price: %s" % eco.state.gold)
	await _key(KEY_ESCAPE)
	# home and out again
	var parts := Layout.district_parts(eco.state.village.district)
	var door := Vector2(parts.house.x, parts.house.y)
	view.choose("house")
	_check(await _walk(door + Vector2(0, 0.2), 0.2), "walked home: %s" % (map.player.position / 64.0))
	_check(map.context_at(map.player.position).contains("house"), "the door answers: %s" % map.context_at(map.player.position))
	await _key(KEY_E)
	_check(await _arrive("House"), "E enters the house")
	var inside: Node2D = current_scene.get_node("Player")
	_check(str(inside.get_node("Sprite").get_meta("lab_art", "")).begins_with("hero candidate"), "the same person inside")
	Input.action_press("move_down")
	var back := await _arrive("WorldMap")
	Input.action_release("move_down")
	_check(back and (map.player.position / 64.0).distance_to(door) < 0.8, "walked out onto the step")
	_check(Hud.active() and view != null, "the HUD is back")


func _large() -> void:
	await _load("1024")
	_check(Goals.is_large(map.state) and view != null, "1024 opens")
	_check(Goals.list(map.state, eco.state).all(func(e: Dictionary) -> bool: return not str(e.id).begins_with("zone:") or e.id == "zone:meadow"), "regions beyond the lab's walls are not offered")


func _off() -> void:
	var boxes := JSON.stringify(WorldData.obstacle_boxes())
	var lab_world := JSON.stringify(Lab.lab_world())
	Lab.configure({})
	Hud.configure({})
	Manifest.clear()
	_check(JSON.stringify(WorldData.obstacle_boxes()) == boxes, "the game's obstacles are the same with and without the slice")
	_check(not lab_world.contains("slice"), "nothing of the slice in the world data")
	eco._restore({"world": preload("res://scripts/world/world_state.gd").new_game(42).to_dict()})
	game.go(game.SURFACE, "Start")
	await _arrive("WorldMap")
	_check(view == null and not current_scene.has_node("LabGround") and map.get_node("WorldUI/Minimap").visible, "without the option the game is as before")
	_check(not map.player.get_node("Sprite").has_meta("lab_art") and Manifest.sprite("house").is_empty(), "its own person and house")

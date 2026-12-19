extends "res://tools/village_slice_test.gd"
## Isolated candidate test. The schedule matrix exercises all eight roles without unlocking them in a save.
const People := preload("res://scripts/world/village_residents.gd")
const Sprites := preload("res://scripts/world/world_sprites.gd")
const Sound := preload("res://scripts/audio/audio_director.gd")


func _run() -> void:
	game = root.get_node("Game")
	eco = game.workshop
	eco.persistence_enabled = false
	Lab.configure(Lab.slice_defaults({"slice": "1", "astra": "1"}))
	Hud.configure({"hud": "lab"})
	Manifest.load_manifest(Lab.manifest_path())
	Manifest.load_slice()
	Manifest.load_astra()
	Sprites.clear_cache()
	_check(Manifest.summary().errors.is_empty(), str(Manifest.summary().errors))
	for id: String in Manifest.PLACES:
		_check(not Manifest.place(id).is_empty(), id)
	for person: Dictionary in People.roster():
		# A candidate whose look is not decided yet (LIFE AND RELATIONS newcomer) has no picture: the painted figure.
		if person.get("candidate", false):
			_check(Sprites.art("npc:" + str(person.id)) == null, person.id + " candidate stays unpainted")
			continue
		_check(Sprites.art("npc:" + str(person.id)) != null, person.id)
	for zone in ["moss", "mist", "canyon", "starlight", "frost", "volcano"]:
		for suffix in ["", "_lit"]:
			_check(Sprites.art("stop:" + zone + suffix) != null, zone + suffix)
	var sounds := {}
	for name in ["wind", "rail", "drip", "cistern", "birds", "yard"]:
		var wave := Sound.ambient_wave(name)
		sounds[hash(wave.data)] = true
	_check(sounds.size() == 6, "distinct waveforms")
	eco._restore({"world": Lab.lab_world()})
	game.go(game.SURFACE, "Start")
	_check(await _arrive("WorldMap"), "world")
	var anchors: Dictionary = eco.resident_anchors()
	var routes: RefCounted = map.residents._routes
	var walls: Array[Rect2] = []
	for group in ["Obstacles", "Objects/VillageBodies"]:
		for body in map.get_node(group).get_children():
			var shape := body.get_child(0) as CollisionShape2D
			if shape != null and shape.shape is RectangleShape2D:
				var size: Vector2 = shape.shape.size / 64.0
				walls.append(Rect2(map.to_local(shape.global_position) / 64.0 - size / 2, size))
	var trees := map.get_node_or_null("LabGrove/GroveBodies")
	if trees != null:
		for shape: CollisionShape2D in trees.get_children():
			if shape.shape is RectangleShape2D and not shape.disabled:
				var size: Vector2 = shape.shape.size / 64.0
				walls.append(Rect2(map.to_local(shape.global_position) / 64.0 - size / 2, size))
	map.residents._refresh()
	_check(not walls.is_empty(), "collision geometry")
	print("Obstacles ", walls.size(), ", anchors ", anchors, ", grid ", routes.grid.region)
	var samples := 0
	for person: Dictionary in People.roster():
		for tick in 480:
			var point: Variant = routes.position(person, tick / 20.0, anchors)
			if point == null:
				continue
			samples += 1
			for wall in walls:
				if wall.grow(0.06).has_point(point):
					_check(false, "%s crosses wall %s at %s" % [person.id, wall, point])
					break
	_check(samples > 1000, "outdoor coverage")
	var seen := {}
	for hour in range(6, 20):
		eco.state.active_seconds = int((hour - 6) * 37.5 + 20)
		map.residents._refresh()
		for person: Dictionary in map.residents.outdoors():
			var id: String = map.context_at(person.at * 64)
			_check(id == map.context_id(map._target), "E id")
			if id.begins_with("villager:"):
				_check(id == "villager:" + str(map.residents._selected), "highlight")
				if not seen.has(id):
					var who: String = map.residents._selected
					var before := int(eco.state.get("residents", {}).get(who, {}).get("talks", 0))
					map.interact(id)
					_check(eco.state.get("residents", {}).get(who, {}).get("talks", 0) == before + 1, "E talked to " + who)
				seen[id] = true
			else:
				_check(map.residents._selected == "", "no false highlight")
	_check(seen.size() >= 3, "three starting residents reachable")
	print("Outdoor samples ", samples, ", target ids ", seen.keys())
	Lab.configure(Lab.slice_defaults({"slice": "1", "astra": "1", "world": "1024"}))
	eco._restore({"world": Lab.lab_world()})
	for zone in ["moss", "mist", "canyon", "starlight", "frost", "volcano"]:
		_check(not eco.visit_frontier(zone).is_empty(), "visit " + zone)
		_check(eco.state.village_life.stops.has(zone), "visit flag " + zone)
		if zone == "frost":
			_check(not eco.state.village_life.get("lodge_open", false), "lodge first visit")
			eco.visit_frontier(zone)
			_check(eco.state.village_life.get("lodge_open", false), "lodge restored")
	for line in _failures:
		print("FAIL " + line)
	print("ASTRA PASS" if _failures.is_empty() else "ASTRA FAILED")
	quit(0 if _failures.is_empty() else 1)

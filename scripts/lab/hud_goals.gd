extends RefCounted
## HUD LAB: what can be chosen as the destination, and whether the player is there. Only what the game already shows
## the player: found veins, open facilities and building sites, the journal's current goals, and in the 1024 world the
## regions its bag picker already names. Hidden veins and the land behind a closed tunnel are never listed.

const WorldState := preload("res://scripts/world/world_state.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const WorldTerrain := preload("res://scripts/world/world_terrain.gd")
const Guidance := preload("res://scripts/expedition/guidance.gd")
const Layout := preload("res://scripts/village_layout.gd")
const GfxLab := preload("res://scripts/lab/gfx_lab.gd")
const SITE_NAMES := {"appraiser": "감정소", "museum": "박물관"}
## A region's stop counts as reached where the game's own text says "도착"; the rest at about the reach to act on them.
const ZONE_REACH := 1.5
const REACH := 1.2


static func is_large(world: RefCounted) -> bool:
	return world.seeded.get("size") == WorldState.LARGE_SEEDED_SIZE


## Every destination: [{id, name, at (world units), reach, color}].
static func list(world: RefCounted, state: Dictionary) -> Array:
	var out: Array = []
	var add := func(id: String, name: String, at: Vector2, color: Color, reach := REACH) -> void:
		out.append({"id": id, "name": name, "at": at, "reach": reach, "color": color})
	add.call("base", "공방", Vector2(world.base), Color("c9772f"))
	var village: Dictionary = state.get("village", {})
	for key: String in Layout.ORDER:
		var site: Variant = village.get("sites", {}).get(key)
		if site is Dictionary:
			var open := int(village.get("stage", {}).get(key, 0)) >= 2
			add.call("site:" + key, SITE_NAMES[key] + ("" if open else " 터"), Vector2(site.x, site.y), Color("4d87bb") if open else Color("7a746c"))
	if village.get("district") is Dictionary:
		var door: Dictionary = Layout.district_parts(village.district).house
		add.call("house", "집", Vector2(door.x, door.y), Color("4f8246"))
	for i in world.workshops.size():
		var hut: Dictionary = world.workshops[i]
		add.call("hut:" + str(hut.id), "제작소 %d" % (i + 1), Vector2(hut.x, hut.y), Color("5c7490"))
	if world.tunnel_unlocked:
		var y := float(WorldData.terrain().TUNNEL.Y)
		add.call("tunnel", "터널 입구", Vector2(WorldTerrain.rock_face_x(y), y), Color("4a4048"))
		for at: Vector2 in Guidance.surface_points(world.story, world.expedition):
			add.call("story:%.2f,%.2f" % [at.x, at.y], "탐사 목표", at, Color("d99a2b"))
	for m: Dictionary in world.mines:
		if world.is_discovered(m):
			add.call("mine:" + str(m.id), WorldData.resource_name(m.resource) + " 광맥", Vector2(m.x, m.y), Color("8a5a44"))
	if is_large(world):
		for zone: String in WorldState.FRONTIER_NAMES:
			add.call("zone:" + zone, WorldState.FRONTIER_NAMES[zone], WorldState.frontier_stop(zone), Color("7b5ea7"), ZONE_REACH)
	if GfxLab.active(): # the graphics lab has walls: nothing behind them can be reached
		var walked := GfxLab.area_px(Vector2(world.base), 1.0)
		out = out.filter(func(e: Dictionary) -> bool: return walked.has_point(e.at))
	return out


static func find(id: String, world: RefCounted, state: Dictionary) -> Dictionary:
	for entry: Dictionary in list(world, state):
		if entry.id == id:
			return entry
	return {}


static func arrived(goal: Dictionary, at: Vector2) -> bool:
	return not goal.is_empty() and at.distance_to(goal.at) < float(goal.reach)


## The needle's angle on screen, clockwise from straight up. World y grows southward; `view` is the canvas rotation
## (0 today: the camera never turns).
static func bearing(from: Vector2, to: Vector2, view := 0.0) -> float:
	return wrapf((to - from).angle() + PI / 2.0 + view, -PI, PI)

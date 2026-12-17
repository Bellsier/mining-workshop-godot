extends Node2D
## GRAPHICS LAB ground and decoration (hand-off art only). Picture only: every tile's collision stays on the
## painted 16-px ground layer underneath, every obstacle, vein and door is the game's own, and nothing placed
## here collides or can be used (decoration is walked through, like grass).
##
## World cells (64x64 logical, one hand-off terrain picture each) inside the lab area, and DECOR_BORDER cells
## past its walls (seen, never reached), are classified from the painted tiles:
##   meadow  all sixteen 16-px tiles grass or path (inside the lab area)
##   forest  all BEYOND (the floor past the tunnel, inside the lab area)
##   blocked all EDGE, or one kind of grass / BEYOND outside the lab area (past the lab walls: never reached)
##   other cells (rock face, tunnel, mixed) keep the painted ground.
## Round 2 environment hand-off (ArtManifest.is_env()):
##   ground: one of the 10 grass-edge-v2 variants, chosen from the cell's coordinates (stable between runs) out of
##     a list for its surroundings (open meadow, worn beside paths, shaded beside the forest and the edge), never
##     the same picture as the cell to its left or above.
##   paths: a meadow cell with >= PATH_TILES path tiles gets the path mask (path-<nesw>) naming the sides that join
##     another path, the yard, or a cell holding tunnel or path tiles.
##   yard: "round" (default) the 6 workshop-specific cells at the composite's place round the workshop (round
##     apron and the curved west approach); "square" a 4x3 generic yard (yard-fill, yard-<side> edges and corners).
##   shadows: the workshop (shadow-build), each tree its species' cast shadow, rocks and veins shadow-small.
##   decoration (see _decorate): understory and edge forest, from the cell's coordinates, kept off the yard, the
##     paths, the veins' reach and the existing scenery. Work props beside the workshop as in the composite.
## Round 1 hand-off: grass / dirt (round the workshop) and path cells, as on the first lab (622e8ac).
## Draw order (hand-off): ground, path, ground shadow and low plants (this node, under the map); trunks, bushes and
## work props in ground order with the player (world_objects.lab_standing); canopies over all (lab_canopy.gd).

const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const WorldTerrain := preload("res://scripts/world/world_terrain.gd")
const Sprites := preload("res://scripts/world/world_sprites.gd")
const Layout := preload("res://scripts/village_layout.gd")
const YARD := 1.2
const PATH_TILES := 5
const LINKS := {"n": Vector2i(0, -1), "e": Vector2i(1, 0), "s": Vector2i(0, 1), "w": Vector2i(-1, 0)}
## Cells past the lab walls that are dressed too (the camera sees about 4 units past the player).
const DECOR_BORDER := 4
## Ground variant lists by surroundings (repeats weight a picture).
const OPEN := ["grass-base", "grass-light", "grass-open", "grass-base", "grass-light", "moss-patch", "grass-open", "earth-peek"]
const WORN := ["grass-open", "earth-peek", "earth-worn", "grass-light", "grass-base"]
const SHADED := ["grass-shade", "moss-damp", "litter-edge", "moss-patch", "litter-pocket", "grass-shade", "grass-base"]
const FLOOR := ["litter-pocket", "moss-damp", "grass-shade", "litter-edge", "moss-patch", "grass-shade"]
## Tree species for the edge forest (conifers first, as in the composite) and for each painted tree kind.
const EDGE_TREES := ["spruce", "fir", "pine", "spruce", "oak", "fir", "hornbeam", "spruce", "birch", "pine"]
const KIND_TREES := {"bigTree": ["spruce", "fir", "pine", "oak", "spruce", "hornbeam"], "sparseTree": ["birch", "pine", "birch", "hornbeam"]}
const ROCKS := ["moss-slate", "split-granite", "lichen-slab", "rounded-rock", "shale-pair", "stone-rubble"]
const GRASS_TUFTS := ["sedge", "dry-grass", "woodland-bloom", "sedge"]
## Nothing standing within this many units of a vein (its reach and its look stay clear); low plants a bit closer.
const VEIN_CLEAR := 0.9
const VEIN_CLEAR_LOW := 0.6
## Work props beside the workshop: ground point relative to the workshop's position (logical px), from the
## composite (crate behind the left wall corner, bench front-left, timber to the right).
const WORK_PROPS := [["ore-crate", Vector2(-37, -5)], ["workbench", Vector2(-33, 18)], ["timber", Vector2(39, 9)]]

var map: Node2D
var area: Rect2
## "round" | "square" (gfx_lab.gd yard option)
var yard_mode := "round"
## LANDSCAPE LAB: the grove node (lab_grove.gd) whose trees (plan B) are drawn here; null or no trees in plan A.
var grove: Node2D
## Vector2i cell -> number of grove trees standing in it
var _grove_cells := {}
## Vector2i cell -> "meadow" | "forest" | "blocked"
var kinds := {}
## Vector2i cell -> terrain id drawn as the cell's ground; overlays: Vector2i -> terrain id (path / yard masks)
var cells := {}
var overlays := {}
## [terrain id, top-left world px] of the workshop's own cells (round yard)
var scene_cells: Array = []
var yard_cells := {}
var path_cells := {}
var _path_count := {}
var _has_track := {}
## [layer, ground point (world px)]
var shadows: Array = []
## Flat plants: [layer, ground point]
var low: Array = []
## Standing decoration in ground order: {id, layer, at, foot, rect}
var standing: Array = []
## Decoration trees for the canopy layer: {species, at}
var trees: Array = []
## Every canopy (scenery trees by species and decoration trees), worked out once: [layer, rect (world px)].
var canopies: Array = []
var _occupied: Array = []


func _ready() -> void:
	build()
	_build_chunks()


## Works out every cell, mask, shadow and decoration (no drawing; tests call it on a second node to check the
## layout is the same every time).
func build() -> void:
	clear_variants()
	_classify()
	_track_shapes()
	if ArtManifest.is_env():
		_yard()
		_count_grove()
		_ground_variants()
		_paths()
		_shadows_env()
		_decorate()
		_canopies()
	else:
		_paths_round_one()
		_shadows_round_one()


# --- cells -------------------------------------------------------------------------------------------------------

func _classify() -> void:
	var unit: float = map.UNIT
	var per := int(WorldTerrain.TILES_PER_UNIT)
	var border := DECOR_BORDER if ArtManifest.is_env() else 0
	var inner := Rect2i(Vector2i((area.position / unit).floor()), Vector2i((area.size / unit).ceil()))
	var first := inner.position - Vector2i.ONE * border
	var last := inner.end + Vector2i.ONE * border
	for cy in range(first.y, last.y):
		for cx in range(first.x, last.x):
			var counts := {}
			for ty in per:
				for tx in per:
					var t: int = map.state.tile_type(cx * per + tx, cy * per + ty)
					counts[t] = int(counts.get(t, 0)) + 1
			var c := Vector2i(cx, cy)
			var path := int(counts.get(WorldTerrain.Tile.PATH, 0))
			var grass := int(counts.get(WorldTerrain.Tile.GRASS, 0))
			_path_count[c] = path
			_has_track[c] = path > 0 or counts.has(WorldTerrain.Tile.TUNNEL)
			var inside := inner.has_point(c)
			if inside and path + grass == per * per:
				kinds[c] = "meadow"
			elif not ArtManifest.is_env():
				continue
			elif inside and int(counts.get(WorldTerrain.Tile.BEYOND, 0)) == per * per:
				kinds[c] = "forest"
			elif int(counts.get(WorldTerrain.Tile.EDGE, 0)) == per * per or (not inside and counts.size() == 1
					and (grass == per * per or counts.has(WorldTerrain.Tile.BEYOND))):
				kinds[c] = "blocked"
	if not ArtManifest.is_env():
		var base := Vector2(map.state.base)
		for c: Vector2i in kinds:
			var centre := Vector2(c) + Vector2(0.5, 0.5)
			if centre.distance_to(base) <= YARD or _in_plaza(centre):
				cells[c] = "dirt"
			else:
				cells[c] = "path" if int(_path_count[c]) >= PATH_TILES or _on_road(centre) else "grass"


## The workshop's yard: the 6 specific cells (round) or a 4x3 generic yard (square). Their cells count as yard
## for the path masks and keep decoration off.
func _yard() -> void:
	var base_px: Vector2 = map.to_px(Vector2(map.state.base))
	var unit: float = map.UNIT
	if yard_mode == "square":
		var base := Vector2i(Vector2(map.state.base).floor())
		var rect := Rect2i(base + Vector2i(-2, -1), Vector2i(4, 3))
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				var side := ""
				side += "n" if y == rect.position.y else ""
				side += "s" if y == rect.end.y - 1 else ""
				side += "w" if x == rect.position.x else ""
				side += "e" if x == rect.end.x - 1 else ""
				var id: String = {"n": "yard-n", "s": "yard-s", "w": "yard-w", "e": "yard-e", "nw": "yard-nw",
					"ne": "yard-ne", "sw": "yard-sw", "se": "yard-es"}.get(side, "yard-fill")
				yard_cells[Vector2i(x, y)] = id
				overlays[Vector2i(x, y)] = id
		return
	for entry: Array in ArtManifest.env_scene_cells():
		var top_left: Vector2 = base_px + (entry[1] as Vector2)
		scene_cells.append([entry[0], top_left])
		yard_cells[Vector2i((top_left / unit + Vector2(0.5, 0.5)).floor())] = entry[0]


func _ground_variants() -> void:
	var ordered: Array = kinds.keys()
	ordered.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var near_path := {}
	for c: Vector2i in kinds:
		if int(_path_count.get(c, 0)) >= PATH_TILES or yard_cells.has(c):
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					near_path[c + Vector2i(dx, dy)] = true
	for c: Vector2i in ordered:
		var list: Array = OPEN
		var under := _grove_near(c)
		if kinds[c] == "forest" or kinds[c] == "blocked" or under >= 3:
			list = FLOOR
		elif under > 0 or _shaded(c):
			list = SHADED
		elif near_path.has(c):
			list = WORN
		var i := hash_at(Vector2(c), 1) % list.size()
		cells[c] = list[i]
		for step in list.size():
			var id: String = list[(i + step) % list.size()]
			if cells.get(c + Vector2i(-1, 0), "") != id and cells.get(c + Vector2i(0, -1), "") != id:
				cells[c] = id
				break


## A meadow cell next to the forest, the edge, the rock face or the lab's border.
func _shaded(c: Vector2i) -> bool:
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if kinds.get(c + Vector2i(dx, dy), "") != "meadow":
				return true
	return false


func _paths() -> void:
	for c: Vector2i in kinds:
		if kinds[c] == "meadow" and int(_path_count.get(c, 0)) >= PATH_TILES and not yard_cells.has(c):
			path_cells[c] = true
	for c: Vector2i in path_cells:
		var name := "path-"
		for side: String in ArtManifest.PATH_LINKS:
			var n: Vector2i = c + LINKS[side]
			if path_cells.has(n) or yard_cells.has(n) or (not kinds.has(n) and _has_track.get(n, false)):
				name += side
		overlays[c] = name if ArtManifest.terrain(name) != null else "path-ew"


# --- decoration --------------------------------------------------------------------------------------------------

## A stable number from a position (the same layout every run and on every machine).
static func hash_at(at: Vector2, salt: int) -> int:
	var h := int(roundf(at.x * 100.0)) * 73856093 ^ int(roundf(at.y * 100.0)) * 19349663 ^ salt * 83492791
	h = (h ^ (h >> 13)) * 1274126177
	return posmod(h ^ (h >> 16), 1 << 30)

static func unit_hash(at: Vector2, salt: int) -> float:
	return float(hash_at(at, salt)) / float(1 << 30)


## The picture for a placed scenery prop (Sprites.lab_variant): tree species trunk, rock variant, grass tuft.
## Drawn every frame, so each position's choice is kept (cleared with the manifest's next load via clear_variants).
static var _variants := {}

static func clear_variants() -> void:
	_variants.clear()

static func variant(p: Dictionary) -> Dictionary:
	var at := Vector2(float(p.x), float(p.y))
	var kept: Variant = _variants.get(at)
	if kept != null:
		return kept
	var found := _variant(p, at)
	_variants[at] = found
	return found

static func _variant(p: Dictionary, at: Vector2) -> Dictionary:
	var kind := str(p.kind)
	var id := ""
	if KIND_TREES.has(kind):
		id = species(p) + "-trunk"
	elif kind == "rock":
		id = ROCKS[hash_at(at, 3) % ROCKS.size()]
	elif kind == "grass":
		id = GRASS_TUFTS[hash_at(at, 4) % GRASS_TUFTS.size()]
	return ArtManifest.layer(id) if not id.is_empty() else {}

static func species(p: Dictionary) -> String:
	var list: Array = KIND_TREES.get(str(p.kind), EDGE_TREES)
	return list[hash_at(Vector2(float(p.x), float(p.y)), 2) % list.size()]


func _shadows_env() -> void:
	var unit: float = map.UNIT
	var build := ArtManifest.layer("shadow-build")
	var small := ArtManifest.layer("shadow-small")
	if not build.is_empty():
		shadows.append([build, map.to_px(Vector2(map.state.base)) + Vector2(0, Sprites.ANCHOR.base)])
		var parts := _village_parts()
		if not ArtManifest.sprite("house").is_empty() and not parts.is_empty():
			shadows.append([build, Vector2(parts.house.x, parts.house.y) * unit + Vector2(0, -6)])
	var view := area.grow(DECOR_BORDER * unit)
	for p: Dictionary in map._scenery():
		var at := Vector2(float(p.x), float(p.y)) * unit
		if not view.has_point(at):
			continue
		_occupied.append(at)
		var kind := str(p.kind)
		if KIND_TREES.has(kind):
			var cast := ArtManifest.layer(species(p) + "-cast-shadow")
			if not cast.is_empty():
				shadows.append([cast, at + Vector2(0, Sprites.ANCHOR.prop)])
		elif kind == "rock" and not small.is_empty():
			shadows.append([small, at + Vector2(0, Sprites.ANCHOR.prop)])
	for m: Dictionary in map.state.mines:
		var at := Vector2(float(m.x), float(m.y)) * unit
		if view.has_point(at):
			_occupied.append(at)
			if not small.is_empty():
				shadows.append([small, at + Vector2(0, Sprites.ANCHOR.ore)])


## Places the understory and the edge forest. Per cell, from its coordinates:
##   blocked (past the walls / the map edge) within DECOR_BORDER cells of a walkable cell: 1-2 trees of
##     EDGE_TREES with their cast shadows, and under them hazel, fern, fallen logs, roots, rocks. Trees and logs
##     only stand where nobody walks (walking through a trunk would show they do not collide).
##   forest floor: ferns, hazel, creeping leaves, roots, flat rocks between the existing trees.
##   meadow: up to 2 tufts (sedge, bloom, dry grass, creeping leaves) everywhere, now and then a fern, hazel or
##     flat stones away from the yard and the paths; up to 3 on shaded cells; creeping leaves along path sides. Nothing on the yard, the paths, within VEIN_CLEAR of a vein or near a prop.
## Then the work props beside the workshop.
func _decorate() -> void:
	var unit: float = map.UNIT
	var veins: Array = []
	for m: Dictionary in map.state.mines:
		veins.append(Vector2(float(m.x), float(m.y)) * unit)
	var base_px: Vector2 = map.to_px(Vector2(map.state.base))
	for w: Array in WORK_PROPS:
		_place(str(w[0]), base_px + (w[1] as Vector2))
	_slice_props(veins)
	_groves(veins)
	_yard_edges(veins)
	var near_walk := {}
	for c: Vector2i in kinds:
		if kinds[c] != "blocked":
			for dy in range(-DECOR_BORDER, DECOR_BORDER + 1):
				for dx in range(-DECOR_BORDER, DECOR_BORDER + 1):
					near_walk[c + Vector2i(dx, dy)] = true
	var ordered: Array = kinds.keys()
	ordered.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for c: Vector2i in ordered:
		var corner := Vector2(c) * unit
		var kind: String = kinds[c]
		if yard_cells.has(c):
			continue
		if path_cells.has(c):
			_path_sides(c, corner, veins)
			continue
		if kind == "blocked":
			if not near_walk.has(c):
				continue
			var trees_here := 1 + (1 if unit_hash(Vector2(c), 11) < 0.45 else 0)
			for i in trees_here:
				var at := corner + Vector2(0.2 + 0.6 * unit_hash(Vector2(c), 20 + i), 0.25 + 0.6 * unit_hash(Vector2(c), 30 + i)) * unit
				if _clear(at, veins, VEIN_CLEAR + 0.3, 20.0):
					_tree(at, EDGE_TREES[hash_at(at / unit, 2) % EDGE_TREES.size()])
			_scatter(c, corner, veins, ["hazel", "fern", "fern", "exposed-roots", "fallen-log", "moss-slate", "sedge", "creeping-leaves"], 2, 40)
		elif kind == "forest":
			_scatter(c, corner, veins, ["fern", "creeping-leaves", "exposed-roots", "sedge", "lichen-slab", "woodland-bloom", "hazel"], 3, 50)
		elif _shaded(c):
			_scatter(c, corner, veins, ["fern", "sedge", "hazel", "woodland-bloom", "creeping-leaves", "dry-grass", "fern", "sedge"], 3, 60)
		else:
			_scatter(c, corner, veins, ["sedge", "woodland-bloom", "dry-grass", "sedge", "creeping-leaves"], 2, 70)
			if unit_hash(Vector2(c), 80) < 0.3 and not _near_yard_or_path(c, 1):
				_scatter(c, corner, veins, ["fern", "hazel", "shale-pair", "stone-rubble", "fern"], 1, 85)


# --- LANDSCAPE LAB: plan B groves ------------------------------------------------------------------------------

func _grove_trees() -> Array:
	return grove.trees if grove != null and is_instance_valid(grove) else []


func _count_grove() -> void:
	for t: Dictionary in _grove_trees():
		var c := Vector2i((Vector2(t.x, t.y)).floor())
		_grove_cells[c] = int(_grove_cells.get(c, 0)) + 1


## Grove trees in a cell and the 8 round it, the cell's own counted twice (ground shade under and beside groves).
func _grove_near(c: Vector2i) -> int:
	var n := int(_grove_cells.get(c, 0))
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			n += int(_grove_cells.get(c + Vector2i(dx, dy), 0)) if (dx != 0 or dy != 0) and int(_grove_cells.get(c + Vector2i(dx, dy), 0)) >= 2 else 0
	return n


## Each grove tree: trunk (ground order), cast shadow and canopy, then low growth round its foot (ferns, sedge,
## creeping leaves, now and then hazel), kept off the paths and the yard, so a grove reads as one stand with a soft
## edge rather than single trees on the lawn.
func _groves(veins: Array) -> void:
	var unit: float = map.UNIT
	var trunks: Array = []
	for t: Dictionary in _grove_trees():
		var at := Vector2(t.x, t.y) * unit
		_tree(at, str(t.species))
		trunks.append(at)
	var under := ["fern", "sedge", "creeping-leaves", "fern", "woodland-bloom", "hazel", "sedge", "dry-grass"]
	for at: Vector2 in trunks:
		var n := 1 + int(unit_hash(at / unit, 140) * 2.5)
		for i in n:
			var angle := unit_hash(at / unit, 141 + i) * TAU
			var dist := (0.28 + 0.3 * unit_hash(at / unit, 151 + i)) * unit
			var spot := at + Vector2(cos(angle), sin(angle) * 0.6) * dist
			var id: String = under[hash_at(at / unit, 161 + i) % under.size()]
			var layer := ArtManifest.layer(id)
			if layer.is_empty():
				continue
			var low_kind := str(layer.layer) == "low-ground-overlay"
			if not _clear(spot, veins, VEIN_CLEAR_LOW if low_kind else VEIN_CLEAR, 12.0 if low_kind else 18.0):
				continue
			if _in_yard_or_path(spot, 10.0) or not _on_meadow(spot):
				continue
			_place(id, spot)


## A soft edge round the yard: low tufts and creeping leaves just outside the yard cells, on meadow cells only.
func _yard_edges(veins: Array) -> void:
	var unit: float = map.UNIT
	var low_plants := ["sedge", "creeping-leaves", "dry-grass", "woodland-bloom"]
	var ordered: Array = yard_cells.keys()
	ordered.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for c: Vector2i in ordered:
		for side: String in ["n", "e", "s", "w"]:
			var n: Vector2i = c + LINKS[side]
			if yard_cells.has(n) or path_cells.has(n) or kinds.get(n, "") != "meadow":
				continue
			var count := 1 + int(unit_hash(Vector2(n), 170 + side.unicode_at(0)) * 2.0)
			for i in count:
				var along := 0.15 + 0.7 * unit_hash(Vector2(n), 180 + i + side.unicode_at(0))
				var off := Vector2(LINKS[side]) * (0.12 + 0.1 * unit_hash(Vector2(n), 190 + i))
				var edge_mid := (Vector2(c) + Vector2(0.5, 0.5) + Vector2(LINKS[side]) * 0.5)
				var tangent := Vector2(absf(LINKS[side].y), absf(LINKS[side].x))
				var spot := (edge_mid + off + tangent * (along - 0.5)) * unit
				var id: String = low_plants[hash_at(Vector2(n), 200 + i + side.unicode_at(0)) % low_plants.size()]
				if _clear(spot, veins, VEIN_CLEAR_LOW, 12.0) and not _in_yard_or_path(spot, 2.0):
					_place(id, spot)


func _on_meadow(at: Vector2) -> bool:
	return kinds.get(Vector2i((at / map.UNIT).floor()), "") == "meadow"


func _canopies() -> void:
	var unit: float = map.UNIT
	var view := area.grow(DECOR_BORDER * unit)
	var list: Array = []
	for p: Dictionary in map._scenery():
		if KIND_TREES.has(str(p.kind)) and view.has_point(Vector2(float(p.x), float(p.y)) * unit):
			list.append({"species": species(p), "at": Vector2(float(p.x), float(p.y)) * unit})
	for t: Dictionary in list + trees:
		var layer := ArtManifest.layer(str(t.species) + "-canopy")
		if not layer.is_empty():
			var foot: Vector2 = (t.at as Vector2) + (layer.offset as Vector2)
			canopies.append([layer, Rect2(foot - (layer.pivot as Vector2), layer.size)])


func _tree(at: Vector2, kind: String) -> void:
	var trunk := ArtManifest.layer(kind + "-trunk")
	if trunk.is_empty():
		return
	_place(kind + "-trunk", at)
	trees.append({"species": kind, "at": at})
	var cast := ArtManifest.layer(kind + "-cast-shadow")
	if not cast.is_empty():
		shadows.append([cast, at + (trunk.offset as Vector2)])


## Up to `count` pictures from `list` in a cell, each kept clear of veins, props and each other.
func _scatter(c: Vector2i, corner: Vector2, veins: Array, list: Array, count: int, salt: int) -> void:
	var unit: float = map.UNIT
	var n := int(floor(unit_hash(Vector2(c), salt) * (count + 1)))
	for i in n:
		var id: String = list[hash_at(Vector2(c), salt + 1 + i) % list.size()]
		var at := corner + Vector2(0.15 + 0.7 * unit_hash(Vector2(c), salt + 10 + i), 0.2 + 0.7 * unit_hash(Vector2(c), salt + 20 + i)) * unit
		var layer := ArtManifest.layer(id)
		if layer.is_empty():
			continue
		var low_kind := str(layer.layer) == "low-ground-overlay"
		if not _clear(at, veins, VEIN_CLEAR_LOW if low_kind else VEIN_CLEAR, 14.0 if low_kind else 20.0):
			continue
		if kinds.get(c) != "blocked" and _in_yard_or_path(at, 10.0):
			continue
		_place(id, at)


## Creeping leaves along a path cell's grass side (off the path band itself).
func _path_sides(c: Vector2i, corner: Vector2, veins: Array) -> void:
	var unit: float = map.UNIT
	if unit_hash(Vector2(c), 90) > 0.6:
		return
	var name: String = overlays.get(c, "")
	var y := 0.9 if name.contains("n") else 0.12
	var at := corner + Vector2(0.25 + 0.5 * unit_hash(Vector2(c), 91), y) * unit
	if _clear(at, veins, VEIN_CLEAR_LOW, 14.0):
		_place("creeping-leaves", at)


func _clear(at: Vector2, veins: Array, vein_clear: float, gap: float) -> bool:
	var unit: float = map.UNIT
	if on_track(at):
		return false
	for v: Vector2 in veins:
		if at.distance_to(v) < vein_clear * unit:
			return false
	for o: Vector2 in _occupied:
		if at.distance_to(o) < gap:
			return false
	return true


## Whether a yard or path cell is within `r` cells.
func _near_yard_or_path(c: Vector2i, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if yard_cells.has(c + Vector2i(dx, dy)) or path_cells.has(c + Vector2i(dx, dy)):
				return true
	return false


func _in_yard_or_path(at: Vector2, margin: float) -> bool:
	var unit: float = map.UNIT
	for c: Vector2i in yard_cells:
		if Rect2(Vector2(c) * unit, Vector2(unit, unit)).grow(margin).has_point(at):
			return true
	for c: Vector2i in path_cells:
		if Rect2(Vector2(c) * unit, Vector2(unit, unit)).grow(margin * 0.5).has_point(at):
			return true
	return false


## Adds a picture: flat plants to `low` (drawn here), the rest to `standing` (ground order with the player).
func _place(id: String, at: Vector2) -> void:
	var layer := ArtManifest.layer(id)
	if layer.is_empty():
		return
	_occupied.append(at)
	var foot := at + (layer.offset as Vector2)
	var rect := Rect2(foot - (layer.pivot as Vector2), layer.size)
	if str(layer.layer) == "low-ground-overlay":
		low.append([layer, foot])
	else:
		standing.append({"id": id, "layer": layer, "at": at, "foot": foot.y, "rect": rect})


## Standing decoration in view, for world_objects' ground order: {foot, draw(canvas), kind, id}.
func standing_in(view: Rect2) -> Array:
	var out: Array = []
	for s: Dictionary in standing:
		if view.intersects(s.rect):
			out.append({"foot": s.foot, "draw": _draw_standing.bind(s), "kind": "decor", "id": s.id})
	return out


func _draw_standing(canvas: CanvasItem, s: Dictionary) -> void:
	canvas.draw_texture_rect((s.layer as Dictionary).texture, s.rect, false)


# --- round 1 (622e8ac) ----------------------------------------------------------------------------------------------

func _paths_round_one() -> void:
	for c: Vector2i in cells:
		if cells[c] != "path":
			continue
		var name := "path-"
		for side: String in ArtManifest.PATH_LINKS:
			if cells.get(c + LINKS[side], "") in ["path", "dirt"]:
				name += side
		overlays[c] = name if ArtManifest.terrain(name) != null else "path-ew"
	for c: Vector2i in cells:
		cells[c] = "dirt" if cells[c] == "dirt" else "grass"


func _shadows_round_one() -> void:
	var unit: float = map.UNIT
	var wide := ArtManifest.layer("shadow-wide")
	var small := ArtManifest.layer("shadow-small")
	if not wide.is_empty():
		shadows.append([wide, map.to_px(Vector2(map.state.base)) + Vector2(0, Sprites.ANCHOR.base)])
	if small.is_empty():
		return
	for p: Dictionary in map._scenery():
		var at := Vector2(float(p.x), float(p.y)) * unit
		if area.has_point(at) and str(p.kind) in ["bigTree", "sparseTree", "rock"]:
			shadows.append([small, at + Vector2(0, Sprites.ANCHOR.prop)])


func _village_parts() -> Dictionary:
	var village: Variant = _village_now()
	if not village is Dictionary or not village.get("district") is Dictionary:
		return {}
	return Layout.district_parts(village.district)


## The village, and in the slice also the one the economy is about to choose (lab_grove.gd _village), so the first
## picture after a load already has it.
func _village_now() -> Dictionary:
	if ArtManifest.has_slice() and is_instance_valid(grove):
		return grove._village()
	var village: Variant = map.objects.economy.state.village if map.objects.economy != null else {}
	return village if village is Dictionary else {}


## START VILLAGE SLICE: the game's own roads and plaza (VillageLayout.roads, where the game draws them without the
## lab) as dirt with a soft edge. Pictures only, at the game's width. [outline px, alpha, [polygons]] from wide to narrow.
var tracks: Array = []
const TRACK_EDGE := [[7.0, 0.22], [4.0, 0.4], [1.5, 0.7], [0.0, 1.0]]

func _track_shapes() -> void:
	tracks = []
	var parts := _village_parts()
	if not ArtManifest.has_slice() or parts.is_empty():
		return
	var unit: float = map.UNIT
	var half: float = float(Layout.V().DISTRICT.ROAD_HALF) * unit
	for edge: Array in TRACK_EDGE:
		var shapes: Array = []
		var disc := PackedVector2Array()
		for i in 48:
			# a worn rim rather than a drawn circle
			var r: float = float(parts.plaza.r) * unit + float(edge[0]) - 3.0 * unit_hash(Vector2(i, 7), 91)
			disc.append(Vector2(parts.plaza.x, parts.plaza.y) * unit + Vector2.from_angle(TAU * i / 48.0) * r)
		shapes.append(disc)
		for road: Dictionary in Layout.roads(map.state, _village_now()):
			var line := PackedVector2Array()
			for p: Dictionary in road.points:
				line.append(Vector2(p.x, p.y) * unit)
			if line.size() > 1:
				shapes.append_array(Geometry2D.offset_polyline(line, half + float(edge[0]), Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND))
		tracks.append([edge[0], edge[1], _joined(shapes)])


## Overlapping outlines made one, so a see-through edge is not darker where roads meet. Two that would enclose a
## hole stay apart.
static func _joined(shapes: Array) -> Array:
	var out: Array = []
	for shape: PackedVector2Array in shapes:
		var whole := shape
		var i := 0
		while i < out.size():
			var both := Geometry2D.merge_polygons(whole, out[i])
			if both.size() == 1:
				whole = both[0]
				out.remove_at(i)
				i = 0
			else:
				i += 1
		out.append(whole)
	return out


## Whether a place is on a road or the plaza (the slice keeps plants off them).
func on_track(at: Vector2) -> bool:
	return not tracks.is_empty() and tracks[1][2].any(func(shape: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(at, shape))


## START VILLAGE SLICE: the designer's own props, each beside its anchor, pictures only. One that would stand on a
## road, the plaza, a vein's reach or in front of a door is left out; props_skipped says why.
var props_placed: Array = []
var props_skipped := {}

func _slice_props(veins: Array) -> void:
	props_placed = []
	props_skipped = {}
	var unit: float = map.UNIT
	var parts := _village_parts()
	var doors := {"base": Vector2(map.state.base) * unit}
	var anchors := doors.duplicate()
	if not parts.is_empty():
		doors["house"] = Vector2(parts.house.x, parts.house.y) * unit
		for key: String in ["house", "plaza", "garden"]:
			anchors[key] = Vector2(parts[key].x, parts[key].y) * unit
	var sites: Dictionary = _village_now().get("sites", {})
	for key: String in ["appraiser", "museum"]:
		if sites.get(key) is Dictionary:
			doors[key] = Vector2(sites[key].x, sites[key].y) * unit
			anchors[key] = doors[key]
	for p: Dictionary in ArtManifest.slice_props():
		if not anchors.has(p.anchor):
			props_skipped[p.id] = "no %s in this world" % p.anchor
			continue
		var at: Vector2 = anchors[p.anchor] + (p.at as Vector2)
		var layer: Dictionary = p.layer
		var why := ""
		if not area.has_point(at) or on_track(at):
			why = "road or plaza" if area.has_point(at) else "outside the lab"
		for v: Vector2 in veins:
			if at.distance_to(v) < VEIN_CLEAR * unit:
				why = "vein"
		for key: String in doors:
			# the door itself and the step in front of it, half the prop's width kept clear
			var step := Rect2(doors[key] + Vector2(-12, -8), Vector2(24, 56)).grow_individual(layer.size.x / 2.0, 0, layer.size.x / 2.0, 0)
			if step.has_point(at):
				why = "door of " + key
		if not why.is_empty():
			props_skipped[p.id] = why
			continue
		_occupied.append(at)
		standing.append({"id": p.id, "layer": layer, "at": at, "foot": at.y, "rect": Rect2(at - (layer.pivot as Vector2), layer.size)})
		props_placed.append(p.id)


func _in_plaza(at: Vector2) -> bool:
	var parts := _village_parts()
	if parts.is_empty():
		return false
	return at.distance_to(Vector2(parts.plaza.x, parts.plaza.y)) <= float(parts.plaza.r)

func _on_road(at: Vector2) -> bool:
	if _village_parts().is_empty():
		return false
	var half: float = Layout.V().DISTRICT.ROAD_HALF
	for road: Dictionary in map.objects._roads():
		var pts: Array = road.points
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].y)
			var b := Vector2(pts[i + 1].x, pts[i + 1].y)
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b)) <= half + 0.2:
				return true
	return false


# --- drawing -------------------------------------------------------------------------------------------------------

## The pictures are drawn by child nodes, CHUNK cells square each, so what is out of view is skipped: first every
## chunk's ground and path / yard masks, then the workshop's own cells, then every chunk's shadows and low plants
## (a shadow crossing into the next chunk is never covered by that chunk's ground).
const CHUNK := 8

func _build_chunks() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var unit: float = map.UNIT
	var ground := {}
	var upper := {}
	for c: Vector2i in cells:
		_bucket(ground, Vector2(c) * unit).append([ArtManifest.terrain(cells[c]), Rect2(Vector2(c) * unit, Vector2(unit, unit))])
	for c: Vector2i in overlays:
		_bucket(ground, Vector2(c) * unit).append([ArtManifest.terrain(overlays[c]), Rect2(Vector2(c) * unit, Vector2(unit, unit))])
	var scene: Array = []
	for s: Array in scene_cells:
		scene.append([ArtManifest.terrain(s[0]), Rect2(s[1], Vector2(unit, unit))])
	for s: Array in shadows + low:
		var layer: Dictionary = s[0]
		_bucket(upper, s[1]).append([layer.texture, Rect2((s[1] as Vector2) - (layer.pivot as Vector2), layer.size)])
	for lists: Array in [ground.values(), [scene], upper.values()]:
		for list: Array in lists:
			if list.is_empty():
				continue
			# Same picture together: fewer texture switches.
			list.sort_custom(func(a: Array, b: Array) -> bool: return a[0].get_instance_id() < b[0].get_instance_id())
			var node := Node2D.new()
			node.draw.connect(_draw_list.bind(node, list))
			add_child(node)
	_add_tracks(ground.size())

## The roads go over the ground cells and under the workshop's own cells, shadows and plants.
func _add_tracks(index: int) -> void:
	var dirt := ArtManifest.terrain("yard-fill")
	if tracks.is_empty() or dirt == null:
		return
	for t: Array in tracks:
		var band := Node2D.new()
		band.modulate.a = t[1]
		for shape: PackedVector2Array in t[2]:
			var piece := Polygon2D.new()
			piece.polygon = shape
			piece.texture = dirt
			piece.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			piece.texture_scale = Vector2(dirt.get_size()) / float(map.UNIT)
			band.add_child(piece)
		add_child(band)
		move_child(band, index)
		index += 1


func _bucket(buckets: Dictionary, at: Vector2) -> Array:
	var key := Vector2i((at / (map.UNIT * CHUNK)).floor())
	if not buckets.has(key):
		buckets[key] = []
	return buckets[key]

func _draw_list(node: Node2D, list: Array) -> void:
	for item: Array in list:
		if item[0] != null:
			node.draw_texture_rect(item[0], item[1], false)


## Counts for the lab report and tests.
func summary() -> Dictionary:
	var by_kind := {}
	for c: Vector2i in cells:
		by_kind[cells[c]] = int(by_kind.get(cells[c], 0)) + 1
	var places := {}
	for c: Vector2i in kinds:
		places[kinds[c]] = int(places.get(kinds[c], 0)) + 1
	return {"cells": by_kind, "places": places, "overlays": overlays.size(), "scene_cells": scene_cells.size(),
		"yard": yard_mode if ArtManifest.is_env() else "dirt", "shadows": shadows.size(), "low": low.size(),
		"standing": standing.size(), "trees": trees.size(), "grove_trees": _grove_trees().size(),
		"tracks": tracks[0][2].size() if not tracks.is_empty() else 0, "props": props_placed, "props_skipped": props_skipped}

extends Node2D
## LANDSCAPE LAB (branch claude/landscape-lab): plan B of docs/art/landscape-review.md, in the graphics lab only.
## Groves of trees with a small trunk-base collision on the meadow round the workshop, outside the protected
## zones, worked out from the world as it is (nothing saved). Plan A ("land=A") places none: the meadow keeps no
## colliding tree, as in the game. Never active outside the lab ("?lab=1" / "--gfx-lab"): the game's own
## obstacles, saves, coordinates, generator and chunk edits are never touched.
##
## The rules (plan(), a pure function of the world, so the same world always gives the same trees):
##   candidates  a 0.5-unit lattice, jittered by a hash of the point, on GRASS tiles of the open meadow (east of
##               the rock face) inside the legacy bounds (|x|, |y| <= 10). The same in the 1024 world, whose centre
##               is the legacy map; its generated chunks and the east connector are left alone.
##   groves      a coarse field (GROVE_CELL units, hashed with the world's layout seed): only cells above the
##               density's threshold hold trees, and a strip AISLE wide along every field line stays open, so
##               groves stand apart with walkable aisles between them.
##   spacing     trunks at least SPACING apart (the player's foot is 0.18 x 0.12; a trunk box 0.14 x 0.12).
##   protected   workshop BASE_CLEAR; every vein, found or hidden, and every survey seed cell (future veins)
##               VEIN_CLEAR; facility sites, plaza, house, garden, roads; craft huts; torches; the tunnel mouth
##               and its approach; the 1024 connector; the player's standing point when the trees are laid.
##   reach       a 0.1-unit flood fill from the workshop door with the game's own obstacles, then with the trees:
##               every door, vein front, hut, plaza and survey cell reachable before must stay reachable, and no
##               ground reachable before may be cut off. If the whole set fails, groves are added one at a time
##               and a grove that cuts something off is left out; if that still fails, plan B turns itself off.
## Changes while playing (a survey adds veins, a hut is built, a torch is set down, the village grows): the plan is
## worked out again and only trees missing from the new plan are taken away; no tree ever appears while playing,
## and nothing depends on where the player walks. Switching A -> B (F10) leaves out any tree on the player.

const WorldTerrain := preload("res://scripts/world/world_terrain.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const WorldGen := preload("res://scripts/world/world_gen.gd")
const Layout := preload("res://scripts/village_layout.gd")
const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const Sprites := preload("res://scripts/world/world_sprites.gd")

const DENSITIES := ["low", "mid", "high"]
## [field threshold, chance per lattice point]
const DENSITY := {"low": [0.6, 0.45], "mid": [0.45, 0.55], "high": [0.32, 0.7]}
const STEP := 0.5
const JITTER := 0.3
const GROVE_CELL := 2.5
const AISLE := 0.3
const SPACING := 0.6
const BOUND := 10.0
const BASE_CLEAR := 4.5
const VEIN_CLEAR := 1.4
const SITE_CLEAR := 1.6
const PLAZA_MARGIN := 1.0
const HOUSE_CLEAR := 1.3
const GARDEN_MARGIN := 0.8
const ROAD_CLEAR := 0.8
const HUT_CLEAR := 1.0
const TORCH_CLEAR := 0.6
const PLAYER_CLEAR := 0.6
## Trunk box: the game's bigTree scenery box (units, from the tree's point).
const BOX := {"minX": -0.07, "maxX": 0.07, "minY": -0.1, "maxY": 0.02}
const GRID := 0.1
## Grove tree species: broadleaves on the outside of a grove, conifers inside.
const OUTER := ["oak", "birch", "hornbeam", "oak", "birch"]
const INNER := ["spruce", "pine", "fir", "spruce", "oak"]

var map: Node2D
## "A" | "B"
var mode := "B"
var density := "mid"
## Trees now standing: [{x, y, species}] (units).
var trees: Array = []
## The last plan's report: {status, candidates, kept, removed: {reason: n}, reach, ms}
var last := {}
var _signature := ""
var _poll := 0.0
var _bodies: StaticBody2D


func _ready() -> void:
	name = "LabGrove"
	_bodies = StaticBody2D.new()
	_bodies.name = "GroveBodies"
	add_child(_bodies)
	relay(true)


## Lays the trees out again: on load and on A/B or density changes (`fresh`), or, while playing, keeps only the
## trees the new plan keeps.
func relay(fresh: bool) -> void:
	var world: RefCounted = map.state
	var village := _village()
	_signature = signature(world, village)
	if mode != "B":
		trees = []
		last = {"status": "A", "kept": 0}
	else:
		var player := _player_at()
		var planned := plan(world, village, density, player)
		last = planned
		if fresh:
			trees = planned.trees
		else:
			var keep := {}
			for t: Dictionary in planned.trees:
				keep[_key(t)] = true
			var still: Array = []
			for t: Dictionary in trees:
				if keep.has(_key(t)):
					still.append(t)
			last["removed_live"] = trees.size() - still.size()
			trees = still
		# Never stand a trunk on the player (a switch to B or a change while standing next to a tree).
		if player.x != INF:
			trees = trees.filter(func(t: Dictionary) -> bool: return not _foot_touches(t, player, 0.04))
		last["kept"] = trees.size()
	_rebuild_bodies()


func _process(delta: float) -> void:
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 0.5
	if mode == "B" and signature(map.state, _village()) != _signature:
		relay(false)
		var lab := preload("res://scripts/lab/gfx_lab.gd")
		lab.rebuild_art(map)


## Without the round 2 art (art=r1 / off) the trees are drawn here with the game's own bigTree picture, so a
## colliding tree is never invisible. (With it, lab_ground.gd draws trunk, shadow and canopy in ground order.)
func _draw() -> void:
	if ArtManifest.is_env():
		return
	var unit: float = map.UNIT
	for t: Dictionary in trees:
		Sprites.draw(self, Sprites.prop("bigTree"), Vector2(t.x, t.y) * unit, Sprites.ANCHOR.prop)


func _rebuild_bodies() -> void:
	for child in _bodies.get_children():
		_bodies.remove_child(child)
		child.queue_free()
	var unit: float = map.UNIT
	for t: Dictionary in trees:
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(BOX.maxX - BOX.minX, BOX.maxY - BOX.minY) * unit
		shape.shape = rect
		shape.position = (Vector2(t.x, t.y) + Vector2((BOX.minX + BOX.maxX) / 2.0, (BOX.minY + BOX.maxY) / 2.0)) * unit
		_bodies.add_child(shape)
	queue_redraw()


## The village as the plan sees it. Right after load the economy may not have chosen the sites and the plaza yet
## (workshop.gd _ensure_village runs on its next tick): the plan then uses the same choice, made on a copy
## (VillageLayout.ensure_sites is a function of the world), so no tree is laid where the village is about to
## stand and then taken away a moment later.
func _village() -> Dictionary:
	var economy: Node = map.objects.economy if map.get("objects") != null else null
	var village: Variant = economy.state.get("village", {}) if economy != null else {}
	if not village is Dictionary:
		return {}
	var sites: Dictionary = village.get("sites", {})
	if sites.get("appraiser") is Dictionary and sites.get("museum") is Dictionary and village.get("district") is Dictionary:
		return village
	var settled: Dictionary = village.duplicate(true)
	if not settled.get("sites") is Dictionary:
		settled["sites"] = {}
	Layout.ensure_sites(map.state, settled)
	return settled


func _player_at() -> Vector2:
	var player: Node2D = map.player
	return map.to_units(player.position) if is_instance_valid(player) else Vector2(INF, INF)


static func _key(t: Dictionary) -> String:
	return "%.2f,%.2f" % [t.x, t.y]


static func box_at(t: Dictionary) -> Dictionary:
	return {"kind": "grove", "id": _key(t), "minX": t.x + BOX.minX, "maxX": t.x + BOX.maxX, "minY": t.y + BOX.minY, "maxY": t.y + BOX.maxY}


static func _foot_touches(t: Dictionary, at: Vector2, margin: float) -> bool:
	var f := WorldData.player_foot()
	var b := box_at(t)
	return at.x + f.HALF_W + margin > b.minX and at.x - f.HALF_W - margin < b.maxX \
		and at.y + f.HALF_H + margin > b.minY and at.y - f.HALF_H - margin < b.maxY


## What the plan depends on: veins, huts, torches and the village (not the player's position).
static func signature(world: RefCounted, village: Dictionary) -> String:
	var mines: Array = []
	for m: Dictionary in world.mines:
		mines.append("%s@%s,%s" % [m.id, m.x, m.y])
	return JSON.stringify([world.base, world.tunnel_unlocked, mines, world.workshops, world.torches,
		village.get("sites", {}), village.get("district", null), village.get("decor", [])])


# --- the plan ------------------------------------------------------------------------------------------------------

## A stable number in [0, 1) from a point and a salt (same on every machine and every run).
static func unit_hash(x: float, y: float, salt: int) -> float:
	var h := int(roundf(x * 100.0)) * 73856093 ^ int(roundf(y * 100.0)) * 19349663 ^ salt * 83492791
	h = (h ^ (h >> 13)) * 1274126177
	return float(posmod(h ^ (h >> 16), 1 << 30)) / float(1 << 30)


static func _grass(world: RefCounted, x: float, y: float) -> bool:
	var per: float = WorldTerrain.TILES_PER_UNIT
	return world.tile_type(int(floor(x * per)), int(floor(y * per))) == WorldTerrain.Tile.GRASS


## Why a point may not hold a grove tree ("" = it may).
static func protected_by(world: RefCounted, village: Dictionary, roads: Array, x: float, y: float, player: Vector2) -> String:
	var base := Vector2(world.base)
	if Vector2(x, y).distance_to(base) <= BASE_CLEAR:
		return "workshop"
	for m: Dictionary in world.mines:
		if Vector2(x, y).distance_to(Vector2(m.x, m.y)) < VEIN_CLEAR:
			return "vein"
	for c: Vector2i in WorldGen.expansion_seed_cells(world.base):
		if Vector2(x, y).distance_to(Vector2(c)) < VEIN_CLEAR:
			return "survey"
	for w: Dictionary in world.workshops:
		if Vector2(x, y).distance_to(Vector2(w.x, w.y)) < HUT_CLEAR:
			return "hut"
	for t: Dictionary in world.torches:
		if Vector2(x, y).distance_to(Vector2(t.x, t.y)) < TORCH_CLEAR:
			return "torch"
	var sites: Dictionary = village.get("sites", {})
	for k: String in Layout.ORDER:
		if sites.get(k) is Dictionary and Vector2(x, y).distance_to(Vector2(sites[k].x, sites[k].y)) < SITE_CLEAR:
			return "site"
	if village.get("district") is Dictionary:
		var p := Layout.district_parts(village.district)
		if Vector2(x, y).distance_to(Vector2(p.plaza.x, p.plaza.y)) < float(p.plaza.r) + PLAZA_MARGIN:
			return "plaza"
		if Vector2(x, y).distance_to(Vector2(p.house.x, p.house.y)) < HOUSE_CLEAR:
			return "house"
		var g: Dictionary = p.garden
		if absf(x - g.x) < g.hw + GARDEN_MARGIN and absf(y - g.y) < g.hh + GARDEN_MARGIN:
			return "garden"
	for r: Dictionary in roads:
		if Layout.seg_poly_dist(r.points, x, y) < ROAD_CLEAR:
			return "road"
	var t := WorldTerrain.tunnel(true)
	if x <= base.x and x >= float(t.mouth_x) - 1.0 and absf(y - float(t.y)) <= float(t.half_width) + 1.2:
		return "tunnel"
	if x >= 8.5 and absf(y) <= 1.0:
		return "connector"
	if player.x != INF and Vector2(x, y).distance_to(player) < PLAYER_CLEAR:
		return "player"
	return ""


## The grove trees for a world: {status, trees: [{x, y, species}], candidates, removed: {reason: n}, reach, ms}.
static func plan(world: RefCounted, village: Dictionary, density_name: String, player := Vector2(INF, INF)) -> Dictionary:
	var started := Time.get_ticks_usec()
	var params: Array = DENSITY.get(density_name, DENSITY.mid)
	var salt := int(world.layout_seed) % 100003
	var roads: Array = Layout.roads(world, village) if village.get("district") is Dictionary else []
	var removed := {}
	var picked: Array = []
	var candidates := 0
	var steps := int(BOUND * 2.0 / STEP)
	for j in steps + 1:
		for i in steps + 1:
			var gx := -BOUND + i * STEP
			var gy := -BOUND + j * STEP
			var x := snappedf(gx + (unit_hash(gx, gy, 1) - 0.5) * JITTER, 0.01)
			var y := snappedf(gy + (unit_hash(gx, gy, 2) - 0.5) * JITTER, 0.01)
			if absf(x) > BOUND - 0.3 or absf(y) > BOUND - 0.3:
				continue
			if WorldTerrain.region_at(x, y) != "open":
				continue
			var ok := true
			for c: Vector2 in [Vector2(x, y), Vector2(x - 0.25, y - 0.25), Vector2(x + 0.25, y - 0.25), Vector2(x - 0.25, y + 0.25), Vector2(x + 0.25, y + 0.25)]:
				if not _grass(world, c.x, c.y):
					ok = false
					break
			if not ok:
				continue
			candidates += 1
			var fx := x / GROVE_CELL
			var fy := y / GROVE_CELL
			var cell := Vector2(floorf(fx), floorf(fy))
			if unit_hash(cell.x, cell.y, 9 + salt) <= float(params[0]):
				continue
			var edge := minf(minf(fx - cell.x, cell.x + 1.0 - fx), minf(fy - cell.y, cell.y + 1.0 - fy)) * GROVE_CELL
			if edge < AISLE or unit_hash(gx, gy, 6 + salt) >= float(params[1]):
				continue
			var why := protected_by(world, village, roads, x, y, player)
			if not why.is_empty():
				removed[why] = int(removed.get(why, 0)) + 1
				continue
			var crowded := false
			for t: Dictionary in picked:
				if Vector2(x, y).distance_to(Vector2(t.x, t.y)) < SPACING:
					crowded = true
					break
			if crowded:
				removed["spacing"] = int(removed.get("spacing", 0)) + 1
				continue
			var inner := edge > GROVE_CELL * 0.3
			var list: Array = INNER if inner else OUTER
			picked.append({"x": x, "y": y, "cell": cell,
				"species": list[int(unit_hash(x, y, 3) * list.size()) % list.size()]})
	var ctx := reach_context(world, village)
	var reach := reach_check(world, village, roads, picked, ctx)
	var status := "ok"
	if not reach.ok:
		# Add the groves one at a time; leave out any grove that cuts something off.
		var groups := {}
		var order: Array = []
		for t: Dictionary in picked:
			if not groups.has(t.cell):
				groups[t.cell] = []
				order.append(t.cell)
			groups[t.cell].append(t)
		var kept: Array = []
		var dropped := 0
		for cell: Vector2 in order:
			var trial: Array = kept + groups[cell]
			if reach_check(world, village, roads, trial, ctx).ok:
				kept = trial
			else:
				dropped += (groups[cell] as Array).size()
		removed["reach"] = dropped
		picked = kept
		reach = reach_check(world, village, roads, picked, ctx)
		status = "trimmed" if reach.ok else "off"
		if not reach.ok:
			picked = []
	var out: Array = []
	for t: Dictionary in picked:
		out.append({"x": t.x, "y": t.y, "species": t.species})
	return {"status": status, "density": density_name, "trees": out, "candidates": candidates, "removed": removed,
		"reach": reach, "ms": (Time.get_ticks_usec() - started) / 1000.0}


## The places that must stay reachable: the workshop door, veins (found and hidden), huts, facility and house
## doors, the plaza and the survey seed cells.
static func goals(world: RefCounted, village: Dictionary) -> Array:
	var out: Array = [{"what": "workshop", "x": float(world.base.x), "y": world.base.y + 0.05}]
	for m: Dictionary in world.mines:
		out.append({"what": "vein:" + str(m.id), "x": float(m.x), "y": float(m.y) + 0.2})
	for w: Dictionary in world.workshops:
		out.append({"what": "hut:" + str(w.id), "x": float(w.x), "y": float(w.y) + 0.05})
	for c: Vector2i in WorldGen.expansion_seed_cells(world.base):
		out.append({"what": "survey", "x": float(c.x), "y": c.y + 0.2})
	var sites: Dictionary = village.get("sites", {})
	for k: String in Layout.ORDER:
		if sites.get(k) is Dictionary:
			out.append({"what": k, "x": float(sites[k].x), "y": sites[k].y + 0.2})
	if village.get("district") is Dictionary:
		var p := Layout.district_parts(village.district)
		out.append({"what": "house", "x": float(p.house.x), "y": p.house.y + 0.2})
		out.append({"what": "plaza", "x": float(p.plaza.x), "y": float(p.plaza.y)})
	var t := WorldTerrain.tunnel(true)
	out.append({"what": "tunnel", "x": float(t.mouth_x) + 0.3, "y": float(t.y)})
	return out


## Flood fill over the legacy map (GRID units) from the workshop door, without and with the trees.
## {ok, goals, lost_goals: [what], lost_cells, before, after}
static func reach_check(world: RefCounted, village: Dictionary, _roads: Array, tree_list: Array, ctx := {}) -> Dictionary:
	if ctx.is_empty():
		ctx = reach_context(world, village)
	var nx: int = ctx.nx
	var n: int = nx * nx
	var f := WorldData.player_foot()
	var hit := PackedByteArray()
	hit.resize(n)
	for t: Dictionary in tree_list:
		for c: int in Layout._cover(box_at(t), -BOUND, -BOUND, GRID, nx, nx, f.HALF_W, f.HALF_H):
			hit[c] = 1
	var before: PackedByteArray = ctx.before
	var after := _fill(ctx.can, hit, nx, nx, -BOUND, -BOUND, GRID, ctx.start)
	var lost_goals: Array = []
	for g: Dictionary in ctx.goals:
		var c := _near_cell(before, nx, nx, -BOUND, -BOUND, GRID, g.x, g.y)
		if c >= 0 and after[c] == 0:
			lost_goals.append(g.what)
	var lost := 0
	var count_after := 0
	for c in n:
		count_after += after[c]
		if before[c] == 1 and after[c] == 0 and hit[c] == 0:
			lost += 1
	return {"ok": lost_goals.is_empty() and lost == 0, "goals": (ctx.goals as Array).size(), "lost_goals": lost_goals,
		"lost_cells": lost, "before": ctx.count_before, "after": count_after}


## The ground and the game's own obstacles on the grid, and what is reachable without any tree (worked out once
## per plan).
static func reach_context(world: RefCounted, village: Dictionary) -> Dictionary:
	var st := GRID
	var nx := int(roundf(BOUND * 2.0 / st)) + 1
	var n := nx * nx
	var f := WorldData.player_foot()
	var per: float = WorldTerrain.TILES_PER_UNIT
	# Walkable tiles once per 16-px tile, then each grid point's foot corners from them.
	var tiles := {}
	var lo := int(floor((-BOUND - 0.2) * per))
	var hi := int(ceil((BOUND + 0.2) * per))
	for ty in range(lo, hi + 1):
		for tx in range(lo, hi + 1):
			tiles[Vector2i(tx, ty)] = world.tile_type(tx, ty) in WorldTerrain.WALKABLE_TILES
	var can := PackedByteArray()
	can.resize(n)
	for j in nx:
		var y := -BOUND + j * st
		var ya := int(floor((y - f.HALF_H) * per))
		var yb := int(floor((y + f.HALF_H) * per))
		for i in nx:
			var x := -BOUND + i * st
			var xa := int(floor((x - f.HALF_W) * per))
			var xb := int(floor((x + f.HALF_W) * per))
			can[j * nx + i] = 1 if tiles.get(Vector2i(xa, ya), false) and tiles.get(Vector2i(xb, ya), false) \
				and tiles.get(Vector2i(xa, yb), false) and tiles.get(Vector2i(xb, yb), false) else 0
	for o: Dictionary in Layout.obstacles(world, village):
		for c: int in Layout._cover(o, -BOUND, -BOUND, st, nx, nx, f.HALF_W, f.HALF_H):
			can[c] = 0
	var start := Vector2(float(world.base.x), world.base.y + 0.05)
	var before := _fill(can, PackedByteArray(), nx, nx, -BOUND, -BOUND, st, start)
	var count := 0
	for c in n:
		count += before[c]
	return {"nx": nx, "can": can, "before": before, "count_before": count, "start": start, "goals": goals(world, village)}


## The reachable cell nearest a goal point (within 0.3 units), or -1 when none was reachable before.
static func _near_cell(seen: PackedByteArray, nx: int, ny: int, x0: float, y0: float, st: float, x: float, y: float) -> int:
	var ci := int(roundf((x - x0) / st))
	var cj := int(roundf((y - y0) / st))
	var best := -1
	var best_d := INF
	for dj in range(-3, 4):
		for di in range(-3, 4):
			var i := ci + di
			var j := cj + dj
			if i < 0 or j < 0 or i >= nx or j >= ny or seen[j * nx + i] == 0:
				continue
			var d := float(di * di + dj * dj)
			if d < best_d:
				best_d = d
				best = j * nx + i
	return best


static func _fill(can: PackedByteArray, blocked: PackedByteArray, nx: int, ny: int, x0: float, y0: float, st: float, start: Vector2) -> PackedByteArray:
	var n := nx * ny
	var seen := PackedByteArray()
	seen.resize(n)
	var s0 := _near_cell(can, nx, ny, x0, y0, st, start.x, start.y)
	if s0 < 0:
		return seen
	var q := PackedInt32Array([s0])
	seen[s0] = 1
	var has_blocked := blocked.size() == n
	while not q.is_empty():
		var c: int = q[q.size() - 1]
		q.resize(q.size() - 1)
		var i := c % nx
		for d: int in [c - 1 if i > 0 else -1, c + 1 if i < nx - 1 else -1, c - nx, c + nx]:
			if d < 0 or d >= n or seen[d] == 1 or can[d] == 0 or (has_blocked and blocked[d] == 1):
				continue
			seen[d] = 1
			q.append(d)
	return seen


## For the lab report.
func summary() -> Dictionary:
	return {"mode": mode, "density": density, "trees": trees.size(), "status": last.get("status", ""),
		"candidates": last.get("candidates", 0), "removed": last.get("removed", {}),
		"reach": last.get("reach", {}), "ms": last.get("ms", 0.0), "removed_live": last.get("removed_live", 0)}

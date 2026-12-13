extends Node2D
## GRAPHICS LAB ground (hand-off art only): the graphics owner's 64x64-logical world cells drawn over the painted
## 16-px ground inside the lab area, then the contact shadows. Picture only: the tiles' collision stays on the
## painted ground layer underneath, unchanged.
## Each world cell whose sixteen 16-px tiles are all grass or path gets: dirt (yard round the workshop, within
## YARD units of the base) or grass, and on grass cells that are mostly path, the path overlay whose name lists
## the sides joining another path or yard cell (path-nesw, path-ew, ...). Cells with rock, edge, tunnel or the
## far side keep the painted ground. The painted path is a thin line, so the 64-px path reads wider and blockier.
## The village roads and the plaza (world_objects.gd, painted as lines and a circle) become cells too: a cell
## whose centre is on a road is path, inside the plaza dirt; world_objects then skips painting them (lab_ground).
## Layers (hand-off coordinates.layering): ground, path-overlay, ground-shadow; then the map's y-sort and the canopy.

const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const WorldTerrain := preload("res://scripts/world/world_terrain.gd")
const Sprites := preload("res://scripts/world/world_sprites.gd")
const YARD := 1.2
## A cell is path when at least this many of its 16 tiles are path.
const PATH_TILES := 5
const Layout := preload("res://scripts/village_layout.gd")
const LINKS := {"n": Vector2i(0, -1), "e": Vector2i(1, 0), "s": Vector2i(0, 1), "w": Vector2i(-1, 0)}

var map: Node2D
var area: Rect2
## Vector2i cell -> "grass" | "dirt" | "path"
var cells := {}
var overlays := {}
var shadows: Array = []


func _ready() -> void:
	_classify()
	_shadows()


func _classify() -> void:
	var unit: float = map.UNIT
	var per := int(WorldTerrain.TILES_PER_UNIT)
	var base := Vector2(map.state.base)
	var first := Vector2i((area.position / unit).floor())
	var last := Vector2i((area.end / unit).ceil())
	for cy in range(first.y, last.y):
		for cx in range(first.x, last.x):
			var path := 0
			var open := true
			for ty in per:
				for tx in per:
					var t: int = map.state.tile_type(cx * per + tx, cy * per + ty)
					if t == WorldTerrain.Tile.PATH:
						path += 1
					elif t != WorldTerrain.Tile.GRASS:
						open = false
			if not open:
				continue
			var c := Vector2i(cx, cy)
			var centre := Vector2(c) + Vector2(0.5, 0.5)
			if centre.distance_to(base) <= YARD or _in_plaza(centre):
				cells[c] = "dirt"
			else:
				cells[c] = "path" if path >= PATH_TILES or _on_road(centre) else "grass"
	for c: Vector2i in cells:
		if cells[c] != "path":
			continue
		var name := "path-"
		for side: String in ArtManifest.PATH_LINKS:
			if cells.get(c + LINKS[side], "") in ["path", "dirt"]:
				name += side
		overlays[c] = name if ArtManifest.terrain(name) != null else "path-ew"


func _village_parts() -> Dictionary:
	var village: Variant = map.objects.economy.state.village if map.objects.economy != null else {}
	if not village is Dictionary or not village.get("district") is Dictionary:
		return {}
	return Layout.district_parts(village.district)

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

## Contact shadows under the workshop, the tree trunks and the rocks, at each picture's ground point.
func _shadows() -> void:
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


func _draw() -> void:
	var unit: float = map.UNIT
	var cell := Vector2(unit, unit)
	for c: Vector2i in cells:
		var ground := ArtManifest.terrain("dirt" if cells[c] == "dirt" else "grass")
		if ground != null:
			draw_texture_rect(ground, Rect2(Vector2(c) * unit, cell), false)
	for c: Vector2i in overlays:
		draw_texture_rect(ArtManifest.terrain(overlays[c]), Rect2(Vector2(c) * unit, cell), false)
	for s: Array in shadows:
		var layer: Dictionary = s[0]
		draw_texture_rect(layer.texture, Rect2((s[1] as Vector2) - (layer.pivot as Vector2), layer.size), false)


## Counts for the lab report and tests.
func summary() -> Dictionary:
	var kinds := {}
	for c: Vector2i in cells:
		kinds[cells[c]] = int(kinds.get(cells[c], 0)) + 1
	return {"cells": kinds, "overlays": overlays.size(), "shadows": shadows.size()}

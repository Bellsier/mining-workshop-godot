extends Node2D
## GRAPHICS LAB tree canopies (hand-off art only): the overhead layer. The trunk is drawn in ground order with the
## player (the prop:bigTree / prop:sparseTree slot, or with the round 2 environment art each tree's species trunk,
## and the edge forest's decoration trunks); the canopy shares the trunk's ground point (pivot below the picture)
## and is drawn over everything standing, above the front layer. When a canopy covers the player's picture (the
## drawn person height, gfx_lab.gd) it is drawn faint (FADE), so the player is never lost under it.
## Picture only: tree collision (the trunk's scenery box) is unchanged; decoration trees have none and stand past
## the lab walls or on the map edge, where nobody walks.

const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const Sprites := preload("res://scripts/world/world_sprites.gd")
const GfxLab := preload("res://scripts/lab/gfx_lab.gd")
const LabGround := preload("res://scripts/lab/lab_ground.gd")
const Sway := preload("res://scripts/world/world_sway.gd")
const FADE := 0.4

var map: Node2D
## The lab ground node (its decoration trees), or null.
var ground: Node2D
## Last frame's numbers: canopies drawn, canopies faded.
var drawn := 0
var faded := 0


func _process(_delta: float) -> void:
	queue_redraw()


## The player's drawn picture in world px (person height from the lab; width 0.45 of it).
func player_rect() -> Rect2:
	var player: Node2D = map.player
	if not is_instance_valid(player):
		return Rect2()
	var h := GfxLab.person_logical()
	return Rect2(player.position + Vector2(-h * 0.225, -h), Vector2(h * 0.45, h))


## The canopy picture of a tree: round 2 by species, round 1 the one tree-canopy.
static func canopy_layer(species: String) -> Dictionary:
	if ArtManifest.is_env():
		return ArtManifest.layer(species + "-canopy")
	return ArtManifest.layer("tree-canopy")


## Where a canopy is drawn (world px) for a tree at `at` (its position; the ground point is ANCHOR.prop below).
static func canopy_rect(at: Vector2, layer: Dictionary) -> Rect2:
	var foot := at + (layer.get("offset", Vector2(0, Sprites.ANCHOR.prop)) as Vector2)
	return Rect2(foot - (layer.pivot as Vector2), layer.size)


## Every canopy in view this frame: [layer, rect]. Round 2: the lab ground's list, worked out once.
func canopies(view: Rect2) -> Array:
	var out: Array = []
	if ground != null and ArtManifest.is_env():
		for c: Array in ground.canopies:
			if view.intersects(c[1]):
				out.append(c)
		return out
	for p: Dictionary in map.scenery_now:
		if not str(p.kind) in ["bigTree", "sparseTree"]:
			continue
		var layer := canopy_layer(LabGround.species(p))
		if layer.is_empty():
			continue
		var rect := canopy_rect(Vector2(float(p.x), float(p.y)) * float(map.UNIT), layer)
		if view.intersects(rect):
			out.append([layer, rect])
	if ground != null:
		for t: Dictionary in ground.trees:
			var layer := canopy_layer(str(t.species))
			if layer.is_empty():
				continue
			var rect := canopy_rect(t.at, layer)
			if view.intersects(rect):
				out.append([layer, rect])
	return out


func _draw() -> void:
	drawn = 0
	faded = 0
	var body := player_rect()
	var view := Sway.view_rect(self)
	for c: Array in canopies(view):
		var rect: Rect2 = c[1]
		var faint := rect.intersects(body)
		draw_texture_rect((c[0] as Dictionary).texture, rect, false, Color(1, 1, 1, FADE if faint else 1.0))
		drawn += 1
		faded += 1 if faint else 0

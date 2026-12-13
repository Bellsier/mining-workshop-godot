extends Node2D
## GRAPHICS LAB tree canopies (hand-off art only): the overhead layer. The trunk is the prop:bigTree /
## prop:sparseTree slot picture, drawn in ground order with the player like every tree; the canopy shares the
## trunk's ground point (pivot below the picture) and is drawn over everything standing, above the front layer.
## When the canopy covers the player's picture it is drawn faint (FADE), so the player is never lost under it.
## Picture only: tree collision (the trunk's scenery box) is unchanged.

const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const Sprites := preload("res://scripts/world/world_sprites.gd")
const GfxLab := preload("res://scripts/lab/gfx_lab.gd")
const FADE := 0.4

var map: Node2D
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


## Where a tree's canopy is drawn (world px).
static func canopy_rect(at: Vector2) -> Rect2:
	var layer := ArtManifest.layer("tree-canopy")
	var foot := at + Vector2(0, Sprites.ANCHOR.prop)
	return Rect2(foot - (layer.pivot as Vector2), layer.size)


func _draw() -> void:
	var layer := ArtManifest.layer("tree-canopy")
	drawn = 0
	faded = 0
	if layer.is_empty():
		return
	var body := player_rect()
	var view := get_viewport_transform().affine_inverse() * get_viewport_rect()
	for p: Dictionary in map.scenery_now:
		if not str(p.kind) in ["bigTree", "sparseTree"]:
			continue
		var at := Vector2(float(p.x), float(p.y)) * float(map.UNIT)
		var rect := canopy_rect(at)
		if not view.grow(64).intersects(rect):
			continue
		var faint := rect.intersects(body)
		draw_texture_rect(layer.texture, rect, false, Color(1, 1, 1, FADE if faint else 1.0))
		drawn += 1
		faded += 1 if faint else 0

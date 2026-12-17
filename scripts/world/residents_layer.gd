extends Node2D
## Draws the village residents (Workshop.residents_view) on the world map. Its own layer, redrawn a few times
## a second, so residents walk their day without redrawing the whole map. Placeholder figures until an
## art slot npc:<id> (art/sprites/npc__<id>.png) has a picture; a short name tag shows above the one nearest the player.

const UNIT := 64.0
const REDRAW := 0.25
const FONT := preload("res://fonts/Galmuri9.ttf")
const WorldSprites := preload("res://scripts/world/world_sprites.gd")

var economy: Node
var player: Node2D
var view: Array = []
var _wait := 0.0

func setup(game_economy: Node, walker: Node2D) -> void:
	economy = game_economy
	player = walker
	_refresh()

func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = REDRAW
		_refresh()

func _refresh() -> void:
	if economy == null or not economy.has_method("residents_view"):
		return
	view = economy.residents_view()
	queue_redraw()

## Residents standing outdoors: [{id, name, at (world units)}].
func outdoors() -> Array:
	return view.filter(func(r: Dictionary) -> bool: return r.at != null)

func _draw() -> void:
	var nearest := ""
	var best := 2.2
	if is_instance_valid(player):
		var me := player.position / UNIT
		for r: Dictionary in outdoors():
			var d: float = (r.at as Vector2).distance_to(me)
			if d < best:
				best = d
				nearest = r.id
	for r: Dictionary in outdoors():
		var at: Vector2 = (r.at as Vector2) * UNIT
		var picture: Texture2D = WorldSprites.art("npc:" + str(r.id))
		if picture != null:
			WorldSprites.draw(self, picture, at, WorldSprites.ANCHOR.npc)
		else:
			var coat := Color(str(r.color))
			draw_rect(Rect2(at + Vector2(-4, -9), Vector2(8, 9)), coat)
			draw_circle(at + Vector2(0, -12), 4, Color("#e8cdb0"))
			draw_rect(Rect2(at + Vector2(-4, -17), Vector2(8, 2)), coat.darkened(0.35))
		if r.id == nearest:
			var tag := "%s · %s" % [r.name, r.job]
			var w := FONT.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			var p := at + Vector2(-w / 2.0, -21)
			draw_string_outline(FONT, p, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color("#302822"))
			draw_string(FONT, p, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#f4e4c2"))

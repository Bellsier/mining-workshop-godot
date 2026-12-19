extends Node2D
## Draws the village residents (Workshop.residents_view) on the world map. Its own layer, redrawn a few times
## a second, so residents walk their day without redrawing the whole map. Placeholder figures until an
## art slot npc:<id> (art/sprites/npc__<id>.png) has a picture; a short name tag shows above the one nearest the player.
## A resident with a walk sheet (art manifest "characters", npc:<id>: 16x24 frames, rows down/left/right/up) shows
## it while moving, facing the way they go, at the sheet's fps; standing still they keep their standing picture.
## The ground point and the logical size are the standing picture's, so nothing else moves.

const UNIT := 64.0
const REDRAW := 0.25
const FONT := preload("res://fonts/Galmuri9.ttf")
const WorldSprites := preload("res://scripts/world/world_sprites.gd")

var economy: Node
var player: Node2D
var view: Array = []
var _wait := 0.0
var _selected := ""
var _routes := preload("res://scripts/lab/astra_routes.gd").new()
const Lab := preload("res://scripts/lab/gfx_lab.gd")
const Schedule := preload("res://scripts/world/village_residents.gd")
const ArtManifest := preload("res://scripts/lab/art_manifest.gd")

var _last_at := {}
## Resident id -> "down" / "left" / "right" / "up" (the last way they moved).
var facing := {}
## Resident ids that moved since the last refresh.
var moving := {}
var _clock := 0.0
var _frame_wait := 0.0


func highlight(id: String) -> void:
	if id != _selected:
		_selected = id
		queue_redraw()


func _route_view() -> void:
	var anchors: Dictionary = economy.resident_anchors()
	var walls: Array[Rect2] = []
	for path in ["../Obstacles", "../Objects/VillageBodies"]:
		var group := get_node_or_null(path)
		if group == null:
			continue
		for body in group.get_children():
			if body.is_queued_for_deletion() or body.get_child_count() == 0:
				continue
			var shape := body.get_child(0) as CollisionShape2D
			if shape != null and shape.shape is RectangleShape2D:
				var size: Vector2 = shape.shape.size / UNIT
				walls.append(Rect2(to_local(shape.global_position) / UNIT - size * 0.5, size))
	var trees := get_node_or_null("../LabGrove/GroveBodies")
	if trees != null:
		for shape: CollisionShape2D in trees.get_children():
			if shape.shape is RectangleShape2D and not shape.disabled:
				var size: Vector2 = shape.shape.size / UNIT
				walls.append(Rect2(to_local(shape.global_position) / UNIT - size * 0.5, size))
	_routes.update(anchors, walls)
	var hour := Schedule.hour_of(float(economy.state.active_seconds))
	for r: Dictionary in view:
		var person := Schedule.find(str(r.id))
		if not person.is_empty():
			r.at = _routes.position(person, hour, anchors)

func setup(game_economy: Node, walker: Node2D) -> void:
	economy = game_economy
	player = walker
	_refresh()
	if Lab.astra():
		_refresh.call_deferred()


func _process(delta: float) -> void:
	_clock += delta
	_wait -= delta
	if _wait <= 0.0:
		_wait = REDRAW
		_refresh()
		return
	# Walk frames turn faster than positions are refreshed.
	_frame_wait -= delta
	if _frame_wait <= 0.0 and not moving.is_empty():
		_frame_wait = 1.0 / 8.0
		queue_redraw()

func _refresh() -> void:
	if economy == null or not economy.has_method("residents_view"):
		return
	view = economy.residents_view()
	if Lab.astra():
		_route_view()
	_track_motion()
	queue_redraw()

func _track_motion() -> void:
	moving = {}
	for r: Dictionary in outdoors():
		var at: Vector2 = r.at
		var before: Variant = _last_at.get(r.id)
		_last_at[r.id] = at
		if before == null:
			continue
		var step: Vector2 = at - (before as Vector2)
		if step.length() < 0.004 or step.length() > 3.0:
			continue
		moving[r.id] = true
		if absf(step.x) > absf(step.y):
			facing[r.id] = "right" if step.x > 0.0 else "left"
		else:
			facing[r.id] = "down" if step.y > 0.0 else "up"

## The walk frame a resident shows now: {row, column} in their sheet, or {} (no sheet, or standing still with a
## standing picture).
func walk_frame(id: String) -> Dictionary:
	var sheet := ArtManifest.character("npc:" + id)
	if sheet.is_empty():
		return {}
	var still := not moving.has(id)
	if still and WorldSprites.art("npc:" + id) != null:
		return {}
	var row := ArtManifest.DIRECTIONS.find(str(facing.get(id, "down")))
	var column := 0 if still else int(_clock * float(sheet.fps)) % int(sheet.frames)
	return {"row": row, "column": column}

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
		var frame := walk_frame(str(r.id))
		if not frame.is_empty():
			var sheet := ArtManifest.character("npc:" + str(r.id))
			var size: Vector2 = Vector2(sheet.frame)
			var texels := size * float(sheet.texel_scale)
			var source := Rect2(Vector2(frame.column, frame.row) * texels, texels)
			# Same ground point as the standing picture: centred, bottom row one pixel below the feet.
			var corner := Vector2(roundf(at.x - size.x / 2.0), roundf(at.y - size.y + WorldSprites.ANCHOR.npc))
			draw_texture_rect_region(sheet.texture, Rect2(corner, size), source)
		elif picture != null:
			WorldSprites.draw(self, picture, at, WorldSprites.ANCHOR.npc)
		else:
			var coat := Color(str(r.color))
			draw_rect(Rect2(at + Vector2(-4, -9), Vector2(8, 9)), coat)
			draw_circle(at + Vector2(0, -12), 4, Color("#e8cdb0"))
			draw_rect(Rect2(at + Vector2(-4, -17), Vector2(8, 2)), coat.darkened(0.35))
		if Lab.astra():
			if r.id == _selected:
				draw_arc(at, 6, 0, TAU, 20, Color("ffd688"), 1.0)
			continue
		if r.id == nearest:
			var tag := "%s · %s" % [r.name, r.job]
			var w := FONT.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			var p := at + Vector2(-w / 2.0, -21)
			draw_string_outline(FONT, p, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color("#302822"))
			draw_string(FONT, p, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#f4e4c2"))

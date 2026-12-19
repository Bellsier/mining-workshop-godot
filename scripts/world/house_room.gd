extends Node2D
## The player's house inside (web village.js VILLAGE.HOME, villageHomeTick / villageHomeTarget): a small room in
## room units (the same size as world units; x right, y down, the door gap in the bottom wall) with fixed
## furniture. Walking out through the door gap, or E at the door, goes back out onto the door step.
## Being inside is not saved: the saved position stays on the house's door step in the world.

const WorldData := preload("res://scripts/world/world_data.gd")
const FONT := preload("res://fonts/Galmuri9.ttf")
const ArtManifest := preload("res://scripts/lab/art_manifest.gd") # START VILLAGE SLICE pictures; none outside it
const UNIT := 64.0
const WORLD_SCENE := "res://scenes/world/world_map.tscn"

var H: Dictionary
var player: Node2D
var _leaving := false
## START VILLAGE SLICE: furniture drawn as pictures, [{sprite, foot}]; one south of the player's feet is over them.
var pictures: Array = []
## LIFE AND RELATIONS (candidate): the spouse's own corner (room units) and whether they are home now. Their job
## and routine go on outside; at their home hours they are here. Nothing here is saved.
const PARTNER_CORNER := Vector2(3.6, 1.45)
var partner_id := ""
## The spouse's last greeting (tests).
var greeting := ""


func _ready() -> void:
	H = WorldData.catalog().village.HOME
	player = get_parent().get_node_or_null("Player")
	var spawns := get_parent().get_node_or_null("Spawns")
	if spawns != null and spawns.get_node_or_null("Start") != null:
		spawns.get_node("Start").position = Vector2(H.START.x, H.START.y) * UNIT
	var w: float = H.ROOM.w
	var h: float = H.ROOM.h
	var door_x: float = H.DOOR.x
	var half: float = H.DOOR.half
	# walls (web villageHomeCanStand): the sides, the back wall band and the bottom wall either side of the door gap
	_wall(Rect2(-1.0, -1.0, 1.04, h + 2.0))
	_wall(Rect2(w - 0.04, -1.0, 1.04, h + 2.0))
	_wall(Rect2(-1.0, -1.0, w + 2.0, 1.22))
	_wall(Rect2(-1.0, h - 0.02, door_x - half + 1.0, 1.0))
	_wall(Rect2(door_x + half, h - 0.02, w - door_x - half + 1.0, 1.0))
	_wall(Rect2(door_x - half - 0.1, H.EXIT_Y + 0.3, half * 2.0 + 0.2, 0.3))
	for f: Dictionary in H.FURNITURE:
		if f.get("box") is Dictionary:
			_wall(Rect2(f.x + f.box.minX, f.y + f.box.minY, f.box.maxX - f.box.minX, f.box.maxY - f.box.minY))
	var cam := player.get_node_or_null("Camera2D") as Camera2D if player != null else null
	if cam != null:
		cam.limit_left = int(-1.0 * UNIT)
		cam.limit_top = int(-1.5 * UNIT)
		cam.limit_right = int((w + 1.0) * UNIT)
		cam.limit_bottom = int((h + 1.0) * UNIT)
	_place_pictures()
	_place_partner()
	queue_redraw()


func _place_partner() -> void:
	var game := get_node_or_null("/root/Game")
	var eco: Node = game.workshop if game != null and is_instance_valid(game.get("workshop")) else null
	if eco == null or not eco.has_method("house_partner"):
		return
	var id: String = eco.house_partner()
	var Residents := preload("res://scripts/world/village_residents.gd")
	var r := Residents.find(id)
	if r.is_empty() or str(Residents.slot(r, Residents.hour_of(float(eco.state.active_seconds)))[0]) != "home":
		return
	partner_id = id


func _place_pictures() -> void:
	var found: Array = H.FURNITURE.filter(func(f: Dictionary) -> bool: return not ArtManifest.place(str(f.key)).is_empty())
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.y) < float(b.y))
	for f: Dictionary in found:
		var picture := ArtManifest.place(str(f.key))
		var sprite := Sprite2D.new()
		sprite.texture = picture.texture
		sprite.scale = Vector2(0.5, 0.5)
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sprite.position = Vector2(f.x, f.y) * UNIT - Vector2(0, picture.size.y / 2.0)
		add_child(sprite)
		pictures.append({"key": str(f.key), "sprite": sprite, "foot": float(f.y) * UNIT})


func _process(_delta: float) -> void:
	if player == null:
		return
	for p: Dictionary in pictures:
		p.sprite.z_index = player.z_index + 1 if float(p.foot) > player.position.y else 0


func _wall(r: Rect2) -> void:
	var body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = r.size * UNIT
	shape.shape = rect
	body.position = (r.position + r.size / 2.0) * UNIT
	body.add_child(shape)
	add_child(body)


func _physics_process(_delta: float) -> void:
	if player == null or _leaving:
		return
	# walked out through the door gap
	if player.position.y / UNIT >= float(H.EXIT_Y):
		leave()


func leave() -> void:
	if _leaving:
		return
	_leaving = true
	get_node("/root/Game").go(WORLD_SCENE, "FromHouse")


# --- Game's interaction hooks ------------------------------------------------------------------------------------

func context_at(point: Vector2) -> String:
	var at := point / UNIT
	if not partner_id.is_empty() and at.distance_to(PARTNER_CORNER) <= 0.9:
		return "home:partner"
	for furniture: Dictionary in H.FURNITURE:
		if furniture.key in ["bed", "stove"] and at.distance_to(Vector2(furniture.x, furniture.y)) <= 1.1:
			return "home:" + str(furniture.key)
	return "homeDoor:door" if at.distance_to(Vector2(H.DOOR.x, H.ROOM.h)) <= 0.8 else ""


func action_label(id: String) -> String:
	if id == "home:partner":
		return "%s와 이야기" % str(preload("res://scripts/world/village_residents.gd").find(partner_id).get("name", ""))
	return {"home:bed": "수면 시간 선택", "home:stove": "요리하기", "homeDoor:door": "밖으로 나가기"}.get(id, "")


func interact(id: String) -> String:
	if id == "home:partner":
		var line := str(preload("res://scripts/world/village_relations.gd").data().lines.home)
		var name := str(preload("res://scripts/world/village_residents.gd").find(partner_id).get("name", ""))
		greeting = "%s · %s" % [name, line]
		var game := get_node_or_null("/root/Game")
		if game != null and is_instance_valid(game.get("workshop")):
			game.workshop.feedback.emit(greeting)
		return ""
	if id in ["home:bed", "home:stove"]:
		return "village"
	if id == "homeDoor:door":
		leave()
	return ""


# --- drawing -------------------------------------------------------------------------------------------------

func _draw() -> void:
	var w: float = H.ROOM.w * UNIT
	var h: float = H.ROOM.h * UNIT
	draw_rect(Rect2(-200, -200, w + 400, h + 400), Color8(24, 20, 18))
	var rug: Dictionary = H.RUG
	var rug_foot := Vector2(rug.x, rug.y + rug.h / 2.0) * UNIT
	if ArtManifest.draw_place(self, "room", Vector2(w / 2.0, h + float(H.BOTTOM_PX))):
		if not ArtManifest.draw_place(self, "rug", rug_foot):
			_draw_rug(rug)
		_draw_painted_furniture()
		_draw_partner()
		return
	draw_rect(Rect2(-float(H.SIDE_PX), -float(H.BACK_PX), w + 2.0 * H.SIDE_PX, h + H.BACK_PX + H.BOTTOM_PX), Color8(118, 86, 60))
	draw_rect(Rect2(-float(H.SIDE_PX), -float(H.BACK_PX), w + 2.0 * H.SIDE_PX, float(H.BACK_PX)), Color8(196, 170, 136))
	draw_rect(Rect2(0, 0, w, h), Color8(170, 128, 88))
	for i in int(h / 16.0) + 1:
		draw_line(Vector2(0, i * 16.0), Vector2(w, i * 16.0), Color8(150, 110, 74), 1.0)
	var door := Vector2(H.DOOR.x, H.ROOM.h) * UNIT
	draw_rect(Rect2(door.x - H.DOOR.half * UNIT, h - 2, H.DOOR.half * 2.0 * UNIT, float(H.BOTTOM_PX) + 2.0), Color8(70, 50, 34))
	if not ArtManifest.draw_place(self, "rug", rug_foot):
		_draw_rug(rug)
	_draw_painted_furniture()
	_draw_partner()


## The spouse at their corner: a small mat (their own space) and their picture, or the painted figure.
func _draw_partner() -> void:
	if partner_id.is_empty():
		return
	var at := PARTNER_CORNER * UNIT
	draw_rect(Rect2(at + Vector2(-14, -4), Vector2(28, 8)), Color8(96, 120, 150, 200))
	var Sprites := preload("res://scripts/world/world_sprites.gd")
	var picture: Texture2D = Sprites.art("npc:" + partner_id)
	if picture != null:
		Sprites.draw(self, picture, at, Sprites.ANCHOR.npc)
		return
	var coat := Color(str(preload("res://scripts/world/village_residents.gd").find(partner_id).get("color", "#8d6a4f")))
	draw_rect(Rect2(at + Vector2(-4, -9), Vector2(8, 9)), coat)
	draw_circle(at + Vector2(0, -12), 4, Color("#e8cdb0"))


func _draw_rug(rug: Dictionary) -> void:
	draw_rect(Rect2((rug.x - rug.w / 2.0) * UNIT, (rug.y - rug.h / 2.0) * UNIT, rug.w * UNIT, rug.h * UNIT), Color8(160, 72, 66))
	draw_rect(Rect2((rug.x - rug.w / 2.0) * UNIT + 4, (rug.y - rug.h / 2.0) * UNIT + 4, rug.w * UNIT - 8, rug.h * UNIT - 8), Color8(214, 168, 96), false, 1.0)


func _draw_painted_furniture() -> void:
	for f: Dictionary in H.FURNITURE:
		if ArtManifest.place(str(f.key)).is_empty():
			_draw_furniture(f)


func _draw_furniture(f: Dictionary) -> void:
	var at := Vector2(f.x, f.y) * UNIT
	var b: Dictionary = f.get("box") if f.get("box") is Dictionary else {"minX": -0.1, "maxX": 0.1, "minY": -0.1, "maxY": 0.0}
	var r := Rect2(at.x + b.minX * UNIT, at.y + b.minY * UNIT, (b.maxX - b.minX) * UNIT, (b.maxY - b.minY) * UNIT)
	match str(f.key):
		"bed":
			draw_rect(r, Color8(120, 84, 56))
			draw_rect(r.grow(-3), Color8(226, 222, 210))
			draw_rect(Rect2(r.position + Vector2(4, 4), Vector2(r.size.x - 8, 14)), Color8(244, 240, 230))
			draw_rect(Rect2(r.position + Vector2(3, r.size.y * 0.45), Vector2(r.size.x - 6, r.size.y * 0.5)), Color8(96, 132, 180))
		"shelf":
			draw_rect(Rect2(r.position + Vector2(0, -26), Vector2(r.size.x, r.size.y + 26)), Color8(110, 76, 50))
			for i in 3:
				draw_rect(Rect2(r.position + Vector2(4 + i * 18, -22), Vector2(6, 14)), [Color8(170, 60, 60), Color8(70, 110, 160), Color8(200, 170, 80)][i])
		"table":
			draw_rect(r, Color8(140, 98, 62))
			draw_rect(Rect2(r.position + Vector2(4, 2), Vector2(r.size.x - 8, 3)), Color8(170, 124, 82))
		"stool":
			draw_rect(r, Color8(126, 88, 56))
		"stove":
			draw_rect(Rect2(r.position + Vector2(0, -10), r.size + Vector2(0, 10)), Color8(70, 66, 64))
			draw_rect(Rect2(r.position + Vector2(6, -2), Vector2(r.size.x - 12, 8)), Color8(255, 150, 70))
		"chest":
			draw_rect(r, Color8(140, 96, 52))
			draw_rect(Rect2(r.position + Vector2(0, r.size.y * 0.4), Vector2(r.size.x, 2)), Color8(90, 60, 30))
		"plant":
			draw_rect(r, Color8(160, 96, 64))
			draw_circle(r.position + Vector2(r.size.x / 2.0, -6), 9.0, Color8(80, 140, 80))

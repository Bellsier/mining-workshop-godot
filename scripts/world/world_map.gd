extends Node2D
## The explorable world map (scenes/world/world_map.tscn): the web game's top-down world rebuilt from the
## ported terrain: open ground with the workshop, the mountain range with the tunnel, the land beyond and
## its zones, the veins (hidden until the player walks near), the scenery, and optionally the seeded outer
## world. 1 web world unit = UNIT pixels (a ground tile is a quarter unit, 16 px).
##
## Sits as a child of the level root (scripts/level.gd) BEFORE the Player, so the ground and the spawn
## markers are ready when the level places the player. Only completed construction opens the tunnel.
## FromTunnel is retained solely for the legacy trial-scene route.

const WorldData := preload("res://scripts/world/world_data.gd")
const WorldTerrain := preload("res://scripts/world/world_terrain.gd")
const WorldState := preload("res://scripts/world/world_state.gd")
const Expeditions := WorldState.Expeditions
const WorldTiles := preload("res://scripts/world/world_tiles.gd")
const PassageDoor := preload("res://scripts/world/world_passage_door.gd")
const WorldObjects := preload("res://scripts/world/world_objects.gd")
const Layout := preload("res://scripts/village_layout.gd")
const FONT := preload("res://fonts/Galmuri9.ttf")
const Sprites := preload("res://scripts/world/world_sprites.gd")
const GfxLab := preload("res://scripts/lab/gfx_lab.gd")
const WorldSway := preload("res://scripts/world/world_sway.gd")
const WorldFloats := preload("res://scripts/world/world_floats.gd")
const HudLab := preload("res://scripts/lab/hud_lab.gd")

const UNIT := 64.0
const REACH := 0.6
## web TOPDOWN.INTERACT_RANGE: world units from the player to a vein or building to act on it.
const INTERACT_RANGE := 1.15
## web TD_DOOR: in front of a door it is picked over a nearer point to the side; behind a building it counts
## farther; facing it breaks a near tie. Only the order of what is in reach changes, never the reach.
const DOOR := {"FRONT_DEPTH": 0.9, "FRONT": 0.3, "BEHIND": 0.5, "FACING": 0.15}
## Facing a resident counts it this much nearer (scaled by how straight the player faces it), so a vein beside
## Ui does not take E away from her. Reach is unchanged; with no facing it is plain nearest, as before.
const RESIDENT_FACING := 0.45

@export var seeded_world := false
@export var world_seed := 12345

var state: RefCounted
var ground: TileMapLayer
var player: CharacterBody2D
var _bodies: Node2D
var _bodied := {}
var _filled_chunks := {}
var _terrain_palettes: Array[String] = []
var _stream_window := Rect2i()
var _stream_complete := false
var _last_life_second := -1
var _region_label: Label
var _toast: Label
## The conversation window for residents that have one (DIALOG_RESIDENTS); others keep the one-line toast.
var dialog: PanelContainer
## LIFE AND RELATIONS (candidate): the choices with a resident once there is more than talking.
var relation_menu: PanelContainer
const DIALOG_RESIDENTS := ["ui"]
## Running talk request per resident id (workshop NPC_RESIDENTS).
var _talk_ids := {}
var _toast_left := 0.0
var _place := ""
var _near_vein: Dictionary = {}
var _target: Dictionary = {}
var objects: Node2D
## The scenery as last drawn (the sway layer draws its trees and grass from it every frame).
var scenery_now: Array = []
var landmarks: Node2D
## Village residents (their own layer, redrawn a few times a second).
var residents: Node2D
var floats: Node2D

func _exit_tree() -> void:
	var economy := _economy()
	if economy != null:
		economy.npc_talk.cancel_all()

func _ready() -> void:
	var game := get_node_or_null("/root/Game")
	var entry: String = game.spawn_name if game != null else "Start"
	state = WorldState.current()
	if state == null:
		state = WorldState.new_game(-1, seeded_world, world_seed)
		WorldState.set_current(state)
	state.tunnel_opened.connect(_on_tunnel_opened)
	state.survey_completed.connect(func(_added): _sync_bodies.call_deferred())
	state.discovered.connect(_on_discovered)
	ground = get_parent().get_node("Ground")
	player = get_parent().get_node_or_null("Player")
	var tints: Array[Color] = []
	var zones: Array[String] = []
	if state.seeded.get("size") == WorldState.LARGE_SEEDED_SIZE:
		for zone: String in WorldState.FRONTIER_COLORS:
			if zone != "meadow":
				_terrain_palettes.append(zone)
				tints.append(WorldState.FRONTIER_COLORS[zone])
				zones.append(zone)
	# GRAPHICS LAB: finer ground texels (same 16 px logical tile, same collision). 1 outside the lab.
	WorldTiles.density = GfxLab.density()
	ground.tile_set = WorldTiles.make_tileset(tints, zones)
	ground.scale = Vector2.ONE / WorldTiles.density
	_bodies = Node2D.new()
	_bodies.name = "Obstacles"
	add_child(_bodies)
	_fill_legacy()
	_place_spawns()
	_add_static_box("base", Vector2(state.base), WorldData.obstacle_boxes().get("base", {}))
	_sync_bodies()
	# Trees and grass sway, so they are drawn by a layer of their own every frame, right after this node's own
	# drawing (before the huts, the village and the workers, as when they were drawn here).
	var sway := WorldSway.new()
	sway.name = "Sway"
	add_child(sway)
	move_child(sway, 0)
	objects = WorldObjects.new()
	objects.name = "Objects"
	add_child(objects)
	objects.setup(_economy(), state, player)
	if GfxLab.astra():
		objects.light.force_darkness = GfxLab.astra_light()
	sway.setup(self, objects.light)
	landmarks = preload("res://scripts/world/story_landmarks.gd").new()
	landmarks.world = state
	add_child(landmarks)
	residents = preload("res://scripts/world/residents_layer.gd").new()
	residents.name = "Residents"
	add_child(residents)
	residents.setup(_economy(), player)
	floats = WorldFloats.new()
	floats.name = "Floats"
	add_child(floats)
	if state.tunnel_unlocked and entry == "FromTunnel":
		_add_passage_door() # legacy trial route only; normal play stays on one map
	_build_ui()
	if HudLab.active():
		add_child(preload("res://scripts/lab/hud_lab_view.gd").new())
	call_deferred("_fit_camera")

func to_px(units: Vector2) -> Vector2:
	return units * UNIT

func to_units(px: Vector2) -> Vector2:
	return px / UNIT

# --- ground ---------------------------------------------------------------------------------------------

func _fill_legacy() -> void:
	var r: Rect2 = Rect2(-12, -12, 24, 24) if state.is_seeded() else state.map_rect()
	_fill_tiles(Rect2i(int(r.position.x * 4), int(r.position.y * 4), int(r.size.x * 4), int(r.size.y * 4)))
	if state.is_seeded():
		_fill_tiles(Rect2i(40, -4, 18, 6)) # the connector through the old east border

func _fill_tiles(r: Rect2i, palette := 0) -> void:
	# Cache one tile of padding for collision adjacency instead of fetching the
	# same terrain from its generator for each of the surrounding rock tiles.
	var padded := r.grow(1)
	var width := padded.size.x
	var cells: PackedByteArray = state.tile_patch(padded)
	for y in range(1, padded.size.y - 1):
		for x in range(1, width - 1):
			var tx := padded.position.x + x
			var ty := padded.position.y + y
			var index := y * width + x
			var t := int(cells[index])
			var collide := false
			if t in WorldTiles.SOLID_TILES:
				for dy in [-width, 0, width]:
					for dx in range(-1, 2):
						if int(cells[index + dy + dx]) in WorldTerrain.WALKABLE_TILES:
							collide = true
			var atlas := WorldTiles.atlas_for(t, tx, ty, collide)
			atlas.y += palette * WorldTiles.BASE.size()
			ground.set_cell(Vector2i(tx, ty), 0, atlas)

## Draw the camera area immediately. A running preview can spread distant work over later physics steps.
func _fill_seeded_near(at: Vector2, background_budget := -1) -> void:
	if not state.is_seeded():
		return
	var first := Vector2i(((at - Vector2(10, 10)) / 8.0).floor())
	var last := Vector2i(((at + Vector2(10, 10)) / 8.0).floor())
	var visible := Rect2i(first, last - first + Vector2i.ONE)
	var window_changed := visible != _stream_window
	if not window_changed and _stream_complete:
		return
	if window_changed:
		_stream_window = visible
		state.trim_generated_chunks(visible)
		_evict_seeded_tiles(visible)
	var active: Rect2i = visible.intersection(state.chunk_bounds())
	var camera := get_viewport().get_camera_2d()
	var zoom_factor := camera.zoom if camera != null else Vector2.ONE
	var margin := get_viewport_rect().size / (2.0 * UNIT * zoom_factor) + Vector2.ONE
	var urgent := Rect2(at - margin, margin * 2.0)
	var updated := window_changed
	_stream_complete = true
	for cy in range(active.position.y, active.end.y):
		for cx in range(active.position.x, active.end.x):
			var key := Vector2i(cx, cy)
			if _filled_chunks.has(key):
				continue
			var chunk_world := Rect2(Vector2(key) * 8.0, Vector2(8.0, 8.0))
			if not urgent.intersects(chunk_world):
				if background_budget == 0:
					_stream_complete = false
					continue
				if background_budget > 0:
					background_budget -= 1
			_paint_seeded_chunk(key)
			updated = true
	if updated:
		_sync_bodies()

func _evict_seeded_tiles(visible: Rect2i) -> void:
	var legacy := Rect2i(-48, -48, 96, 96)
	var connector := Rect2i(40, -4, 18, 6)
	for key: Vector2i in _filled_chunks.keys():
		if visible.has_point(key):
			continue
		_filled_chunks.erase(key)
		for y in range(key.y * 32, (key.y + 1) * 32):
			for x in range(key.x * 32, (key.x + 1) * 32):
				var cell := Vector2i(x, y)
				if not legacy.has_point(cell) and not connector.has_point(cell):
					ground.erase_cell(cell)

func _paint_seeded_chunk(key: Vector2i) -> void:
	_filled_chunks[key] = true
	state.materialize_chunk(key.x, key.y)
	var r := Rect2i(key * 32, Vector2i(32, 32))
	# The legacy middle is painted at scene entry.
	if Rect2i(-48, -48, 96, 96).encloses(r):
		return
	var palette := 0
	if not _terrain_palettes.is_empty():
		var zone := WorldState.frontier_zone(Vector2(key) * 8.0 + Vector2(4, 4))
		palette = _terrain_palettes.find(zone) + 1
	_fill_tiles(r, palette)

func _fit_camera() -> void:
	if player == null:
		return
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	var r: Rect2 = state.map_rect()
	cam.limit_left = int(r.position.x * UNIT)
	cam.limit_top = int(r.position.y * UNIT)
	cam.limit_right = int(r.end.x * UNIT)
	cam.limit_bottom = int(r.end.y * UNIT)
	cam.reset_smoothing()
	# GRAPHICS LAB: walls around the workshop and its forest, camera zoom, the player's lab picture, info panel.
	GfxLab.dress_player(player)
	GfxLab.setup_world(self, player, Vector2(state.base), UNIT)

# --- spawns, doors, obstacles ---------------------------------------------------------------------------

func _place_spawns() -> void:
	var spawns := get_parent().get_node_or_null("Spawns")
	if spawns == null:
		return
	var exit := WorldTerrain.tunnel_exit()
	var at := {"Start": Vector2(state.base), "FromTunnel": exit + Vector2(-0.8, 0)}
	var economy := _economy()
	if economy != null and economy.state.village.get("district") is Dictionary:
		var door: Dictionary = Layout.district_parts(economy.state.village.district).house
		at["FromHouse"] = Vector2(door.x, door.y + 0.25)
		if spawns.get_node_or_null("FromHouse") == null:
			var marker := Marker2D.new()
			marker.name = "FromHouse"
			spawns.add_child(marker)
	for key: String in at:
		var m := spawns.get_node_or_null(key) as Node2D
		if m != null:
			m.position = to_px(at[key])

func _add_passage_door() -> void:
	var door := Area2D.new()
	door.name = "PassageDoor"
	door.set_script(PassageDoor)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	var t: Dictionary = WorldData.terrain().TUNNEL
	rect.size = Vector2(0.7, float(t.HALF_WIDTH) * 2.0) * UNIT
	shape.shape = rect
	door.add_child(shape)
	door.position = to_px(Vector2(WorldTerrain.range_back_x(t.Y) + 0.85, t.Y))
	add_child(door)

func _add_static_box(id: String, at: Vector2, box: Dictionary) -> void:
	if box.is_empty() or _bodied.has(id):
		return

	var body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(box.maxX - box.minX, box.maxY - box.minY) * UNIT
	shape.shape = rect
	shape.position = Vector2((box.minX + box.maxX) / 2.0, (box.minY + box.maxY) / 2.0) * UNIT
	body.position = to_px(at)
	body.add_child(shape)
	_bodies.add_child(body)
	_bodied[id] = body

## Veins and solid scenery block the player (web worldObstacles). Adds bodies for anything new.
func _sync_bodies() -> void:
	var boxes := WorldData.obstacle_boxes()
	if state.is_seeded() and _stream_window.has_area():
		for id: String in _bodied.keys():
			if id.begins_with("mine:gen:") or id.begins_with("prop:"):
				var body: StaticBody2D = _bodied[id]
				if not _in_body_window(to_units(body.position)):
					_bodies.remove_child(body)
					body.queue_free()
					_bodied.erase(id)
	for m: Dictionary in state.mines:
		if str(m.id).begins_with("gen:") and not _in_body_window(Vector2(m.x, m.y)):
			continue
		_add_static_box("mine:" + str(m.id), Vector2(m.x, m.y), boxes.get("mine", {}))
	if state.tunnel_unlocked:
		var sb := WorldData.scenery_boxes()
		for p: Dictionary in _scenery():
			if sb.has(p.kind) and (not state.is_seeded() or _in_body_window(Vector2(p.x, p.y))):
				_add_static_box("prop:%s@%.2f,%.2f" % [p.kind, p.x, p.y], Vector2(p.x, p.y), sb[p.kind])
	queue_redraw()

func _in_body_window(at: Vector2) -> bool:
	return _stream_window.grow(1).has_point(Vector2i((at / 8.0).floor()))

func _scenery() -> Array:
	var list: Array = WorldTerrain.scenery_for(state.mines) if state.tunnel_unlocked else []
	if state.is_seeded():
		list = list + state.generated_props()
	return list

# --- play -----------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null or get_node("/root/Game").world_input_blocked():
		return
	var at := to_units(player.position)
	var budget := 1 if state.seeded.get("size") == WorldState.LARGE_SEEDED_SIZE else -1
	_fill_seeded_near(at, budget)
	if state.seeded.get("size") == 1024 and is_instance_valid(player) and player.velocity.length_squared() > 0.0 and _economy().state.get("guide_company", false):
		queue_redraw()
	state.explore(at)
	var place: Dictionary = state.place_at(at)
	var text: String = place.label
	if state.seeded.get("size") == 1024:
		var economy := _economy()
		if economy != null:
			var active: int = economy.state.active_seconds
			if active != _last_life_second:
				_last_life_second = active
				queue_redraw()
		var goal := str(economy.state.get("compass_goal", "")) if economy != null else ""
		if WorldState.FRONTIER_NAMES.has(goal) and not HudLab.active(): # the lab's compass shows it
			var offset := WorldState.frontier_stop(goal) - at
			var arrows := ["→", "↘", "↓", "↙", "←", "↖", "↑", "↗"]
			text += " · 북 ↑  %s %s" % [WorldState.FRONTIER_NAMES[goal], "도착" if offset.length() < 1.5 else arrows[posmod(roundi(offset.angle() / (PI / 4.0)), 8)]]
	if state.tunnel_unlocked and place.region == "beyond":
		if at.y >= -5.25 and at.y < 0.0:
			text += " · 이끼숲"
		elif at.y > 2.0 and at.y <= 7.0:
			text += " · 안개 늪지"
		elif at.y >= 0.0 and at.y <= 2.0:
			text = "산 너머 · 북쪽 이끼숲 / 남쪽 늪지"
	text += "  ·  광맥 %d/%d" % [state.discovered_count(), state.mines.size()]
	if not _target.is_empty() and not HudLab.active(): # the lab leaves it to the button and key hint
		# as on the action button: a long label's cost is shown once, on the line above the button
		var hud: Variant = get_node("/root/Game").get("_hud")
		var shown := str(_target.label)
		if hud != null and hud.has_method("action_text_for"):
			shown = hud.action_text_for(shown)
		text += "\n%s  ·  %s" % [_key_name(), shown]
	# The guide's thinking stays on screen until the reply, so a passing toast cannot hide it.
	var talker := _economy()
	if talker != null:
		for rid: String in talker.NPC_RESIDENTS:
			# A resident with a dialog window shows its thinking in the window, where Esc stops it.
			if rid not in DIALOG_RESIDENTS and talker.npc_talk.is_busy(talker.NPC_RESIDENTS[rid].npc_id):
				text += "\n%s 생각 중…  %s  ·  멈추기" % [talker.NPC_RESIDENTS[rid].name, _key_name()]
	if text != _place:
		_place = text
		_region_label.text = text
		# Lines past the second grow upward, so the last line (the guide thinking) stays on a 270 px screen;
		# the toast moves up with them.
		var extra := maxf(0.0, float(text.count("\n") - 1)) * FONT.get_height(10)
		if HudLab.active(): # the place line is at the top there and grows down
			extra = 0.0
			_region_label.reset_size()
			_region_label.size.x = 325.0
		else:
			_region_label.position.y = 232.0 - extra
		_toast.position.y = 216.0 - extra
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0:
			_toast.text = ""

## E at the vein the player stands at: secures it, mines it, or says which area must open first.
func mine_near_vein() -> bool:
	if _target.get("type") != "mine":
		return false
	interact(context_id(_target))
	return true

func _sfx(kind: String) -> void:
	var audio: Node = get_node_or_null("/root/Game/Audio")
	if audio != null:
		audio.play_sfx(kind)

func show_toast(text: String) -> void:
	_toast.text = text
	_toast_left = 2.5

func _on_discovered(mine: Dictionary) -> void:
	show_toast("새 광맥 발견: %s (%d, %d)" % [WorldData.resource_name(mine.resource), int(mine.x), int(mine.y)])
	# a float over the vein itself, so the find is seen where it is
	if floats != null:
		floats.add("새 광맥! " + WorldData.resource_name(mine.resource), to_px(Vector2(mine.x, mine.y)), Color("bff3ff"))
	queue_redraw()

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "WorldUI"
	# Reserve the resting joystick area on touch displays.
	var text_left := 104 if DisplayServer.is_touchscreen_available() else 6
	add_child(layer)
	_region_label = Label.new()
	_region_label.name = "Region"
	_region_label.add_theme_font_override("font", FONT)
	_region_label.position = Vector2(text_left, 232)
	_region_label.add_theme_font_size_override("font_size", 10)
	_region_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_region_label.add_theme_constant_override("outline_size", 3)
	layer.add_child(_region_label)
	_toast = Label.new()
	_toast.name = "Toast"
	_toast.add_theme_font_override("font", FONT)
	_toast.position = Vector2(text_left, 216)
	_toast.add_theme_font_size_override("font_size", 10)
	_toast.add_theme_color_override("font_color", Color("f7e1b8"))
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 3)
	layer.add_child(_toast)
	var minimap: Control = preload("res://scripts/world/world_minimap.gd").new()
	minimap.name = "Minimap"
	layer.add_child(minimap)
	minimap.position = Vector2(6, 6)
	minimap.setup(state, _economy(), player)
	# The dialog is modal: its own layer above the workshop HUD (layer 12), with a full-screen blocker behind
	# the window so a click or tap beside it never reaches the world or the HUD. World controls are hidden
	# while it is open (game.gd, workshop_hud.gd, touch_stick.gd).
	var modal := CanvasLayer.new()
	modal.name = "DialogLayer"
	modal.layer = 20
	add_child(modal)
	var blocker := ColorRect.new()
	blocker.name = "DialogBlocker"
	blocker.color = Color(0, 0, 0, 0.18)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.visible = false
	modal.add_child(blocker)
	dialog = preload("res://scripts/world/npc_dialog.gd").new()
	dialog.name = "NpcDialog"
	modal.add_child(dialog)
	dialog.opened.connect(func() -> void: _set_dialog_shown(true, blocker))
	dialog.closed.connect(func() -> void: _set_dialog_shown(false, blocker))
	dialog.setup(_economy(), func() -> String:
		return str(state.place_at(to_units(player.position)).label) if is_instance_valid(player) else "")
	relation_menu = preload("res://scripts/world/relation_menu.gd").new()
	relation_menu.name = "RelationMenu"
	modal.add_child(relation_menu)
	relation_menu.opened.connect(func() -> void: _set_dialog_shown(true, blocker))
	relation_menu.closed.connect(func() -> void: _set_dialog_shown(false, blocker))
	relation_menu.setup(_economy())

func _set_dialog_shown(shown: bool, blocker: Control) -> void:
	blocker.visible = shown
	# The bottom-left place line and toast sit where the window is; they come back when it closes.
	_region_label.visible = not shown
	_toast.visible = not shown

# --- drawing --------------------------------------------------------------------------------------------

func _guide_position(economy: Node) -> Vector2:
	if economy.state.get("guide_company", false) and is_instance_valid(player):
		return to_units(player.position) + Vector2(-0.48, 0.2)
	var village: Dictionary = economy.state.village
	if int(economy.state.active_seconds) % 900 < 450 and village.get("district") is Dictionary:
		var plaza: Dictionary = Layout.district_parts(village.district).plaza
		return Vector2(plaza.x, plaza.y) + Vector2(0.2, 0.4)
	return Vector2(state.base) + Vector2(-0.9, 0.65)

## Where a resident stands: the guide walks its day; the others keep to their stop.
func _resident_position(economy: Node, rid: String) -> Vector2:
	if rid == "guide":
		return _guide_position(economy)
	var info: Dictionary = economy.NPC_RESIDENTS[rid]
	return WorldState.frontier_stop(str(info.zone)) + Vector2(info.offset)

func _wildlife_position(zone: String) -> Vector2:
	var economy := _economy()
	var active: int = economy.state.get("active_seconds", 0) if economy != null else 0
	return WorldState.frontier_stop(zone) + Vector2(0.75 + sin(float(active) / 3.0) * 0.42, -0.8)

func _draw() -> void:
	if state.seeded.get("size") == 1024:
		var economy := _economy()
		if economy != null:
			var guide := to_px(_guide_position(economy))
			if not _draw_art("npc:guide", guide, Sprites.ANCHOR.npc):
				draw_rect(Rect2(guide + Vector2(-4, -9), Vector2(8, 8)), Color("#577e79"))
				draw_circle(guide + Vector2(0, -12), 4, Color("#dec1a2"))
				draw_rect(Rect2(guide + Vector2(-5, -16), Vector2(10, 3)), Color("#7c604a"))
			# Ui (development candidate): a pale coat and a light-blue ribbon, so she is not read as the guide.
			var ui := to_px(_resident_position(economy, "ui"))
			if not _draw_art("npc:ui", ui, Sprites.ANCHOR.npc):
				draw_rect(Rect2(ui + Vector2(-4, -9), Vector2(8, 8)), Color("#d9d2e6"))
				draw_circle(ui + Vector2(0, -12), 4, Color("#f0d6c0"))
				draw_rect(Rect2(ui + Vector2(-5, -17), Vector2(10, 3)), Color("#e8e4ef"))
				draw_rect(Rect2(ui + Vector2(3, -16), Vector2(3, 3)), Color("#8fb8d8"))
		for zone: String in WorldState.FRONTIER_STOPS:
			if zone == "meadow":
				continue
			var point := to_px(WorldState.frontier_stop(zone))
			if WorldState.FRONTIER_WILDLIFE.has(zone):
				var animal := to_px(_wildlife_position(zone))
				var coat := Color("#c9ac8e") if zone == "moss" else Color("#d1dcc9")
				draw_circle(animal + Vector2(-1, -3), 5, coat)
				draw_rect(Rect2(animal + Vector2(2, -9), Vector2(3, 7)), coat)
				draw_rect(Rect2(animal + Vector2(5, -8), Vector2(2, 3)), Color("#47372b"))
			# Art slot stop:<zone> (the frost stop's is the snowy lodge); the name stays drawn above it.
			var stop_key := "stop:" + zone
			if GfxLab.astra() and _economy() != null:
				var visit: Dictionary = _economy().state.get("village_life", {})
				var lit: bool = visit.get("lodge_open", false) if zone == "frost" else visit.get("stops", {}).has(zone)
				if lit and Sprites.art(stop_key + "_lit") != null:
					stop_key += "_lit"
			var stop_art := Sprites.art(stop_key)
			if not _draw_art(stop_key, point, Sprites.ANCHOR.stop):
				draw_rect(Rect2(point + Vector2(-1, -14), Vector2(3, 15)), Color("#705440"))
				draw_rect(Rect2(point + Vector2(-10, -20), Vector2(22, 9)), Color("#e1cc9f"))
			var name_at := point + stop_label_offset(stop_art)
			draw_string_outline(FONT, name_at, WorldState.FRONTIER_STOPS[zone], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color("#302822"))
			draw_string(FONT, name_at, WorldState.FRONTIER_STOPS[zone], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#f4e4c2"))
	for p: Dictionary in WorldTerrain.peaks(state.tunnel_unlocked):
		_draw_peak(to_px(Vector2(p.x, p.y)), p.size)
	scenery_now = _scenery()
	for p: Dictionary in scenery_now:
		if not WorldSway.sways(str(p.kind)):
			_draw_prop(p)
	for m: Dictionary in state.mines:
		_draw_vein(m)

func _draw_peak(at: Vector2, size: float) -> void:
	var w := 34.0 * size
	var h := 40.0 * size
	draw_colored_polygon(PackedVector2Array([at + Vector2(-w / 2, 8), at + Vector2(0, 8 - h), at + Vector2(w / 2, 8)]), Color8(95, 90, 85))
	draw_colored_polygon(PackedVector2Array([at + Vector2(-w / 5, 8 - h * 0.6), at + Vector2(0, 8 - h), at + Vector2(w / 5, 8 - h * 0.6)]), Color8(232, 236, 240))

## web tdOreSprite: a mossy rock while hidden (with a "?" to say something is there), the ore's colours once
## found, a staked flag once secured; a ring round the one in reach.
func _draw_vein(m: Dictionary) -> void:
	var at := to_px(Vector2(m.x, m.y))
	var known: bool = state.is_discovered(m)
	var look := "undiscovered" if not known else "secured" if m.get("developmentState") == "secured" else "discovered"
	var sprite := Sprites.ore(str(m.resource), look)
	Sprites.draw(self, sprite, at, Sprites.ANCHOR.ore)
	if not known:
		draw_string_outline(FONT, at + Vector2(-3, -6), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color("241b19"))
		draw_string(FONT, at + Vector2(-3, -6), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color8(230, 226, 214))
	elif not _near_vein.is_empty() and _near_vein.id == m.id:
		draw_arc(at + Vector2(0, -4), 14.0, 0.0, TAU, 24, Color("f0d599"), 1.0)

## Where a stop's name is written (text baseline, from the stop's ground point): the old spot above the painted
## sign, or, with a taller replacement picture, 3px above its top so the name never covers the picture.
static func stop_label_offset(picture: Texture2D) -> Vector2:
	var y := -24.0
	if picture != null:
		var top := Sprites.origin(picture, Vector2.ZERO, Sprites.ANCHOR.stop).y
		y = minf(y, top - 3.0)
	return Vector2(-27, y)

## Draws a replacement picture for an art slot at a ground point; false when there is none (draw the old way).
func _draw_art(key: String, at: Vector2, anchor: int) -> bool:
	var picture := Sprites.art(key)
	if picture == null:
		# GRAPHICS LAB: without a picture, people are drawn as a temporary figure (marked temporary in the lab).
		return GfxLab.draw_temp_person(self, key, at)
	Sprites.draw(self, picture, at, anchor)
	return true

## web tdPropSprite, drawn at the prop's ground point (trees and grass are drawn by the sway layer).
func _draw_prop(p: Dictionary) -> void:
	Sprites.draw_prop(self, p, to_px(Vector2(p.x, p.y)))

func _economy() -> Node:
	var game := get_node_or_null("/root/Game")
	var economy: Variant = game.get("workshop") if game != null else null
	return economy if economy is Node and (economy as Node).has_method("vein_action") else null


## The id Game keeps for a target: "workshop" for the cabin, "type:id" for the rest.
static func context_id(t: Dictionary) -> String:
	if t.is_empty():
		return ""
	return "workshop" if t.type == "base" else "%s:%s" % [t.type, t.id]


func context_at(point: Vector2) -> String:
	var facing := str(player.get("facing")) if is_instance_valid(player) else "down"
	_target = find_target(to_units(point), facing)
	if GfxLab.astra() and is_instance_valid(residents):
		residents.highlight(str(_target.id) if _target.get("type") == "villager" else "")
	var vein: Dictionary = state.mine_by_id(str(_target.id)) if _target.get("type") == "mine" else {}
	if vein != _near_vein:
		_near_vein = vein
		queue_redraw()
	return context_id(_target)


func action_label(id: String) -> String:
	return str(_target.label) if not _target.is_empty() and id == context_id(_target) else ""


## What the player could act on now: the nearest target within reach (web tdInteractTarget):
## {type: mine | base | workshop | village | house | garden | plaza, id, x, y, action, label}.
func find_target(at: Vector2, facing: String) -> Dictionary:
	var economy := _economy()
	# Lambdas capture locals by value: the best target so far lives in a shared dictionary.
	var found := {"t": {}, "d": INF}
	var consider := func(t: Dictionary, d: float, bonus: float) -> void:
		var score := d - bonus
		if d <= INTERACT_RANGE and score < found.d:
			found.t = t
			found.d = score
	var fv: Vector2 = {"up": Vector2(0, -1), "down": Vector2(0, 1), "left": Vector2(-1, 0), "right": Vector2(1, 0)}.get(facing, Vector2.ZERO)
	if is_instance_valid(residents):
		for r: Dictionary in residents.outdoors():
			var where: Vector2 = r.at
			consider.call({"type": "villager", "id": r.id, "x": where.x, "y": where.y, "label": "%s와 대화" % r.name},
				at.distance_to(where), _facing_bonus(at, fv, where))
	if state.seeded.get("size") == 1024:
		if economy != null:
			for rid: String in economy.NPC_RESIDENTS:
				var info: Dictionary = economy.NPC_RESIDENTS[rid]
				var where := _resident_position(economy, rid)
				var busy: bool = economy.npc_talk.is_busy(str(info.npc_id))
				consider.call({"type": "resident", "id": rid, "x": where.x, "y": where.y,
					"label": "%s 대화 멈추기" % info.name if busy else "%s와 대화" % info.name},
					at.distance_to(where), _facing_bonus(at, fv, where) + (-2.0 if rid == "guide" and economy.state.get("guide_company", false) else 0.0))
		for zone: String in WorldState.FRONTIER_STOPS:
			if zone == "meadow":
				continue
			var stop := WorldState.frontier_stop(zone)
			if WorldState.FRONTIER_WILDLIFE.has(zone):
				var animal := _wildlife_position(zone)
				consider.call({"type": "wildlife", "id": zone, "x": animal.x, "y": animal.y,
					"label": WorldState.FRONTIER_WILDLIFE[zone].name + " 관찰"}, at.distance_to(animal), 0.0)
			consider.call({"type": "frontier", "id": zone, "x": stop.x, "y": stop.y,
				"label": WorldState.FRONTIER_STOPS[zone] + " 둘러보기"}, at.distance_to(stop), 0.0)
	if state.tunnel_unlocked and WorldTerrain.region_at(at.x, at.y) == "beyond":
		for id: String in WorldState.Story.SITES:
			var site: Dictionary = WorldState.Story.SITES[id]
			var pos: Vector2 = site.at
			var d := at.distance_to(pos)
			if d <= INTERACT_RANGE:
				var label := WorldState.Story.action_label(id, state.story)
				consider.call({"type": "story", "id": id, "x": pos.x, "y": pos.y, "label": label}, d, 0.0)
		for id: String in Expeditions.PORTALS:
			if not Expeditions.allowed(id, state.story, state.expedition):
				continue
			var pos: Vector2 = Expeditions.PORTALS[id][0]
			consider.call({"type": "expedition", "id": id, "x": pos.x, "y": pos.y, "label": Expeditions.PORTALS[id][1]},
				at.distance_to(pos), 0.0)
	for m: Dictionary in state.mines:
		if not state.is_discovered(m):
			continue
		var d := at.distance_to(Vector2(m.x, m.y))
		if d > INTERACT_RANGE:
			continue
		var name := WorldData.resource_name(m.resource)
		var t := {"type": "mine", "id": str(m.id), "x": float(m.x), "y": float(m.y), "action": "mine", "label": name + " 채굴"}
		if economy != null:
			t.action = economy.vein_action(str(m.id))
			match t.action:
				"mine":
					t.label = "%s 캐기 +%s" % [name, economy.Hud.format_quantity(float(m.miningPower) * economy._multiplier())]
				"secure":
					t.label = name + " 광맥 확보"
				_:
					t.label = _site_name(str(m.resource)) + " 해금 필요"
		consider.call(t, d, 0.0)
	var boxes := WorldData.obstacle_boxes()
	var b := Vector2(state.base)
	consider.call({"type": "base", "id": "base", "x": b.x, "y": b.y, "action": "open", "label": "공방 들어가기"},
		at.distance_to(b), _door_bonus(at, fv, b, boxes.base))
	for i in state.workshops.size():
		var w: Dictionary = state.workshops[i]
		var recipe := "레시피 없음"
		if w.recipeKey is String and economy != null:
			recipe = economy._label(w.recipeKey)
		consider.call({"type": "workshop", "id": str(w.id), "x": float(w.x), "y": float(w.y), "action": "open",
			"label": "제작소 %d Lv.%d · %s" % [i + 1, int(w.level), recipe]}, at.distance_to(Vector2(w.x, w.y)), _door_bonus(at, fv, Vector2(w.x, w.y), boxes.workshop))
	if economy == null:
		return found.t
	var village: Dictionary = economy.state.village
	for key: String in Layout.ORDER:
		var site: Variant = village.sites.get(key)
		if site is Dictionary:
			var vt: Dictionary = economy.village_target(key)
			consider.call({"type": "village", "id": key, "x": site.x, "y": site.y, "action": vt.action, "label": vt.label},
				at.distance_to(Vector2(site.x, site.y)), 0.0)
	if village.get("district") is Dictionary:
		var parts := Layout.district_parts(village.district)
		var house: Dictionary = parts.house
		consider.call({"type": "house", "id": "house", "x": house.x, "y": house.y, "action": "enter", "label": "내 집 · 들어가기"},
			at.distance_to(Vector2(house.x, house.y)), 0.0)
		var gt := _garden_target(economy, parts, at, fv)
		if not gt.is_empty():
			consider.call(gt, at.distance_to(Vector2(gt.x, gt.y)), 0.0)
		var plaza: Dictionary = parts.plaza
		consider.call({"type": "plaza", "id": "plaza", "x": plaza.x, "y": plaza.y - 0.15, "action": "open", "label": "마을 광장 · 안내판"},
			at.distance_to(Vector2(plaza.x, plaza.y - 0.15)), 0.0)
	return found.t


func _site_name(resource: String) -> String:
	for row: Dictionary in WorldData.sites():
		if row.key == WorldData.resource(resource).get("site", ""):
			return row.name
	return "지역"


## RESIDENT_FACING scaled by how straight the player at `at`, facing `fv`, looks toward `where`.
static func _facing_bonus(at: Vector2, fv: Vector2, where: Vector2) -> float:
	var to := where - at
	if to.length() < 1e-6:
		return RESIDENT_FACING
	return RESIDENT_FACING * maxf(0.0, fv.dot(to.normalized()))


func _door_bonus(at: Vector2, fv: Vector2, door: Vector2, box: Dictionary) -> float:
	var dx := at.x - door.x
	var dy := at.y - door.y
	var d := sqrt(dx * dx + dy * dy)
	var bonus := 0.0
	if dx >= box.minX - 0.1 and dx <= box.maxX + 0.1 and dy >= -0.05 and dy <= DOOR.FRONT_DEPTH:
		bonus += DOOR.FRONT
	elif dy < box.minY:
		bonus -= DOOR.BEHIND
	if d > 1e-6:
		bonus += DOOR.FACING * maxf(0.0, -(fv.x * dx + fv.y * dy) / d)
	return bonus


## The garden cell in front of the player (web villageGardenTarget).
func _garden_target(economy: Node, parts: Dictionary, at: Vector2, fv: Vector2) -> Dictionary:
	var G: Dictionary = Layout.V().GARDEN
	var g: Dictionary = parts.garden
	if absf(at.x - g.x) > g.hw + G.NEAR or absf(at.y - g.y) > g.hh + G.NEAR:
		return {}
	if fv == Vector2.ZERO:
		fv = Vector2(0, 1)
	var front := at + fv * float(G.AHEAD)
	var best := {}
	var best_d: float = G.CELL_REACH
	for c: Dictionary in Layout.garden_cells(economy.state.village):
		var d := front.distance_to(Vector2(c.x, c.y))
		if d <= best_d:
			best = c
			best_d = d
	if best.is_empty():
		return {}
	var t := {"type": "garden", "id": str(best.cell), "x": best.x, "y": best.y}
	var carry := int(economy.garden_ui.carry)
	var here: int = economy._decor_index(int(best.cell))
	var list: Array = economy.state.village.decor
	if carry >= 0 and economy._decor_index(carry) >= 0:
		var kind := str(list[economy._decor_index(carry)].kind)
		var name: String = Layout.decor_def(kind).name
		if int(best.cell) == carry:
			return t.merged({"action": "decorDrop", "label": name + " · 제자리에 두기"})
		var why: String = economy.decor_problem(kind, int(best.cell), carry, at, true)
		return t.merged({"action": "locked", "label": name + " · " + why} if not why.is_empty() else {"action": "decorDrop", "label": name + " · 여기로 옮기기"})
	if here >= 0:
		return t.merged({"action": "decorPick", "label": Layout.decor_def(str(list[here].kind)).name + " · 들어 옮기기"})
	var selected: String = economy.decor_selected()
	return t.merged({"action": "decorPlace", "label": "정원 · " + Layout.decor_def(selected).name + " 놓기"})


## How the action is pressed: the action button on a touch screen, E on a keyboard.
static func _key_name() -> String:
	return "행동 버튼" if DisplayServer.is_touchscreen_available() else "E"


## Does the target's action (web tdInteract). Returns the HUD tab to open ("" for none).
func interact(id: String) -> String:
	if _target.is_empty() or id != context_id(_target) or get_node("/root/Game").world_input_blocked():
		return ""
	var economy := _economy()
	if economy == null:
		return ""
	var t := _target
	var feet := to_units(player.position) if is_instance_valid(player) else Vector2(t.x, t.y)
	match str(t.type):
		"wildlife":
			show_toast(economy.observe_wildlife(str(t.id)))
		"resident":
			# A second press while the resident is thinking stops the talk; nothing else changes.
			var rid := str(t.id)
			var info: Dictionary = economy.NPC_RESIDENTS.get(rid, {})
			if info.is_empty():
				return ""
			# A resident with a dialog window talks there; the window handles its own waiting and cancelling.
			if rid in DIALOG_RESIDENTS and dialog != null:
				dialog.open(rid, info)
				return ""
			var npc_id := str(info.npc_id)
			if economy.npc_talk.is_busy(npc_id):
				economy.npc_talk.cancel(str(_talk_ids.get(rid, "")))
				show_toast("%s와의 대화를 멈췄어요." % info.name)
				return ""
			_talk_ids[rid] = "%s-%d" % [rid, Time.get_ticks_usec()]
			# "talk" needs the player's words; without a text box every resident is greeted.
			var event := "talk" if rid == "guide" and economy.state.get("guide_company", false) else "greet"
			var request: Dictionary = economy.npc_request(npc_id, str(_talk_ids[rid]), event, state.place_at(feet).label)
			# The player can keep walking while the guide thinks; leaving the map cancels the request.
			economy.npc_talk.request(request, func(reply: Dictionary) -> void:
				if is_instance_valid(self) and is_inside_tree() and reply.get("reason") != "cancelled":
					show_toast(str(reply.text)))
			if economy.npc_talk.is_busy(npc_id):
				show_toast("%s가 생각하는 중… (%s: 멈추기)" % [info.name, _key_name()])
		"villager":
			var vid := str(t.id)
			if relation_menu != null and economy.has_method("relation_options") \
					and relation_menu.wanted(economy.relation_options(vid), economy.relations(), vid):
				relation_menu.open(vid)
				return ""
			var said: String = economy.talk_resident(vid)
			if not said.is_empty():
				show_toast(said)
				_sfx("talk")
		"frontier":
			var already_open: bool = economy.state.get("village_life", {}).get("lodge_open", false)
			show_toast(economy.visit_frontier(str(t.id)))
			queue_redraw()
			if t.id == "frost" and already_open:
				return "village"
		"expedition":
			get_node("/root/Game").enter_expedition(str(t.id))
		"story":
			show_toast(economy.investigate_landmark(str(t.id)))
			landmarks.queue_redraw()
		"mine":
			match str(t.action):
				"secure":
					if economy.secure_vein(str(t.id)):
						show_toast("확보!")
						floats.add("광맥 확보!", to_px(Vector2(t.x, t.y)))
						queue_redraw()
				"mine":
					var vein: Dictionary = state.mine_by_id(str(t.id))
					if economy.mine_vein(str(t.id)):
						_sfx("mine")
						var amount: float = float(vein.miningPower) * float(economy._multiplier())
						var name: String = WorldData.resource_name(vein.resource)
						floats.add("+%s %s" % [WorldFloats._format(amount), name], to_px(Vector2(t.x, t.y)), WorldFloats.OK_COLOR, 24.0, name, amount)
				_:
					show_toast(str(t.label))
		"base":
			return "workshop"
		"workshop":
			return "craft"
		"village":
			match str(t.action):
				"restore":
					economy.restore_facility(str(t.id))
				"appraise":
					economy.appraise_relic(str(t.id))
				"donate":
					var n: int = economy.donate_all_relics()
					if n > 0:
						show_toast("유물 %d점 기증 · 전시" % n)
				"locked":
					show_toast(str(t.label))
				_:
					return "village"
		"plaza":
			return "village"
		"house":
			var door: Dictionary = Layout.district_parts(economy.state.village.district).house
			economy.state.position = {"scene": scene_file_path_of_level(), "x": door.x * UNIT, "y": (door.y + 0.2) * UNIT}
			get_node("/root/Game").go("res://scenes/world/house.tscn", "Start")
		"garden":
			var cell := int(t.id)
			match str(t.action):
				"decorPlace":
					economy.decor_place(economy.decor_selected(), cell, feet)
				"decorPick":
					economy.garden_ui.carry = cell
					economy.changed.emit()
					show_toast("들었어요 · 옮길 칸에서 E")
				"decorDrop":
					var from := int(economy.garden_ui.carry)
					if from == cell or economy.decor_move(from, cell, feet):
						economy.garden_ui.carry = -1
						economy.changed.emit()
						show_toast("제자리에 두었어요" if from == cell else "옮겼어요")
				_:
					show_toast(str(t.label))
	return ""


func scene_file_path_of_level() -> String:
	return get_parent().scene_file_path


## T: picks up the torch at hand or sets one down in front (web torchAct).
func torch_act() -> void:
	var economy := _economy()
	if economy == null or not is_instance_valid(player) or get_node("/root/Game").world_input_blocked():
		return
	var r: Dictionary = economy.torch_act(to_units(player.position), str(player.get("facing")))
	show_toast(str(r.text))


## What the garden button offers now (web tdGardenButtonMode): "take", "cycle" or "".
func garden_mode() -> String:
	var economy := _economy()
	if economy == null:
		return ""
	var carrying := int(economy.garden_ui.carry) >= 0
	if _target.get("type") != "garden":
		return "take" if carrying else ""
	return "take" if carrying or _target.get("action") == "decorPick" else "cycle"


func garden_label(mode: String) -> String:
	var economy := _economy()
	var touch := DisplayServer.is_touchscreen_available()
	if mode == "take":
		return ("" if touch else "[R] ") + "장식 회수"
	if mode == "cycle" and economy != null:
		return ("" if touch else "[Q] ") + "다음 장식: " + Layout.decor_def(economy.decor_next()).name
	return ""


## R takes back the carried decoration or the one in front; Q chooses the next kind (web tdGardenButtonNow).
func garden_key(take: bool) -> void:
	var economy := _economy()
	if economy == null or get_node("/root/Game").world_input_blocked():
		return
	if not take:
		show_toast("정원 장식: " + Layout.decor_def(economy.decor_cycle()).name)
		return
	var cell := int(economy.garden_ui.carry)
	if cell < 0 and _target.get("type") == "garden" and _target.get("action") == "decorPick":
		cell = int(_target.id)
	if cell >= 0:
		var kind: String = economy.decor_remove(cell)
		if not kind.is_empty():
			show_toast(Layout.decor_def(kind).name + " 회수")


func _on_tunnel_opened(_added: Array) -> void:
	landmarks.queue_redraw()
	_refresh_terrain.call_deferred()

func _refresh_terrain() -> void:
	ground.clear()
	_filled_chunks.clear()
	_stream_window = Rect2i()
	_stream_complete = false
	_fill_legacy()
	if is_instance_valid(player):
		_fill_seeded_near(to_units(player.position))
	_sync_bodies()
	queue_redraw()

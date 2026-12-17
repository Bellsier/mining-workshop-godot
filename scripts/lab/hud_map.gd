extends CanvasLayer
## HUD LAB: the smallest map window that can pick a destination. It paints the same ground the minimap painted and the
## destinations of hud_goals.gd; a click or tap on a mark, or on its line in the list, chooses it, and again clears it.
## It draws no route and moves nobody. Placeholder parchment style.

const Goals := preload("res://scripts/lab/hud_goals.gd")
const WorldTiles := preload("res://scripts/world/world_tiles.gd")
const FONT := preload("res://fonts/Galmuri9.ttf")
const PAPER := Color("eadbb8")
const INK := Color("3b2a1c")
const CHART := 196.0
## The 1024 world's close view: the original middle of the map, which has its own ground and all facilities.
const NEAR := Rect2(-12, -12, 24, 24)

signal chosen(id: String)
signal closed

var world: RefCounted
var economy: Node
var player: Node2D
var goal_id := ""
var chart: Control
var rows: VBoxContainer
var row_buttons := {}
var close_button: Button
var clear_button: Button
var view_button: Button
var _status: Label
var _root: Control
var _near_view := true
var _entries: Array = []
var _grounds := {}


func setup(state: RefCounted, workshop: Node, walker: Node2D) -> void:
	world = state
	economy = workshop
	player = walker


func _ready() -> void:
	layer = 13
	visible = false
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0.04, 0.05, 0.06, 0.64)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = _theme()
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	_root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 12
	panel.offset_top = 8
	panel.offset_right = -12
	panel.offset_bottom = -8
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "지도"
	header.add_child(title)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_status)
	view_button = _button("전체", _switch_view)
	header.add_child(view_button)
	clear_button = _button("목적지 해제", func() -> void: chosen.emit(""))
	header.add_child(clear_button)
	close_button = _button("닫기", close)
	header.add_child(close_button)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	chart = Control.new()
	chart.custom_minimum_size = Vector2(CHART, CHART)
	chart.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	chart.clip_contents = true
	chart.draw.connect(_draw_chart)
	chart.gui_input.connect(_chart_input)
	body.add_child(chart)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 6
	body.add_child(scroll)
	rows = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 3)
	scroll.add_child(rows)


func open() -> void:
	visible = true
	view_button.visible = Goals.is_large(world)
	refresh()


func close() -> void:
	if visible:
		visible = false
		closed.emit()


func refresh() -> void:
	var here := player.position / 64.0
	_entries = Goals.list(world, economy.state)
	var order := _entries.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return here.distance_squared_to(a.at) < here.distance_squared_to(b.at))
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	row_buttons.clear()
	_status.text = " · 북쪽이 위 · 목적지를 하나 고르세요"
	for entry: Dictionary in order:
		var picked: bool = entry.id == goal_id
		var button := _button("%s%s  %d칸" % ["▶ " if picked else "", entry.name, roundi(here.distance_to(entry.at))],
			func() -> void: pick(entry.id))
		button.custom_minimum_size.y = 28
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.mouse_filter = Control.MOUSE_FILTER_PASS # a swipe on a line scrolls the list
		rows.add_child(button)
		row_buttons[entry.id] = button
		if picked:
			_status.text = " · 목적지: " + str(entry.name)
	clear_button.disabled = goal_id.is_empty()
	view_button.text = "전체" if _near_view else "가까이"
	chart.queue_redraw()


func pick(id: String) -> void:
	chosen.emit("" if id == goal_id else id)


func _switch_view() -> void:
	_near_view = not _near_view
	refresh()


func _rect() -> Rect2:
	return NEAR if world.is_seeded() and (_near_view or not Goals.is_large(world)) else world.map_rect()


## Where a world position is on the chart.
func spot(at: Vector2) -> Vector2:
	var r := _rect()
	return (at - r.position) / r.size * CHART


func _ground() -> Texture2D:
	var r := _rect()
	var key := str([r, world.tunnel_unlocked])
	if _grounds.has(key):
		return _grounds[key]
	var img: Image
	if r.size.x > 64.0:
		# the 1024 world from afar: region colours only, never what is in a chunk
		img = Image.create_empty(98, 98, false, Image.FORMAT_RGBA8)
		for y in 98:
			for x in 98:
				img.set_pixel(x, y, world.FRONTIER_COLORS[world.frontier_zone(r.position + (Vector2(x, y) + Vector2(0.5, 0.5)) / 98.0 * r.size)])
	else:
		var tiles := Vector2i(r.size * 4.0)
		img = Image.create_empty(tiles.x, tiles.y, false, Image.FORMAT_RGBA8)
		for y in tiles.y:
			for x in tiles.x:
				var t: int = world.tile_type(int(r.position.x * 4) + x, int(r.position.y * 4) + y)
				img.set_pixel(x, y, WorldTiles.BASE.get(t, [Color.BLACK])[0])
	_grounds[key] = ImageTexture.create_from_image(img)
	return _grounds[key]


func _draw_chart() -> void:
	var full := Rect2(Vector2.ZERO, Vector2(CHART, CHART))
	chart.draw_texture_rect(_ground(), full, false)
	chart.draw_rect(full, Color(PAPER, 0.35))
	for entry: Dictionary in _entries:
		var p := spot(entry.at).round()
		if not full.has_point(p):
			continue
		chart.draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), INK)
		chart.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), entry.color)
		if entry.id == goal_id:
			chart.draw_arc(p, 9.0, 0.0, TAU, 24, Color("1f65ab"), 2.0)
	var me := spot(player.position / 64.0).clamp(Vector2(4, 4), Vector2(CHART - 4, CHART - 4))
	chart.draw_circle(me, 5.0, INK)
	chart.draw_circle(me, 3.5, Color.WHITE)
	chart.draw_string(FONT, Vector2(CHART / 2.0 - 6, 11), "북", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("a52a22"))
	chart.draw_rect(full, INK, false, 1.0)


func _chart_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var best := ""
	var distance := 12.0
	for entry: Dictionary in _entries:
		var d := spot(entry.at).distance_to(event.position)
		if d < distance:
			distance = d
			best = entry.id
	if not best.is_empty():
		pick(best)


func _button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 24
	button.pressed.connect(callback)
	return button


func _theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = FONT
	theme.default_font_size = 10
	theme.set_stylebox("panel", "PanelContainer", box(PAPER, Color("8a6a3c"), 6))
	for name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(name, "Button", INK)
	theme.set_color("font_disabled_color", "Button", Color(INK, 0.4))
	theme.set_color("font_color", "Label", INK)
	theme.set_stylebox("normal", "Button", box(Color("f3e8cd"), Color("b39a6b"), 4))
	theme.set_stylebox("hover", "Button", box(Color("fff6df"), Color("8a6a3c"), 4))
	theme.set_stylebox("pressed", "Button", box(Color("d8c393"), Color("8a6a3c"), 4))
	theme.set_stylebox("disabled", "Button", box(Color("e2d2ad"), Color("c4b088"), 4))
	theme.set_stylebox("focus", "Button", box(Color.TRANSPARENT, Color("1f65ab"), 4))
	return theme


static func box(fill: Color, border: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.set_content_margin_all(padding)
	return style

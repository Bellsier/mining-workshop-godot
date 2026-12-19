extends PanelContainer
## LIFE AND RELATIONS (candidate): the choices with one resident - talk, and once the path is open, a date, a
## shared hobby, confessing, proposing, the wedding, an anniversary or stepping back. Everything is optional;
## a choice that cannot be made yet shows why, greyed. An event (confession, first date, proposal, wedding,
## anniversary, trip) shows its illustration - the resident's own, else the shared one - or with neither a title
## card (VillageRelations.event_card). A choice with two events (a first date that is the first trip) shows both.
## Keyboard (arrows, Enter, Esc), mouse and touch all work. It only calls the workshop's relation_act().

signal closed
signal opened

const FONT := preload("res://fonts/Galmuri9.ttf")
const Relations := preload("res://scripts/world/village_relations.gd")

var economy: Node
var resident_id := ""
## The last result (tests): {ok, line, event, events, card, cards, why}.
var last: Dictionary = {}
var _title: Label
var _text: Label
var _card: Label
## The event picture, shown only when one exists (16:9, above the text).
var picture: TextureRect
var _choices: GridContainer
var close_button: Button


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 8
	offset_right = -8
	offset_top = -170
	offset_bottom = -8
	# A picture makes the panel taller: it grows upwards, never off the bottom edge.
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.08, 0.07, 0.94)
	style.border_color = Color("#c9b48a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	_title = _label(10, Color("#f4d79a"))
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	close_button = _button("닫기", close)
	top.add_child(close_button)
	_card = _label(10, Color("#ffd688"))
	_card.visible = false
	column.add_child(_card)
	picture = TextureRect.new()
	picture.custom_minimum_size = Vector2(0, 72)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.visible = false
	column.add_child(picture)
	_text = _label(9, Color("#f4e4c2"))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_text)
	_choices = GridContainer.new()
	_choices.columns = 4
	_choices.add_theme_constant_override("h_separation", 4)
	_choices.add_theme_constant_override("v_separation", 3)
	column.add_child(_choices)


func setup(game_economy: Node) -> void:
	economy = game_economy


func is_open() -> bool:
	return visible


## Whether a resident should get the menu rather than the plain talk: a choice beyond talking is possible now,
## or they are the player's partner.
static func wanted(options: Array, rel: Dictionary, rid: String) -> bool:
	return str(rel.get("partner", "")) == rid or options.any(func(o: Dictionary) -> bool: return o.action != "talk" and o.ok)


func open(rid: String) -> void:
	resident_id = rid
	last = {}
	_text.text = ""
	_card.visible = false
	picture.visible = false
	_refresh()
	visible = true
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


## Makes one choice (buttons, keys and tests all come here).
func choose(action: String) -> Dictionary:
	if economy == null or not visible:
		return {}
	last = economy.relation_act(resident_id, action)
	if last.get("ok", false):
		_text.text = str(last.line)
		var cards: Array = last.get("cards", [])
		_card.visible = not cards.is_empty()
		picture.visible = false
		if not cards.is_empty():
			var titles: Array = cards.map(func(c: Dictionary) -> String: return str(c.title))
			_card.text = "[%s] %s" % [" · ".join(titles), cards[0].with]
			# The first card with a picture shows it; with none the title card above is the fallback.
			for c: Dictionary in cards:
				if not str(c.picture).is_empty():
					picture.texture = load(str(c.picture)) as Texture2D
					picture.visible = picture.texture != null
					break
	else:
		_text.text = str(last.get("why", ""))
	_refresh()
	return last


func _refresh() -> void:
	var r: Dictionary = Relations.Residents.find(resident_id)
	var rel: Dictionary = economy.relations()
	var stage := Relations.stage_with(rel, resident_id)
	_title.text = "%s · %s" % [r.get("name", resident_id), Relations.STAGE_NAMES.get(stage, "친구")]
	for child in _choices.get_children():
		child.queue_free()
	var first: Button = null
	for o: Dictionary in economy.relation_options(resident_id):
		var label: String = o.label if o.ok else "%s (%s)" % [o.label, o.why]
		var action: String = o.action
		var b := _button(label, func() -> void: choose(action))
		b.disabled = not o.ok
		b.tooltip_text = str(o.why)
		_choices.add_child(b)
		if first == null and o.ok:
			first = b
	if first != null and is_inside_tree():
		first.call_deferred("grab_focus")


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if visible and key != null and key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", FONT)
	b.add_theme_font_size_override("font_size", 9)
	b.custom_minimum_size = Vector2(0, 24) # about 28 px on a 568x320 phone: big enough to tap
	b.pressed.connect(action)
	return b

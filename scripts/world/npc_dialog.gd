extends PanelContainer
## A conversation window for one resident (the Ui pilot), larger and steadier than the one-line toast.
## It speaks Contract v1 through the workshop's NpcTalk adapter only: "greet" when it opens, "talk" with the
## player's words (at most NpcTalkAdapter.MAX_PLAYER_TEXT characters) when they send some. Replies never change
## the game: the window only shows text. One request at a time; a reply for an older request is ignored, and
## closing (Esc, the close button) cancels the one still waiting. Keyboard, mouse and touch all work.

signal closed
signal opened

const FONT := preload("res://fonts/Galmuri9.ttf")
const NpcTalkAdapter := preload("res://scripts/npc/npc_talk_adapter.gd")

var economy: Node
## Returns the place words for the request (the map's current place label).
var place_words: Callable = func() -> String: return ""
var resident_id := ""
var npc_id := ""
var npc_name := ""
## The request this window waits for ("" = none). Read by tests.
var pending_id := ""
## Every reply shown, newest last. Read by tests.
var shown: Array[String] = []
## The last request this window sent: its event and how many characters the player typed (tests only;
## the words themselves are not kept here).
var last_event := ""
var last_words_length := 0
var _qa_callback: JavaScriptObject

var _seq := 0
var _name: Label
var _text: Label
var entry: LineEdit
var _send: Button
var _again: Button
var close_button: Button


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 8
	offset_right = -8
	offset_top = -112
	offset_bottom = -8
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
	_name = _label(10, Color("#f4d79a"))
	column.add_child(_name)
	_text = _label(10, Color("#f4ecdc"))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.custom_minimum_size = Vector2(0, 40)
	column.add_child(_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	column.add_child(row)
	entry = LineEdit.new()
	entry.max_length = NpcTalkAdapter.MAX_PLAYER_TEXT
	entry.placeholder_text = "하고 싶은 말 (Enter로 보내기)"
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.add_theme_font_override("font", FONT)
	entry.add_theme_font_size_override("font_size", 10)
	# Enter sends but keeps the box in editing mode, so the input method (Korean) stays on for the next line.
	entry.keep_editing_on_text_submit = true
	entry.text_submitted.connect(func(_t: String) -> void: send_text())
	entry.gui_input.connect(_on_entry_input)
	row.add_child(entry)
	_send = _button("보내기", send_text)
	row.add_child(_send)
	_again = _button("인사", func() -> void: _ask("greet", ""))
	row.add_child(_again)
	close_button = _button("닫기", close)
	row.add_child(close_button)
	if OS.has_feature("web"):
		_qa_callback = JavaScriptBridge.create_callback(_qa_hook)
		JavaScriptBridge.get_interface("window").__trial_dialog = _qa_callback


## Browser QA aid, like window.__trial_hud: window.__trial_dialog() answers in window.__trial_dialog_out (JSON)
## with what the window shows, where its controls are (window pixels), and whether the world controls behind
## it are hidden. It only reports. No save data, no player words.
func _qa_hook(_args: Array) -> void:
	var to_window := get_viewport().get_final_transform()
	var rect_of := func(c: Control) -> Array:
		var r: Rect2 = to_window * c.get_global_rect()
		return [r.position.x, r.position.y, r.size.x, r.size.y]
	var stick_visible := false
	for node in get_tree().root.find_children("*", "Control", true, false):
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with("touch_stick.gd") and node.is_visible_in_tree():
			stick_visible = true
	var out := {"open": visible, "pending": not pending_id.is_empty(), "shown": shown.size(),
		"text": _text.text, "entry_length": entry.text.length(), "entry_focused": entry.has_focus(),
		"last_event": last_event, "last_words_length": last_words_length, "stick_visible": stick_visible,
		"rects": {"panel": rect_of.call(self), "entry": rect_of.call(entry), "send": rect_of.call(_send),
			"greet": rect_of.call(_again), "close": rect_of.call(close_button)},
		"send_disabled": _send.disabled}
	JavaScriptBridge.get_interface("window").__trial_dialog_out = JSON.stringify(out)


func setup(game_economy: Node, place: Callable) -> void:
	economy = game_economy
	place_words = place


func is_open() -> bool:
	return visible


## Opens the window for a resident and greets them. Opening it again for the same resident keeps the talk.
func open(rid: String, info: Dictionary) -> void:
	if visible and rid == resident_id:
		_focus_input()
		return
	if visible:
		close()
	resident_id = rid
	npc_id = str(info.get("npc_id", ""))
	npc_name = str(info.get("name", rid))
	_name.text = npc_name
	_text.text = ""
	entry.text = ""
	shown.clear()
	visible = true
	opened.emit()
	_ask("greet", "")
	_focus_input()


func close() -> void:
	if not visible:
		return
	if not pending_id.is_empty() and economy != null:
		var waiting := pending_id
		pending_id = ""
		economy.npc_talk.cancel(waiting)
	visible = false
	entry.release_focus()
	closed.emit()


## Sends what the player typed as a "talk" event. Empty or whitespace-only text sends nothing.
func send_text() -> void:
	var words := entry.text.strip_edges()
	if words.is_empty() or not visible:
		return
	if _ask("talk", words.left(NpcTalkAdapter.MAX_PLAYER_TEXT)):
		entry.text = ""


func _ask(event: String, words: String) -> bool:
	if economy == null or npc_id.is_empty() or not pending_id.is_empty():
		return false
	_seq += 1
	var id := "%s-dialog-%d-%d" % [resident_id, Time.get_ticks_usec(), _seq]
	var request: Dictionary = economy.npc_request(npc_id, id, event, str(place_words.call()), words)
	pending_id = id
	last_event = event
	last_words_length = words.length()
	_set_waiting(true)
	economy.npc_talk.request(request, _on_reply)
	return true


func _on_reply(reply: Dictionary) -> void:
	if not is_instance_valid(self) or str(reply.get("request_id", "")) != pending_id or pending_id.is_empty():
		return
	pending_id = ""
	_set_waiting(false)
	if reply.get("reason") == "cancelled":
		return
	var line := str(reply.get("text", "")).strip_edges()
	if line.is_empty():
		line = "…"
	shown.append(line)
	_text.text = line


func _set_waiting(waiting: bool) -> void:
	if waiting:
		_text.text = "%s 생각 중…  (Esc·닫기: 멈추기)" % npc_name
	_send.disabled = waiting
	_again.disabled = waiting


func _focus_input() -> void:
	# A touch screen would pop its keyboard up on focus; there the player taps the box when they want it.
	if not DisplayServer.is_touchscreen_available() and is_inside_tree():
		entry.grab_focus()
		entry.edit()


## A press anywhere but the text box, or the window losing focus, takes the focus off the box. On the web the
## browser's hidden input-method field closes then, and a box that still showed a caret would ignore Korean
## until clicked; without focus the player clicks it again, which turns the input method back on.
func _input(event: InputEvent) -> void:
	if not visible or not entry.has_focus():
		return
	var pressed: bool = (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed)
	if pressed and not entry.get_global_rect().has_point(event.position):
		entry.release_focus()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT] and is_instance_valid(entry) and entry.has_focus():
		entry.release_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _on_entry_input(event: InputEvent) -> void:
	# Esc while the text box has focus goes to the box first, so it is caught here too.
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		entry.accept_event()
		close()


func _label(size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_override("font", FONT)
	button.add_theme_font_size_override("font_size", 10)
	button.focus_mode = Control.FOCUS_CLICK
	button.pressed.connect(action)
	return button

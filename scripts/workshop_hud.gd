extends CanvasLayer
## Inventory is available anywhere. The world controller opens the full menu at the workshop.

signal closed

enum { TAB_INVENTORY, TAB_MINING, TAB_CRAFT, TAB_SELL, TAB_WORKERS, TAB_RESEARCH, TAB_DELIVERY, TAB_VILLAGE, TAB_SAVE }

const ExactJson := preload("res://scripts/exact_json.gd")
const TABS := ["가방", "채굴", "제작", "판매", "인부", "연구", "납품", "마을", "저장"]
const PAPER := Color("f5e5ce")
const MUTED := Color("d3bda0")

var _workshop: Node
var _theme: Theme
var _bar: PanelContainer
var _gold: Label
var _inventory_button: Button
var _action: Button
## The phone's torch button (web tdTorchNow): next to the action button on touch screens, in the world.
var _torch: Button
var _torch_callback := Callable()
## The garden button (web tdDecor): "장식 회수" or "다음 장식" near the garden.
var _garden: Button
var _garden_callback := Callable()
var _action_label := ""
var _action_callback := Callable()
## A label too long for the action button is split at its first " · ": the action stays on the button, the rest
## (a cost, counts) goes on this line above it, in full.
var _action_detail: Label
var _action_head := ""
var _action_rest := ""
var _context_hint: Label
var _context_hint_text := ""
var _overlay: ColorRect
var _title: Label
var _close_button: Button
var _panel_gold: Label
var _save_indicator: Label
var _panel_save_indicator: Label
var _panel_note: Label
var _tabs: HBoxContainer
var _tab_buttons: Array[Button] = []
var _scroll: ScrollContainer
var _rows: VBoxContainer
var _toast: PanelContainer
var _toast_text: Label
var _toast_timer: Timer
var _save_input: TextEdit
var _save_draft := ""
## The draft was in the save tab when an import succeeded: it is not the game's save now. It is kept (it may be the
## only copy of the save the import replaced that the player can reach), marked, and importing it asks twice.
var _save_draft_stale := false
var _stale_import_armed := false
var _buttons_by_id := {}
var _names := {}
var _active_tab := 0
var _refresh_pending := false
var _render_key := ""
## The tab the list was last drawn for: a redraw of the same tab keeps the player's place, a new tab starts at the top.
var _rendered_tab := -1
var _notebook_region := ""
## Where the pointer (mouse or finger) last was, in this layer's coordinates: the row under it is kept in place.
var _pointer := Vector2(-INF, -INF)
## A press is held on the open menu: a redraw then only updates values in place, so the pressed control stays.
var _pointer_down := false
## A swipe on the list: {from, scroll, active}. It scrolls the list once the finger moved DRAG_START.
var _drag := {}
## How far (canvas pixels) a press must move before it is a swipe rather than a tap.
const DRAG_START := 8.0
var _cancelling_press := false
## A redraw left rows as they were (a press, an open popup or a field being typed in was in the way): redraw again
## once that is over.
var _stale_rows := false
## What redraws did, for tests and measurements: full (the list built anew), patched (rows kept, values updated),
## added / removed (rows put in or taken out of the list).
var redraw_stats := {"redraws": 0, "full": 0, "patched": 0, "added": 0, "removed": 0}
var _worker_pickers: Array[OptionButton] = []
var _recovery: ColorRect
var _recovery_title: Label
var _recovery_message: Label
var _recovery_actions: HFlowContainer
var _recovery_text: TextEdit
var _recovery_status := ""
var _save_tab_key := ""

const SAVE_LABELS := {
	"loading": "저장 불러오는 중…", "pending": "저장 예정", "saving": "저장 중…",
	"importing": "가져온 저장 기록 중…", "saved": "저장됨", "saved_basic": "저장됨 · 기본 보장",
	"failed": "저장 실패 · 곧 다시 시도", "quota": "저장 공간 부족 · 백업 필요",
	"conflict": "다른 곳에서 저장됨 · 저장 멈춤", "other_tab": "다른 탭 사용 중 · 저장 안 됨",
	"protected": "기존 저장 보호 중 · 저장 안 됨", "unavailable": "저장 불가 · 저장 탭 확인",
}
const SAVE_ATTENTION := ["failed", "quota", "conflict", "other_tab", "protected", "unavailable"]

func setup(workshop: Node) -> void:
	if is_instance_valid(_workshop):
		_workshop.disconnect("changed", _schedule_refresh)
		_workshop.disconnect("feedback", _show_feedback)
		_workshop.disconnect("save_status_changed", _show_save_status)
		if _workshop.has_signal("imported"):
			_workshop.disconnect("imported", _on_imported)
	_workshop = workshop
	_workshop.connect("changed", _schedule_refresh)
	_workshop.connect("feedback", _show_feedback)
	_workshop.connect("save_status_changed", _show_save_status)
	if _workshop.has_signal("imported"):
		_workshop.connect("imported", _on_imported)
	_show_save_status(_workshop.save_status)
	if is_node_ready():
		_refresh()

func _ready() -> void:
	layer = 12
	_theme = _make_theme()
	var surface := Control.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.theme = _theme
	add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_bar(surface)
	_build_hint(surface)
	_build_overlay(surface)
	_build_toast(surface)
	_build_recovery(surface)
	set_action(_action_label, _action_callback)
	set_context_hint(_context_hint_text)
	_refresh()
	if OS.has_feature("web"):
		_qa_callback = JavaScriptBridge.create_callback(_qa_hook)
		JavaScriptBridge.get_interface("window").__trial_hud = _qa_callback

## Test aid for browser QA, like window.__trial_*: window.__trial_hud(command, argument) answers in
## window.__trial_hud_out (JSON). It only reports, except "open", which opens a tab of the menu.
##   "controls": the menu's rows with an id and its tabs: {id, kind, text, disabled, popup,
##               rect [x, y, w, h] in window pixels, and for a picker with its list open, list {rect, items}};
##   "view":     {scroll, max, rect} of the list, the note under it (the menu's last message) and the tab open;
##   "hud":      the world screen's own controls shown (action, bag, bar, torch, garden, hint card, save state);  "open": opens the tab named by the argument.
##   "relations": the relation menu (LIFE AND RELATIONS) when open: {title, text, card, buttons [{text, disabled, rect}]},
##               or null;
##   "residents": residents standing outdoors on the world map now: [{id, x, y, walk}] in world units; walk is the
##                walk frame shown ({row, column}) or {} (standing picture or painted figure);
##   "names": building names drawn now: [{text, x, y, below}] (x, y the baseline centre in window px; below when
##            moved under the building to stay readable); "props": village life props drawn ([{id, x, y}], window px).
var _qa_callback: JavaScriptObject

func _qa_hook(args: Array) -> void:
	var command := str(args[0]) if args.size() > 0 else ""
	var out: Variant = null
	var to_window := get_viewport().get_final_transform()
	var rect_of := func(c: Control) -> Array:
		var r: Rect2 = to_window * c.get_global_rect()
		return [r.position.x, r.position.y, r.size.x, r.size.y]
	match command:
		"open":
			open_tab(str(args[1]) if args.size() > 1 else "")
			out = is_workshop_open()
		"controls":
			var list: Array = []
			for id: String in _buttons_by_id:
				var c: Control = _buttons_by_id[id]
				if is_instance_valid(c) and c.is_visible_in_tree():
					var entry := {"id": id, "kind": c.get_class(), "text": str(c.get("text")) if c.get("text") != null else "",
						"disabled": bool(c.get("disabled")) if c is BaseButton else false,
						"popup": c.get_popup().visible if c is OptionButton else false, "rect": rect_of.call(c)}
					if c is OptionButton and c.get_popup().visible:
						var popup: PopupMenu = c.get_popup()
						var area: Rect2 = to_window * Rect2(Vector2(popup.position), Vector2(popup.size))
						entry.list = {"rect": [area.position.x, area.position.y, area.size.x, area.size.y], "items": popup.item_count}
					list.append(entry)
			for i in _tab_buttons.size():
				if _tab_buttons[i].is_visible_in_tree():
					list.append({"id": "tab:" + TABS[i], "kind": "Button", "text": TABS[i], "disabled": false, "popup": false, "rect": rect_of.call(_tab_buttons[i])})
			out = list
		"close":
			out = rect_of.call(_close_button) if _close_button.is_visible_in_tree() else null
		"labels":
			out = []
			if visible and is_workshop_open():
				for label: Label in _rows.find_children("*", "Label", true, false):
					out.append(label.text)
		"view":
			out = {"scroll": _scroll.scroll_vertical, "max": _scroll.get_v_scroll_bar().max_value - _scroll.get_v_scroll_bar().page,
				"rect": rect_of.call(_scroll), "redraws": redraw_stats, "note": _panel_note.text, "tab": _active_tab if is_workshop_open() else -1}
		"hud":
			var shown: Array = []
			for pair: Array in [["action", _action], ["bag", _inventory_button], ["bar", _bar], ["torch", _torch], ["garden", _garden], ["hint", _hint_card], ["save", _save_indicator]]:
				var c: Control = pair[1]
				if is_instance_valid(c) and c.is_visible_in_tree():
					shown.append({"id": pair[0], "rect": rect_of.call(c), "text": str(c.get("text")) if c.get("text") != null else ""})
			out = shown
		"relations":
			var menu: Control = get_tree().root.find_child("RelationMenu", true, false)
			if menu != null and menu.visible:
				var buttons: Array = []
				for b: Button in menu._choices.get_children():
					if not b.is_queued_for_deletion():
						buttons.append({"text": b.text, "disabled": b.disabled, "rect": rect_of.call(b)})
				out = {"title": menu._title.text, "text": menu._text.text, "card": menu._card.text if menu._card.visible else "", "buttons": buttons}
		"residents":
			out = []
			var layer: Node = get_tree().root.find_child("Residents", true, false)
			if layer != null and layer.has_method("outdoors"):
				for r: Dictionary in layer.outdoors():
					out.append({"id": r.id, "x": (r.at as Vector2).x, "y": (r.at as Vector2).y, "walk": layer.walk_frame(str(r.id))})
		"names", "props":
			out = []
			var objects: Node = get_tree().root.find_child("Objects", true, false)
			if objects != null and objects.has_method("name_spot"):
				var to_px: Transform2D = to_window * objects.names.get_global_transform_with_canvas()
				if command == "names":
					for i in objects._occluders.size():
						var spot: Vector2 = objects.name_spot(i)
						if spot.is_finite():
							var p: Vector2 = to_px * spot
							out.append({"text": objects._occluders[i].name[1], "x": p.x, "y": p.y, "below": spot != objects._occluders[i].name[0]})
				else:
					for prop: Dictionary in objects.life_props:
						var p: Vector2 = to_px * (prop.foot as Vector2)
						out.append({"id": prop.id, "x": p.x, "y": p.y})
	JavaScriptBridge.get_interface("window").__trial_hud_out = JSON.stringify(out)

func open_workshop() -> void:
	_open(false)

func open_inventory() -> void:
	_open(true)

func open_expedition_notebook(region: String) -> void:
	_notebook_region = region
	_open(true)
	if not is_workshop_open():
		_notebook_region = ""

## Opens the workshop menu on a tab by name: "craft" (huts and recipes), "village", "mining", ...
func open_tab(tab: String) -> void:
	var index: int = {"mining": TAB_MINING, "craft": TAB_CRAFT, "sell": TAB_SELL, "workers": TAB_WORKERS,
		"research": TAB_RESEARCH, "delivery": TAB_DELIVERY, "village": TAB_VILLAGE, "save": TAB_SAVE}.get(tab, TAB_INVENTORY)
	open_workshop()
	if not is_workshop_open():
		return
	_active_tab = index
	_tab_buttons[index].set_pressed_no_signal(true)
	_scroll.scroll_vertical = 0
	_rendered_tab = -1 # start at the top, not at the place kept from the last drawing
	_refresh(true)

func toggle_workshop() -> void:
	if is_workshop_open():
		close_workshop()
	else:
		open_workshop()

func close_workshop() -> void:
	if not is_workshop_open():
		return
	_overlay.hide()
	_bar.show()
	_save_indicator.show()
	_update_hint()
	_action.visible = not _action_label.is_empty() and not _world_controls_hidden
	_torch.visible = _torch_callback.is_valid() and not _world_controls_hidden
	_garden.visible = not _garden.text.is_empty() and not _world_controls_hidden
	_context_hint.visible = not _context_hint_text.is_empty() and not _world_controls_hidden
	_place_action_detail()
	_notebook_region = ""
	closed.emit()

func is_workshop_open() -> bool:
	return is_instance_valid(_overlay) and _overlay.visible

## While a resident's dialog window is open the world's own action button, key hint, garden and torch buttons
## are hidden (they would sit on top of the window); they come back as they were when it closes.
var _world_controls_hidden := false

func set_world_controls_hidden(hidden: bool) -> void:
	if hidden == _world_controls_hidden:
		return
	_world_controls_hidden = hidden
	if not is_instance_valid(_action):
		return
	_action.visible = _world_controls_shown() and not _action_label.is_empty()
	_torch.visible = _world_controls_shown() and _torch_callback.is_valid()
	_garden.visible = _world_controls_shown() and not _garden.text.is_empty()
	_context_hint.visible = _world_controls_shown() and not _context_hint_text.is_empty()
	_place_action_detail()

func _world_controls_shown() -> bool:
	return not is_workshop_open() and not _world_controls_hidden

func set_action(label: String, callback: Callable = Callable()) -> void:
	_action_label = label
	_action_callback = callback
	_action_head = label
	_action_rest = ""
	if is_instance_valid(_action):
		var font := _action.get_theme_font("font")
		var room := ACTION_WIDTH - 12.0
		var cut := label.find(" · ")
		if cut > 0 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, _action.get_theme_font_size("font_size")).x > room:
			_action_head = label.substr(0, cut)
			_action_rest = label.substr(cut + 3)
		_action.text = _action_head
		_action.visible = not label.is_empty() and _world_controls_shown()
		_action_detail.text = _action_rest
		_place_action_detail()

## What the action button shows for `label` (the action alone when its cost went to the detail line).
func action_text_for(label: String) -> String:
	return _action_head if label == _action_label else label

## The detail line sits over the key hint, or over the garden button while that is shown; it grows upward.
func _place_action_detail() -> void:
	if not is_instance_valid(_action_detail):
		return
	_action_detail.offset_bottom = -94.0 if _garden.visible else -58.0
	_action_detail.offset_top = _action_detail.offset_bottom - 1.0
	_action_detail.visible = not _action_rest.is_empty() and _action.visible

## Shows the garden button with `label` ("" hides it); pressing it calls `callback`.
func set_garden(label: String, callback: Callable = Callable()) -> void:
	_garden_callback = callback
	if is_instance_valid(_garden):
		_garden.text = label
		_garden.visible = not label.is_empty() and _world_controls_shown()
		_place_action_detail()

## Shows the torch button on touch screens while `callback` is valid (the world map), hides it otherwise.
func set_torch(callback: Callable) -> void:
	_torch_callback = callback if DisplayServer.is_touchscreen_available() else Callable()
	if is_instance_valid(_torch):
		_torch.visible = _torch_callback.is_valid() and _world_controls_shown()

func set_context_hint(message: String) -> void:
	# the key hint names the action as the button does (its cost is on the line above)
	if not _action_rest.is_empty() and message.ends_with(_action_label):
		message = message.substr(0, message.length() - _action_label.length()) + _action_head
	_context_hint_text = message
	if is_instance_valid(_context_hint):
		_context_hint.text = message
		_context_hint.visible = not message.is_empty() and _world_controls_shown()

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not is_instance_valid(_workshop) or _workshop.input_frozen():
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var editing_save := is_instance_valid(_save_input) and get_viewport().gui_get_focus_owner() == _save_input
	if key.physical_keycode == KEY_I and not editing_save:
		if is_workshop_open():
			close_workshop()
		else:
			open_inventory()
		get_viewport().set_input_as_handled()
	elif key.is_action_pressed("ui_cancel") and is_workshop_open():
		close_workshop()
		get_viewport().set_input_as_handled()

func _open(only_inventory: bool) -> void:
	if not is_node_ready() or not is_instance_valid(_workshop) or _workshop.input_frozen():
		return
	_active_tab = TAB_INVENTORY
	_title.text = "가방" if only_inventory else "공방"
	_panel_note.text = ""
	for index in range(_tab_buttons.size()):
		_tab_buttons[index].visible = not only_inventory or index in [TAB_INVENTORY, TAB_SAVE]
	_bar.hide()
	_hint_card.hide()
	_save_indicator.hide()
	_action.hide()
	_action_detail.hide()
	_torch.hide()
	_garden.hide()
	_context_hint.hide()
	_toast.hide()
	_overlay.show()
	_tab_buttons[0].set_pressed_no_signal(true)
	_scroll.scroll_vertical = 0
	_rendered_tab = -1 # start at the top, not at the place kept from the last drawing
	_refresh(true)

## The action button's width (it keeps it whatever the label).
const ACTION_WIDTH := 104.0

## The "다음 할 일" card (web #nextHint in the world view): what to do next, at the top left next to the map, while
## the menu is closed. It fades while the player walks under it (web td-hint-under / td-hint-near).
var _hint_card: PanelContainer
var _hint_text: Label

func _build_hint(surface: Control) -> void:
	_hint_card = PanelContainer.new()
	_hint_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.add_child(_hint_card)
	_hint_card.position = Vector2(84, 5)
	_hint_card.custom_minimum_size = Vector2(186, 0)
	_hint_card.size = Vector2(186, 0)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation", 1)
	_hint_card.add_child(lines)
	var title := _label("다음 할 일", 9)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_color_override("font_color", Color("f1c577"))
	lines.add_child(title)
	_hint_text = _label("", 9)
	_hint_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_text.max_lines_visible = 3
	_hint_text.custom_minimum_size.x = 178
	lines.add_child(_hint_text)
	_hint_card.hide()

func _update_hint() -> void:
	var hint: String = str(_workshop.call("next_hint")) if _workshop.has_method("next_hint") else ""
	if hint != _hint_text.text:
		_hint_text.text = hint
		_hint_card.reset_size()
	_hint_card.visible = not hint.is_empty() and not is_workshop_open() and not _workshop.input_frozen() \
		and not _hint_over_room()

## Inside the house the slice's room picture fills the 480x270 view (at 960x540 and 568x320 alike), so the card
## would sit on the bed: the next step is outdoors anyway, so it waits until the player is back outside.
func _hint_over_room() -> bool:
	if not preload("res://scripts/lab/gfx_lab.gd").slice():
		return false
	var walker: Variant = _workshop.get("player")
	var node: Node = walker if walker is Node and is_instance_valid(walker) else null
	while node != null:
		if node.scene_file_path == "res://scenes/world/house.tscn":
			return true
		node = node.get_parent()
	return false

func _process(_delta: float) -> void:
	if _hint_card == null or not _hint_card.visible or not is_instance_valid(_workshop):
		return
	var walker: Variant = _workshop.get("player")
	var alpha := 1.0
	if walker is Node2D and is_instance_valid(walker) and (walker as Node2D).is_inside_tree():
		var at: Vector2 = (walker as Node2D).get_global_transform_with_canvas().origin
		var area := _hint_card.get_global_rect()
		if area.grow(6).has_point(at):
			alpha = 0.15
		elif area.grow(40).has_point(at):
			alpha = 0.5
	_hint_card.modulate.a = move_toward(_hint_card.modulate.a, alpha, 0.1)

func _build_bar(surface: Control) -> void:
	_save_indicator = _label("", 10)
	_save_indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_save_indicator.add_theme_color_override("font_outline_color", Color("211c18"))
	_save_indicator.add_theme_constant_override("outline_size", 4)
	surface.add_child(_save_indicator)
	_save_indicator.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_save_indicator.offset_left = -200
	_save_indicator.offset_right = -5
	_save_indicator.offset_top = 4
	_bar = PanelContainer.new()
	surface.add_child(_bar)
	_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_bar.offset_left = -109
	_bar.offset_top = 21
	_bar.offset_right = -5
	var contents := HBoxContainer.new()
	contents.add_theme_constant_override("separation", 4)
	_bar.add_child(contents)
	_gold = _label("", 10)
	_gold.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contents.add_child(_gold)
	_inventory_button = _button("가방", open_inventory)
	_inventory_button.tooltip_text = "가방 열기 (I)"
	_inventory_button.custom_minimum_size = Vector2(33, 20)
	contents.add_child(_inventory_button)
	_action = _button("", _activate_context)
	surface.add_child(_action)
	_garden = _button("", func() -> void: if _garden_callback.is_valid(): _garden_callback.call())
	_garden.hide()
	surface.add_child(_garden)
	_garden.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	# above the key hint line (-57..-40), so "[Q] 다음 장식" never sits on "E · 정원 ..." on a short screen
	_garden.offset_left = -164
	_garden.offset_top = -90
	_garden.offset_right = -8
	_garden.offset_bottom = -60
	_torch = _button("횃불", func() -> void: if _torch_callback.is_valid(): _torch_callback.call())
	_torch.hide()
	surface.add_child(_torch)
	_torch.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_torch.offset_left = -164
	_torch.offset_top = -38
	_torch.offset_right = -116
	_torch.offset_bottom = -8
	_action.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_action.offset_left = -8 - ACTION_WIDTH
	_action.offset_top = -38
	_action.offset_right = -8
	_action.offset_bottom = -8
	# a fixed size: a long label never pushes it off the screen (set_action keeps the text short)
	_action.clip_text = true
	_action.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_action.custom_minimum_size = Vector2(ACTION_WIDTH, 0)
	_context_hint = _label("", 10)
	_context_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_context_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_context_hint.add_theme_constant_override("outline_size", 4)
	_context_hint.add_theme_color_override("font_outline_color", Color("211c18"))
	surface.add_child(_context_hint)
	_context_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_context_hint.offset_left = -177
	_context_hint.offset_top = -57
	_context_hint.offset_right = -8
	_context_hint.offset_bottom = -40
	_action_detail = _label("", 10)
	_action_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_action_detail.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_action_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_detail.add_theme_color_override("font_color", Color("f1c577"))
	_action_detail.add_theme_constant_override("outline_size", 4)
	_action_detail.add_theme_color_override("font_outline_color", Color("211c18"))
	surface.add_child(_action_detail)
	_action_detail.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_action_detail.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_action_detail.offset_left = -228
	_action_detail.offset_right = -8
	_action_detail.hide()

func _build_overlay(surface: Control) -> void:
	_overlay = ColorRect.new()
	_overlay.color = Color(0.04, 0.05, 0.06, 0.64)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.hide()
	surface.add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color("292521"), Color("9e7956"), 8))
	_overlay.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 12
	panel.offset_top = 10
	panel.offset_right = -12
	panel.offset_bottom = -10
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 5)
	panel.add_child(layout)
	var header := HBoxContainer.new()
	layout.add_child(header)
	_title = _label("공방", 15)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_panel_save_indicator = _label("", 9)
	header.add_child(_panel_save_indicator)
	_panel_gold = _label("", 11)
	_panel_gold.add_theme_color_override("font_color", Color("f1c577"))
	header.add_child(_panel_gold)
	_close_button = _button("닫기", close_workshop)
	_close_button.tooltip_text = "공방 메뉴 닫기 (Esc)"
	_close_button.custom_minimum_size.x = 44
	header.add_child(_close_button)
	_tabs = HBoxContainer.new()
	layout.add_child(_tabs)
	var group := ButtonGroup.new()
	for index in range(TABS.size()):
		var tab_button := _button(TABS[index], _select_tab.bind(index))
		tab_button.toggle_mode = true
		tab_button.button_group = group
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tab_buttons.append(tab_button)
		_tabs.add_child(tab_button)
	_scroll = ScrollContainer.new()
	_scroll.follow_focus = true
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 4)
	_scroll.add_child(_rows)
	_panel_note = _label("", 10)
	_panel_note.add_theme_color_override("font_color", Color("f1c577"))
	_panel_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	layout.add_child(_panel_note)

func _build_toast(surface: Control) -> void:
	_toast = PanelContainer.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.hide()
	surface.add_child(_toast)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.offset_left = -143
	_toast.offset_right = 143
	_toast.offset_top = -65
	_toast.offset_bottom = -43
	_toast_text = _label("", 10)
	_toast_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_toast.add_child(_toast_text)
	_toast_timer = Timer.new()
	_toast_timer.one_shot = true
	_toast_timer.timeout.connect(_toast.hide)
	add_child(_toast_timer)

func _activate_context() -> void:
	if _action_callback.is_valid():
		_action_callback.call()

func _select_tab(index: int) -> void:
	if _active_tab == index:
		return
	_active_tab = index
	_scroll.scroll_vertical = 0
	_rendered_tab = -1 # start at the top, not at the place kept from the last drawing
	_refresh(true)

func _schedule_refresh() -> void:
	if not is_node_ready() or _refresh_pending:
		return
	_refresh_pending = true
	_refresh.call_deferred()

func _refresh(force := false) -> void:
	_refresh_pending = false
	if not is_instance_valid(_workshop):
		return
	# With the panel closed only the gold line shows: read it alone. (The full snapshot works out every tab,
	# the next craft hut's spot among them, and this runs on every change of the game.)
	_gold.text = format_quantity(float(_workshop.get("state").get("gold", 0))) + " G"
	_panel_gold.text = _gold.text
	if not is_workshop_open():
		_update_hint()
		return
	var state: Dictionary = _workshop.call("snapshot")
	var gold := float(state.get("gold", 0))
	if _active_tab == TAB_SAVE and is_instance_valid(_save_input):
		return
	var focused := get_viewport().gui_get_focus_owner()
	var popup_open := false
	for picker in _worker_pickers:
		if is_instance_valid(picker) and picker.get_popup().visible:
			popup_open = true
	var resources: Array = state.get("resources", [])
	var recipes: Array = state.get("recipes", [])
	var products: Array = state.get("products", [])
	var inventory: Dictionary = state.get("inventory", {})
	var next_key := _panel_key(state, inventory, recipes, gold)
	if not force and next_key == _render_key:
		return
	_render_key = next_key
	_stale_rows = false
	var focused_row := ""
	if is_instance_valid(focused) and focused.has_meta("row_id"):
		focused_row = str(focused.get_meta("row_id"))
	var scroll_position := _scroll.scroll_vertical
	# A new tab (or the save tab, which keeps its own text) is drawn anew; a redraw of the same tab keeps every row
	# whose shape did not change and only updates its values (see _reconcile_rows).
	var full := _active_tab != _rendered_tab or _active_tab == TAB_SAVE
	# Where the player is working, to put it back at the same place on screen once the list is drawn again.
	var anchor := {} if full else _view_anchor(focused)
	_rendered_tab = _active_tab
	var live := _rows
	if full:
		for child in _rows.get_children():
			_rows.remove_child(child)
			child.queue_free()
	else:
		_rows = VBoxContainer.new() # drawn here, outside the tree, then compared with what is shown
	_save_input = null
	_buttons_by_id.clear()
	_worker_pickers.clear()
	var automation: Dictionary = state.get("automation", {})
	_names.clear()
	for item in resources + products + recipes:
		var id := _item_id(item)
		_names[id] = str(item.get("name", id))
		var output := str(item.get("output", id))
		if output != id and not _names.has(output):
			_names[output] = _names[id]
	match _active_tab:
		TAB_INVENTORY:
			if _notebook_region.is_empty():
				_render_inventory(inventory)
			_render_expedition_notebook(state)
			_render_ore_reference()
			_render_frontier_compass()
			if not _notebook_region.is_empty():
				_render_inventory(inventory)
			if not _log.is_empty():
				_rows.add_child(_label("기록", 12))
				for line in _log:
					var entry := _label(line, 10)
					entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					entry.add_theme_color_override("font_color", MUTED)
					_rows.add_child(entry)
		TAB_MINING: _render_mining(state.get("mining", {}), str(state.get("hint", "")), inventory, gold)
		TAB_CRAFT:
			var auto_unlocked := bool(state.get("completed_research", {}).get("autoCraftDevice", false))
			_render_huts(state.get("huts", {}), recipes, inventory, gold, auto_unlocked, state.get("variants", []))
			_render_upgrades(state.get("upgrades", []).filter(func(u: Dictionary) -> bool: return u.id in ["hq_level", "craft_facility"]), inventory, gold)
			_render_recipes(recipes, inventory, automation, auto_unlocked)
			_render_variants(state.get("variants", []), inventory)
		TAB_SELL: _render_sales(resources, products, recipes, inventory, automation, gold)
		TAB_WORKERS:
			_render_workers(state.get("workers", []), state.get("worker_details", []), resources, gold, int(state.get("worker_cap", 0)), str(state.get("last_pull", "")))
		TAB_RESEARCH:
			_render_tunnel(state.get("tunnel", {}), state.get("completed_research", {}), inventory, gold)
			if state.has("tech"):
				_render_tech(state.tech, state.get("research", []), inventory, gold)
			else:
				_render_research(state.get("research", []), state.get("completed_research", {}), inventory, gold)
		TAB_DELIVERY: _render_deliveries(state.get("deliveries", state.get("delivery_offers", [])), int(state.get("reputation", 0)),
			state.get("companies", {}), recipes, float(state.get("multiplier", 1.0)))
		TAB_VILLAGE:
			_render_village(state.get("village", {}), inventory, gold)
			_render_garden(state.get("garden", {}))
		TAB_SAVE:
			_render_save()
			_render_sound() # below the save actions, so they stay where they were
	if _rows.get_child_count() == 0:
		_rows.add_child(_label("가방에 아이템이 없어요." if _active_tab == TAB_INVENTORY else "지금 가능한 항목이 없어요.", 11))
	redraw_stats.redraws += 1
	if full:
		redraw_stats.full += 1
		redraw_stats.added += _rows.get_child_count()
	else:
		var fresh := _rows
		_rows = live
		# While a press is held or a popup is open, only values change: the pressed control and the popup's picker
		# stay the same objects. Rows to add, take out or rebuild wait for the release (or the popup to close).
		_reconcile_rows(live, fresh, _pointer_down or popup_open or not _drag.is_empty(), focused)
		fresh.free()
		if _stale_rows:
			_render_key = "" # draw again once the press, the popup or the typing is over
	_index_rows()
	# Rows above can grow or shrink (a hut's new switch, a bottleneck line), and the containers would only lay the
	# new rows out later in the frame. Lay them out now and scroll so the anchored control is where it was: the
	# control under the pointer stays under it, so a click meant for it cannot land on another row.
	_layout_rows_now()
	_scroll.scroll_vertical = scroll_position
	var anchored: Control = _buttons_by_id.get(str(anchor.get("id", "")))
	if is_instance_valid(anchored):
		var now := anchored.get_global_rect().position.y - _scroll.get_global_rect().position.y
		_scroll.scroll_vertical = scroll_position + roundi(now - float(anchor.offset))
	# Focus goes back to the same control without moving the list: the scroll container follows focus, and it
	# scrolled the list away under the pointer (to a control measured before the rows were laid out, or to one
	# the player had scrolled off screen). A control kept by the redraw still has it.
	var previous: Control = _buttons_by_id.get(focused_row)
	if is_instance_valid(previous) and not previous.has_focus() and not (previous is BaseButton and previous.disabled):
		_scroll.follow_focus = false
		previous.grab_focus()
		_scroll.follow_focus = true

## The controls with an id (buttons, switches, pickers, fields) and the pickers, as the list shows them now.
func _index_rows() -> void:
	_buttons_by_id.clear()
	_worker_pickers.clear()
	for c in _rows.find_children("*", "Control", true, false):
		if c.is_queued_for_deletion():
			continue
		if c.has_meta("row_id"):
			_buttons_by_id[str(c.get_meta("row_id"))] = c
		if c is OptionButton:
			_worker_pickers.append(c)

## Brings the shown rows (live) in line with the freshly drawn ones (fresh). Rows are matched in order by their id
## (or title). A matched row of the same shape is kept and gets the new values (texts, availability, choices), so
## a control being pressed, a picker's open popup, focus and typing survive the redraw; a row whose shape changed
## is replaced, new rows are put in and rows that are gone taken out. With `hold` (a press or a popup) nothing is
## put in, taken out or replaced: that waits for the next redraw. A row holding the field being typed in is never
## replaced or taken out.
func _reconcile_rows(live: Container, fresh: Container, hold: bool, focused: Control) -> void:
	var olds := live.get_children()
	var news := fresh.get_children()
	var old_keys := olds.map(_row_key)
	var i := 0
	for n: Control in news:
		var key := _row_key(n)
		var j := old_keys.find(key, i)
		if j < 0:
			if hold:
				_stale_rows = true
				continue
			var before: Node = olds[i] if i < olds.size() else null
			fresh.remove_child(n)
			live.add_child(n)
			if before != null and before.get_parent() == live:
				live.move_child(n, before.get_index())
			redraw_stats.added += 1
			continue
		for k in range(i, j):
			_take_out_row(live, olds[k], hold, focused)
		var o: Control = olds[j]
		if _same_shape(o, n):
			_patch(o, n)
			redraw_stats.patched += 1
		elif hold or _holds_typing(o, focused):
			_stale_rows = true
		else:
			var at := o.get_index()
			fresh.remove_child(n)
			live.add_child(n)
			live.move_child(n, at)
			live.remove_child(o)
			o.queue_free()
			redraw_stats.added += 1
			redraw_stats.removed += 1
		i = j + 1
	for k in range(i, olds.size()):
		_take_out_row(live, olds[k], hold, focused)

func _take_out_row(live: Container, row: Node, hold: bool, focused: Control) -> void:
	if hold or _holds_typing(row, focused):
		_stale_rows = true
		return
	live.remove_child(row)
	row.queue_free()
	redraw_stats.removed += 1

func _holds_typing(row: Node, focused: Control) -> bool:
	return (focused is LineEdit or focused is TextEdit) and (row == focused or row.is_ancestor_of(focused))

## A row's identity across redraws: its first control's id, else its first text.
func _row_key(row: Node) -> String:
	if row.has_meta("row_id"):
		return "#" + str(row.get_meta("row_id"))
	for c in row.find_children("*", "Control", true, false):
		if c.has_meta("row_id"):
			return "~" + str(c.get_meta("row_id"))
	if row is Label:
		return "L:" + row.text
	for c in row.find_children("*", "Label", true, false):
		return row.get_class() + ":" + c.text
	return row.get_class()

## Same kinds of controls in the same places, with the same ids and the same choices offered.
func _same_shape(a: Node, b: Node) -> bool:
	if a.get_class() != b.get_class() or a.get_meta_list() != b.get_meta_list():
		return false
	for m in a.get_meta_list():
		if a.get_meta(m) != b.get_meta(m):
			return false
	if a is OptionButton:
		if a.item_count != b.item_count:
			return false
		for k in a.item_count:
			if a.get_item_text(k) != b.get_item_text(k):
				return false
	var ac := a.get_children()
	var bc := b.get_children()
	if ac.size() != bc.size():
		return false
	for k in ac.size():
		if not _same_shape(ac[k], bc[k]):
			return false
	return true

## Gives a kept control the values of its freshly drawn twin. A field being typed in keeps its text, a picker
## with its popup open keeps its choice.
func _patch(a: Node, b: Node) -> void:
	if a is Label:
		if a.text != b.text:
			a.text = b.text
		if b.has_theme_color_override("font_color"):
			a.add_theme_color_override("font_color", b.get_theme_color("font_color"))
		elif a.has_theme_color_override("font_color"):
			a.remove_theme_color_override("font_color")
	elif a is OptionButton:
		a.disabled = b.disabled
		if not a.get_popup().visible and a.selected != b.selected:
			a.select(b.selected)
	elif a is BaseButton:
		if a.text != b.text:
			a.text = b.text
		a.disabled = b.disabled
		a.tooltip_text = b.tooltip_text
		if a.toggle_mode and a.button_pressed != b.button_pressed:
			a.set_pressed_no_signal(b.button_pressed)
	elif a is LineEdit:
		if not a.has_focus() and a.text != b.text:
			a.text = b.text
	var ac := a.get_children()
	var bc := b.get_children()
	for k in ac.size():
		_patch(ac[k], bc[k])

## The control to keep in place across a redraw, as {id, offset from the top of the list view}: the row under the
## pointer, else the focused control, else the first row on screen. {} when there is none.
func _view_anchor(focused: Control) -> Dictionary:
	# The scroll container moves the list to a new scroll value only later in the frame: measured before that, a
	# wheel turn or a drag of the scroll bar just made would be undone by this redraw. Place the list first.
	_scroll.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var view := _scroll.get_global_rect()
	var pointer := _pointer
	var picks: Array[Control] = []
	if view.has_point(pointer):
		for card in _rows.get_children():
			if card is Control and card.get_global_rect().has_point(pointer):
				picks.append(_row_control(card, pointer))
	if is_instance_valid(focused) and focused.has_meta("row_id") and _rows.is_ancestor_of(focused):
		picks.append(focused)
	for card in _rows.get_children():
		if card is Control and card.get_global_rect().end.y > view.position.y:
			picks.append(_row_control(card, Vector2(INF, INF)))
			break
	for c in picks:
		if is_instance_valid(c) and _buttons_by_id.get(str(c.get_meta("row_id", ""))) == c:
			return {"id": str(c.get_meta("row_id")), "offset": c.get_global_rect().position.y - view.position.y}
	return {}

func _input(event: InputEvent) -> void:
	if _cancelling_press:
		return
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		_pointer = event.position
	if not is_workshop_open():
		_pointer_down = false
		_drag = {}
		return
	# Touch reaches the menu as mouse events too (emulated from the finger), so one path serves both.
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_pointer_down = true
			_drag = {"from": button.position, "scroll": _scroll.scroll_vertical, "active": false} if _can_swipe_from(button.position) else {}
		else:
			_pointer_down = false
			var swiped := bool(_drag.get("active", false))
			_drag = {}
			if swiped:
				get_viewport().set_input_as_handled() # the end of a swipe is not a tap
			if _stale_rows:
				_schedule_refresh()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and not _drag.is_empty():
		var moved: Vector2 = motion.position - _drag.from
		if not _drag.active and absf(moved.y) >= DRAG_START and absf(moved.y) > absf(moved.x):
			_drag.active = true
			_cancel_press.call_deferred()
		if _drag.active:
			_scroll.scroll_vertical = int(_drag.scroll) - roundi(moved.y)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and bool(_drag.get("active", false)):
		get_viewport().set_input_as_handled()

## A swipe can start on a card, its texts, buttons and pickers, but not on the scroll bar (dragged as it is) or in a
## text field (where dragging selects text), and not while a picker's list is open.
func _can_swipe_from(at: Vector2) -> bool:
	if not _scroll.get_global_rect().has_point(at):
		return false
	var bar := _scroll.get_v_scroll_bar()
	if bar.visible and bar.get_global_rect().has_point(at):
		return false
	for picker in _worker_pickers:
		if is_instance_valid(picker) and picker.get_popup().visible:
			return false
	for c in _rows.find_children("*", "Control", true, false):
		if (c is LineEdit or c is TextEdit) and c.is_visible_in_tree() and c.get_global_rect().has_point(at):
			return false
	return true

## Once a press turned into a swipe, whatever it started on must not act: it gets the pointer leaving and the
## button let go away from it, as if the finger had slid off it. (Buttons act on release and pickers open on
## release, so nothing has happened yet.)
func _cancel_press() -> void:
	_cancelling_press = true
	var away := Vector2(-4096, -4096)
	var leave := InputEventMouseMotion.new()
	leave.position = away
	leave.global_position = away
	leave.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(leave, true)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = away
	release.global_position = away
	get_viewport().push_input(release, true)
	_cancelling_press = false

## A card's control with an id: the one at the point if there is one, else its first.
func _row_control(card: Control, point: Vector2) -> Control:
	var first: Control = null
	for c in card.find_children("*", "Control", true, false):
		if not c.has_meta("row_id"):
			continue
		if c.get_global_rect().has_point(point):
			return c
		if first == null:
			first = c
	return first

## Containers lay their children out at the end of the frame; this does it at once. The first pass gives every row
## its width; wrapped labels then measure their height for that width (their cached minimum sizes, and their
## containers', are only refreshed later in the frame, so they are dropped here), and the second pass places the
## rows with those heights.
func _layout_rows_now() -> void:
	_sort_now(_scroll)
	for c in _rows.find_children("*", "Control", true, false):
		c.update_minimum_size()
	_rows.update_minimum_size()
	_sort_now(_scroll)
	# The scroll range takes the list's height from the scroll container's own minimum size: refresh it too.
	_scroll.update_minimum_size()
	_scroll.get_combined_minimum_size()
	_scroll.notification(Container.NOTIFICATION_SORT_CHILDREN)

func _sort_now(node: Node) -> void:
	if node is Container:
		node.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child in node.get_children():
		if child is Control and child.visible:
			_sort_now(child)

func _panel_key(state: Dictionary, inventory: Dictionary, recipes: Array, gold: float) -> String:
	if _active_tab == TAB_WORKERS:
		return JSON.stringify([floorf(gold), state.get("workers", []), state.get("worker_details", []), state.get("resources", []), state.get("last_pull", ""), state.get("worker_cap", 0)])
	if _active_tab == TAB_DELIVERY:
		return JSON.stringify([state.get("reputation", 0), state.get("deliveries", state.get("delivery_offers", [])), state.get("companies", {}),
			_ship_choice, floorf(float(state.get("gold", 0)))])
	var visible_quantities := {}
	for id in inventory:
		var quantity := floorf(float(inventory[id]))
		if quantity > 0.0:
			visible_quantities[id] = quantity
	# Inventory and sales show amounts as text, so they redraw when that text changes (0.5 → 0.6).
	var shown_quantities := {}
	for id in inventory:
		if float(inventory[id]) > 0.0:
			shown_quantities[id] = format_quantity(float(inventory[id]))
	var automation: Dictionary = state.get("automation", {})
	var completed: Dictionary = state.get("completed_research", {})
	match _active_tab:
		TAB_INVENTORY: return JSON.stringify([_workshop.state.get("frontier_samples", {}), shown_quantities, state.get("expedition_goals", []),
			state.get("expedition_stamps", []), state.get("historic_followup", {}), state.get("story_journal", []), _log.size(), _log.front() if not _log.is_empty() else ""])
		TAB_MINING: return JSON.stringify([state.get("mining", {}), state.get("hint", ""), floorf(gold)])
		TAB_CRAFT:
			var remaining := []
			for recipe in recipes:
				remaining.append(ceili(float(recipe.get("remaining", 0))))
			var huts: Array = []
			for hut: Dictionary in state.get("huts", {}).get("list", []):
				# Seconds left in tenths, like the web hut card; the rest only when it changes.
				var upgrade_gold := float(hut.get("upgrade", {}).get("gold", INF))
				huts.append([hut.id, hut.level, hut.recipe, hut.auto, hut.status, ceili(float(hut.progress) * 10.0), gold >= upgrade_gold])
			return JSON.stringify([visible_quantities, automation, completed, remaining, state.get("variants", []), huts, state.get("huts", {}).get("plan", {}), state.get("huts", {}).get("block", ""), state.get("upgrades", []), floorf(gold)])
		TAB_SELL: return JSON.stringify([shown_quantities, automation, gold])
		TAB_RESEARCH: return JSON.stringify([state.get("tunnel", {}), visible_quantities, completed, floorf(gold), state.get("tech", [])])
		TAB_VILLAGE: return JSON.stringify([_workshop.state.get("residents", {}), _workshop.state.get("completed_research", {}).get("bicycle", false), _workshop.state.get("guide_company", false), _workshop.state.get("travel_mode", "walk"), _workshop.vigor_level(), _workshop.state.has("rest"), _workshop.calendar_caption(), _workshop.state.get("village_life", {}), _workshop.state.active_seconds >= _workshop.state.get("village_life", {}).get("harvest_at", INF), visible_quantities, state.get("village", {}), state.get("garden", {}), floorf(gold)])
	return str(_active_tab)

func _render_expedition_notebook(state: Dictionary) -> void:
	var goals: Array = state.get("expedition_goals", [])
	var notes: Array = state.get("story_journal", [])
	if goals.is_empty() and notes.is_empty():
		return
	_rows.add_child(_label("탐사 수첩", 12))
	if not goals.is_empty():
		_rows.add_child(_label("다음 목표", 10))
		for goal: Dictionary in goals:
			if goal.region == _notebook_region:
				_add_row(goal.title, goal.local if not goal.local.is_empty() else goal.text)
		for goal: Dictionary in goals:
			if goal.region != _notebook_region:
				_add_row(goal.title, goal.text)
	var stamps: Array = state.get("expedition_stamps", [])
	if not stamps.is_empty():
		_add_row("탐사 인장 · %d/5" % stamps.size(), "  ·  ".join(PackedStringArray(stamps)))
	for note: Dictionary in notes:
		_add_row(note.title, note.text)
	var followup: Dictionary = state.get("historic_followup", {})
	if not followup.is_empty():
		var action := "" if followup.done else "돕기"
		_add_row(followup.title, followup.detail, action, "complete_historic_followup", "historic_followup")


## Reference value per raw ore, Blueprint B.2.1 v0.8.
const Ores := preload("res://scripts/world/frontier_ores.gd")
var _reference_ore_index := 0

func _render_frontier_compass() -> void:
	if _workshop.world.seeded.get("size") != 1024:
		return
	var destination := OptionButton.new()
	destination.add_item("목적지 선택")
	var zones: Array[String] = [""]
	for zone: String in _workshop.world.FRONTIER_NAMES:
		zones.append(zone)
		destination.add_item(_workshop.world.FRONTIER_NAMES[zone])
		var index := destination.item_count - 1
		if _workshop.state.get("compass_goal") == zone:
			destination.select(index)
	destination.set_meta("row_id", "frontier_compass")
	destination.item_selected.connect(_choose_compass.bind(zones))
	destination.get_popup().popup_hide.connect(_schedule_refresh)
	_rows.add_child(_label("나침반", 12))
	_rows.add_child(destination)

func _choose_compass(index: int, zones: Array[String]) -> void:
	_workshop.set_compass_goal(zones[index])

func _render_ore_reference() -> void:
	var selector := OptionButton.new()
	selector.tooltip_text = "원광 1개 기준 가치"
	var preview: bool = _workshop.world.seeded.get("size") == 1024
	var samples: Dictionary = _workshop.state.get("frontier_samples", {})
	var ores := Ores.VALUES.keys()
	for ore: String in ores:
		var checked := " · 기록됨" if samples.has(ore) else ""
		selector.add_item("%s · %d G%s" % [ore, Ores.VALUES[ore], checked])
	selector.select(_reference_ore_index)
	selector.set_meta("row_id", "ore_reference")
	selector.item_selected.connect(_choose_ore)
	selector.get_popup().popup_hide.connect(_schedule_refresh)
	_rows.add_child(_label("원광 도감 · %d/29" % samples.size() if preview else "원광 기준 가치", 12))
	_rows.add_child(selector)
	if not preview:
		return
	var record := _button("소지 표본 기록", _record_selected_ore)
	record.set_meta("row_id", "record_ore_sample")
	record.disabled = not _can_record_selected_ore()
	_rows.add_child(record)
	var sell := _button("선택 원광 판매", _sell_selected_ore)
	sell.set_meta("row_id", "sell_ore")
	sell.disabled = not _can_sell_selected_ore()
	_rows.add_child(sell)

func _choose_ore(index: int) -> void:
	_reference_ore_index = index
	var record: Button = _buttons_by_id.get("record_ore_sample")
	if is_instance_valid(record):
		record.disabled = not _can_record_selected_ore()
	var sell: Button = _buttons_by_id.get("sell_ore")
	if is_instance_valid(sell):
		sell.disabled = not _can_sell_selected_ore()

func _can_record_selected_ore() -> bool:
	var ore: String = Ores.VALUES.keys()[_reference_ore_index]
	return not _workshop.state.get("frontier_samples", {}).has(ore) and _workshop.state.inventory.get(Ores.inventory_id(ore), 0) >= 1.0

func _can_sell_selected_ore() -> bool:
	var ore: String = Ores.VALUES.keys()[_reference_ore_index]
	return _workshop.ore_sale_value(ore) > 0 and _workshop.state.inventory.get(Ores.inventory_id(ore), 0) >= 1.0

func _sell_selected_ore() -> void:
	_workshop.sell_ore(Ores.VALUES.keys()[_reference_ore_index])

func _record_selected_ore() -> void:
	_workshop.record_ore_sample(Ores.VALUES.keys()[_reference_ore_index])

func _render_inventory(inventory: Dictionary) -> void:
	for key in inventory:
		var quantity := float(inventory[key])
		if quantity > 0.0:
			_add_row(_name_for(str(key)), "%s개" % format_quantity(quantity))

## The original's fmt(): "0" for nothing, one decimal below 10 when fractional, else whole units with
## thousands separators. A 0.5 iron stays visible as "0.5" instead of rounding down to nothing.
@warning_ignore("integer_division")
static func format_quantity(value: float) -> String:
	if not is_finite(value) or value <= 0.0:
		return "0"
	if value < 10.0 and value != floorf(value):
		# toFixed(1) on the exact stored value, ties up (0.25 → "0.3", 9.96 → "10.0", 1.15 → "1.1").
		# value × 10 in floating point can round across the .x5 boundary, so this works in integers:
		# value = mantissa / 2^shift exactly, and tenths = floor((10·mantissa + 2^(shift-1)) / 2^shift).
		if value < 0.04:
			return "0.0"
		var mantissa := value
		var shift := 0
		while mantissa != floorf(mantissa):
			mantissa *= 2.0
			shift += 1
		var scale := 1 << shift
		var tenths := (int(mantissa) * 10 + scale / 2) / scale
		return "%d.%d" % [tenths / 10, tenths % 10]
	var whole := floorf(value)
	var digits := str(int(whole))
	if whole >= ExactJson.TWO_53:
		# Like Intl.NumberFormat: the shortest digits of the double, then zeros (int() would overflow).
		var shortest := ExactJson.shortest_digits(whole)
		digits = shortest[0] + "0".repeat(shortest[1])
	var grouped := ""
	while digits.length() > 3:
		grouped = "," + digits.substr(digits.length() - 3) + grouped
		digits = digits.substr(0, digits.length() - 3)
	return digits + grouped

const HUT_STATUS := {"noRecipe": "레시피를 선택하세요", "full": "목표 재고 도달 · 쉬는 중", "waiting": "대기 중"}

## The craft huts (web renderWorkshopBuild / renderWorkshops): a build button, then one card per hut with its
## recipe picker, a craft button, the upgrade and the automatic switch.
func _render_huts(huts: Dictionary, recipes: Array, inventory: Dictionary, gold: float, auto_unlocked: bool, variants: Array = []) -> void:
	if huts.is_empty() or not _workshop.has_method("build_hut"):
		return
	var list: Array = huts.get("list", [])
	_rows.add_child(_label("제작소 %d / %d곳" % [list.size(), int(huts.get("max", 0))], 12))
	var block := str(huts.get("block", ""))
	if block == "research":
		_rows.add_child(_label("제작소를 지으려면 연구 탭에서 \"제작소 건설\"을 연구하세요.", 10))
	elif block == "limit":
		_rows.add_child(_label("제작소를 더 지을 수 없어요. (최대 %d곳)" % int(huts.get("max", 0)), 10))
	else:
		var cost: Dictionary = huts.get("cost", {})
		var parts: Dictionary = cost.get("products", {})
		var details := "%s G" % format_quantity(float(cost.get("gold", 0)))
		if not parts.is_empty():
			details += " · " + _describe_items(parts)
		if block == "spot":
			details += " · 공방 주변에 빈 자리가 없어요"
		_add_row("제작소 짓기", details, "짓기", "build_hut", "build_hut", block.is_empty())
		if _workshop.world.seeded.get("size") == 1024:
			var plan: Dictionary = huts.get("plan", {})
			if plan.is_empty():
				_add_row("제작소 설계도", "자재는 시공할 때 사용해요.", "부지 표시", "plan_hut", "plan_hut")
			else:
				_add_row("제작소 설계도", "(%d, %d) · %s" % [plan.x, plan.y, details], "시공", "build_hut", "plan", block.is_empty())
			_add_row("위치 지정 건축", "공방 주변에서 바라보는 칸 · " + details, "시공", "build_hut", "nearby", block.is_empty())
	# web bottleneckHtml: which huts stand idle and what they lack
	if not list.is_empty():
		var idle: Array = huts.get("idle", [])
		if idle.is_empty():
			_rows.add_child(_label("모든 제작소가 일하고 있어요.", 10))
		else:
			var missing: Array = huts.get("missing", [])
			if not missing.is_empty():
				var names := PackedStringArray()
				for m: Dictionary in missing:
					names.append("%s (%d곳)" % [m.name, int(m.huts)])
				_rows.add_child(_label("가장 필요한 재료: " + ", ".join(names), 10))
			for w: Dictionary in idle:
				var why: String = {"noRecipe": "레시피를 정하지 않았어요", "waiting": "재료는 있지만 제작을 시작하지 않았어요",
					"full": "목표 재고에 도달해 쉬고 있어요"}.get(str(w.status), "")
				if str(w.status) == "blocked":
					var parts := PackedStringArray()
					for sh: Dictionary in w.shortages:
						parts.append("%s %d개 부족" % [_name_for(str(sh.id)), int(float(sh.need) - float(sh.have))])
					why = "%s — %s" % [_name_for(str(w.recipe)), ", ".join(parts)]
				var line := _label("제작소 %d: %s" % [int(w.number), why], 10)
				line.add_theme_color_override("font_color", MUTED)
				_rows.add_child(line)
	var options: Array = []
	for recipe in recipes:
		options.append(recipe)
	# Alternative recipes from finished studies can be chosen too (they make the same product).
	for v: Dictionary in variants:
		options.append({"id": v.id, "need": v.need, "variant_name": "%s(대체)" % v.name})
	for hut: Dictionary in list:
		var recipe_id := str(hut.recipe)
		var label: String = HUT_STATUS.get(str(hut.status), "")
		if str(hut.status) == "working":
			label = "제작 중... %.1f초" % float(hut.progress) if float(hut.progress) > 0.0 else ("자동 제작 중" if hut.auto else "대기 중")
		elif str(hut.status) == "blocked":
			label = "자동 제작 중 · 재료 부족" if hut.auto else "재료 부족"
		var title := "제작소 %d Lv.%d" % [int(hut.number), int(hut.level)]
		var row_id := "craft_hut:" + str(hut.id)
		var inputs: Dictionary = {}
		for recipe in options:
			if _item_id(recipe) == recipe_id:
				inputs = recipe.get("inputs", recipe.get("need", {}))
		var ready := not recipe_id.is_empty() and float(hut.progress) <= 0.0 and _has_items(inventory, inputs)
		var actions := _add_row(title, "위치 (%d, %d) · %s" % [int(hut.x), int(hut.y), label], "제작", "craft_hut", str(hut.id), ready)
		var picker := OptionButton.new()
		picker.custom_minimum_size = Vector2(96, 26)
		picker.add_item("레시피 없음")
		var keys := PackedStringArray([""])
		for recipe in options:
			var id := _item_id(recipe)
			if id == recipe_id or not bool(recipe.get("locked", false)):
				keys.append(id)
				picker.add_item(str(recipe.get("variant_name", _name_for(id))))
		picker.select(maxi(0, keys.find(recipe_id)))
		picker.disabled = float(hut.progress) > 0.0
		_pick_on_release(picker, keys)
		picker.item_selected.connect(_choose_hut_recipe.bind(str(hut.id), keys))
		picker.get_popup().popup_hide.connect(_schedule_refresh)
		picker.set_meta("row_id", row_id)
		_buttons_by_id[row_id] = picker
		_worker_pickers.append(picker)
		actions.add_child(picker)
		var upgrade: Dictionary = hut.get("upgrade", {})
		if upgrade.is_empty():
			actions.add_child(_label("최대 레벨", 10))
		else:
			var needs: Dictionary = upgrade.get("products", {})
			var caption := "업그레이드 Lv.%d · %s G" % [int(hut.level) + 1, format_quantity(float(upgrade.gold))]
			if not needs.is_empty():
				caption += " + " + _describe_items(needs)
			var button := _button(caption, _perform.bind("upgrade_hut", str(hut.id)))
			button.disabled = gold < float(upgrade.gold) or not _has_items(inventory, needs)
			actions.add_child(button)
		if auto_unlocked and not recipe_id.is_empty():
			_add_toggle(actions, "자동 제작", "set_hut_auto", str(hut.id), bool(hut.auto))
		elif not auto_unlocked:
			actions.add_child(_label("자동 제작 (연구: 자동 제작 장치)", 9))

func _choose_hut_recipe(index: int, hut_id: String, keys: PackedStringArray) -> void:
	_workshop.call("set_hut_recipe", hut_id, keys[index])
	_schedule_refresh()

func _render_recipes(recipes: Array, inventory: Dictionary, automation: Dictionary, auto_craft_unlocked: bool) -> void:
	var auto_craft: Dictionary = automation.get("craft", {})
	var targets: Dictionary = automation.get("target", {})
	if automation.has("craft") and not auto_craft_unlocked:
		_rows.add_child(_label("자동 제작은 연구에서 열 수 있어요.", 10))
	for recipe in recipes:
		var id := _item_id(recipe)
		var inputs: Dictionary = recipe.get("inputs", recipe.get("need", {}))
		var count := int(recipe.get("count", recipe.get("out", 1)))
		var seconds := ceili(float(recipe.get("remaining", 0)))
		var hut_only := bool(recipe.get("hut_only", false))
		var ready := seconds == 0 and not hut_only and bool(recipe.get("available", true)) and _has_items(inventory, inputs)
		var description := "%s  →  %d개" % [_describe_items(inputs), count]
		if hut_only:
			description += " · 제작소 전용"
		if seconds > 0:
			description += " · %d초 남음" % seconds
		var actions := _add_row(_name_for(id), description, "제작", "craft", id, ready)
		if auto_craft_unlocked and automation.has("craft") and _workshop.has_method("set_auto_craft") and not hut_only:
			_add_toggle(actions, "자동 제작", "set_auto_craft", id, bool(auto_craft.get(id, false)))
			if _workshop.has_method("set_craft_target"):
				_add_craft_target(actions, id, int(targets.get(id, 0)))

func _render_sales(resources: Array, products: Array, recipes: Array, inventory: Dictionary, automation: Dictionary, gold: float) -> void:
	var prices := {}
	var automatic_costs := {}
	for item in resources + products + recipes:
		var price := int(item.get("sell_price", item.get("sell", item.get("price", 0))))
		var id := str(item.get("output", _item_id(item)))
		if price > 0:
			prices[id] = price
		if item.has("auto_sell_cost") and not bool(item.get("workshop_only", false)):
			automatic_costs[id] = int(item.auto_sell_cost)
	var auto_sell: Dictionary = automation.get("sell", {})
	var licenses: Dictionary = automation.get("sell_owned", {})
	var costs: Variant = automation.get("sell_cost", automatic_costs)
	for key in prices:
		var id := str(key)
		var quantity := float(inventory.get(id, 0))
		var actions := _add_row(_name_for(id), "보유 %s개 · 개당 %d G" % [format_quantity(quantity), prices[key]], "전량 판매", "sell", id, quantity > 0.0)
		if bool(licenses.get(id, false)) and _workshop.has_method("set_auto_sell"):
			_add_toggle(actions, "자동 판매", "set_auto_sell", id, bool(auto_sell.get(id, false)))
		elif costs != null and _workshop.has_method("buy_auto_sell"):
			var cost := int(costs.get(id, -1)) if costs is Dictionary else int(costs)
			if cost >= 0:
				var buy := _tagged(_button("자동 판매 열기 · %d G" % cost, _perform.bind("buy_auto_sell", id)), "buy_auto_sell:" + id) as Button
				buy.disabled = gold < cost
				actions.add_child(buy)

func _render_workers(workers: Array, assigned: Array, resources: Array, gold: float, cap := 0, last_pull := "") -> void:
	_rows.add_child(_label("고용 인부 %d / %d명" % [assigned.size(), cap] if cap > 0 else "고용 인부 %d명" % assigned.size(), 11))
	if not last_pull.is_empty():
		_rows.add_child(_label(last_pull, 10))
	for worker in workers:
		var id := _item_id(worker)
		var cost := int(worker.get("cost", 0))
		var label := str(worker.get("name", id))
		var tickets := int(worker.get("tickets", 0))
		var uses_ticket: bool = worker.has("tickets")
		var description := "가챠권 %d장 보유" % tickets if uses_ticket else "%d G" % cost
		var can_hire := tickets > 0 if uses_ticket else gold >= cost
		_add_row(label, description, "고용", "hire", id, can_hire and bool(worker.get("available", true)))
	if not _workshop.has_method("assign_worker"):
		return
	for worker in assigned:
		var id := _item_id(worker)
		var assigned_to := str(worker.get("resource", ""))
		var number := assigned.find(worker) + 1
		var details := "배치 · " + _name_for(assigned_to)
		var stats: Dictionary = worker.get("stats", {})
		if not stats.is_empty():
			details += " · 종합 +%.2f/초" % float(worker.get("effective", 0))
		var actions := _add_row("%s #%d" % [str(worker.get("rating", "")), number], details)
		for stat: String in stats:
			var st: Dictionary = stats[stat]
			var at_max := int(st.level) >= int(st.max)
			var caption := "%s %.1f · %s" % [st.label, float(st.value), "최대" if at_max else "강화 %d G" % int(st.cost)]
			var button := _button(caption, _perform2.bind("upgrade_worker", id, stat))
			button.disabled = at_max or gold < float(st.cost)
			actions.add_child(button)
		var picker := OptionButton.new()
		picker.custom_minimum_size = Vector2(84, 26)
		var available_resources := PackedStringArray()
		for resource in resources:
			var resource_id := _item_id(resource)
			if bool(resource.get("unlocked", false)):
				available_resources.append(resource_id)
				picker.add_item(_name_for(resource_id))
		if available_resources.is_empty():
			picker.free()
			continue
		picker.select(available_resources.find(assigned_to))
		_pick_on_release(picker, available_resources)
		picker.item_selected.connect(_assign_worker.bind(id, available_resources))
		picker.get_popup().popup_hide.connect(_schedule_refresh)
		picker.set_meta("row_id", id)
		_buttons_by_id[id] = picker
		_worker_pickers.append(picker)
		actions.add_child(picker)

func _assign_worker(index: int, worker_id: String, available_resources: PackedStringArray) -> void:
	_workshop.call("assign_worker", worker_id, available_resources[index])
	_schedule_refresh()

func _render_research(research: Array, completed: Dictionary, inventory: Dictionary, gold: float) -> void:
	for study in research:
		var id := _item_id(study)
		var title := "%s · %s" % [study.get("field", "연구"), study.get("name", id)]
		if bool(completed.get(id, false)):
			_add_row(title, "연구 완료")
			continue
		var cost: Variant = study.get("cost", 0)
		var money := int(cost.get("gold", 0)) if cost is Dictionary else int(cost)
		var needs: Dictionary = cost.get("products", {}) if cost is Dictionary else {}
		var ready := gold >= money and _has_items(inventory, needs) and bool(study.get("available", true))
		var details := "%d G" % money
		if not needs.is_empty():
			details += " · " + _describe_items(needs)
		for requirement in study.get("requires", []):
			if not bool(completed.get(str(requirement), false)):
				details += " · 선행 연구 필요"
				ready = false
				break
		_add_row(title, details, "연구", "unlock", id, ready)

## The technology tree (data/tech_tree.json): one heading per field with how many nodes are learned. Learned
## practice nodes share one line, nodes not found yet one line ("미발견 N개", stages only, no names); the rest
## get a card with their state, region, description, what they still need and, for research and studies, the
## cost and the 연구 button (same action and id as before). Short enough for a phone screen.
func _render_tech(tech: Array, research: Array, inventory: Dictionary, gold: float) -> void:
	var legend := _label("습득 · 연구 가능 · 조건 미충족 · 미발견 — 재료, 제작, 연구, 마을, 탐험과 이야기로 기술을 찾아요.", 10)
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	legend.add_theme_color_override("font_color", MUTED)
	_rows.add_child(legend)
	var available := {}
	for study in research:
		available[_item_id(study)] = bool(study.get("available", true))
	var fields: Array = []
	for item: Dictionary in tech:
		if not fields.has(item.field):
			fields.append(item.field)
	for field: String in fields:
		var rows: Array = tech.filter(func(t: Dictionary) -> bool: return t.field == field)
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.stage) < int(b.stage))
		var done := rows.filter(func(t: Dictionary) -> bool: return int(t.status) == 3)
		var hidden := rows.filter(func(t: Dictionary) -> bool: return int(t.status) == 0)
		_rows.add_child(_label("%s  %d/%d" % [field, done.size(), rows.size()], 12))
		if not done.is_empty():
			var names := PackedStringArray(done.map(func(t: Dictionary) -> String: return str(t.name)))
			var line := _label("습득: " + ", ".join(names), 10)
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.add_theme_color_override("font_color", MUTED)
			_rows.add_child(line)
		for item: Dictionary in rows:
			var status := int(item.status)
			if status == 0 or status == 3:
				continue
			var parts := PackedStringArray(["도전 가능" if item.kind == "practice" and status == 2 else str(item.status_text)])
			if not str(item.get("region", "")).is_empty():
				parts.append(str(item.region))
			parts.append(str(item.get("desc", "")))
			if not item.get("missing", []).is_empty():
				parts.append("먼저: " + ", ".join(PackedStringArray(item.missing)))
			var title := "%d단계 · %s" % [int(item.stage), item.name]
			if item.kind == "practice":
				_add_row(title, " · ".join(parts))
				continue
			var cost: Dictionary = item.get("cost", {})
			var money := int(cost.get("gold", 0))
			var needs: Dictionary = cost.get("products", {})
			parts.append(("%d G" % money) + ("" if needs.is_empty() else " · " + _describe_items(needs)))
			var ready := status == 2 and gold >= money and _has_items(inventory, needs) and bool(available.get(item.id, true))
			_add_row(title, " · ".join(parts), "연구", "unlock", str(item.id), ready)
		if not hidden.is_empty():
			var stages := PackedStringArray(hidden.map(func(t: Dictionary) -> String: return "%d단계" % int(t.stage)))
			var note := _label("미발견 %d개 (%s)" % [hidden.size(), ", ".join(stages)], 10)
			note.add_theme_color_override("font_color", MUTED)
			_rows.add_child(note)

## Alternative recipes opened by the technology tree: crafted by hand, at once, into the same product.
func _render_variants(variants: Array, inventory: Dictionary) -> void:
	for v: Dictionary in variants:
		_add_row("대체 제작 · " + str(v.name), "%s  →  %s %d개" % [_describe_items(v.need), _name_for(str(v.product)), int(v.out)],
			"제작", "craft_variant", str(v.id), _has_items(inventory, v.need))

## Free delivery choices per company (product and quantity), kept while the tab redraws.
var _ship_choice := {}

## The 납품 tab (web renderReputation, renderDelivery): reputation and its effects, then one card per company with
## its open orders and free delivery.
func _render_deliveries(deliveries: Array, reputation: int, view: Dictionary = {}, recipes: Array = [], multiplier := 1.0) -> void:
	_rows.add_child(_label("명성 %d · 현재 배율 ×%.2f" % [reputation, multiplier], 12))
	for effect: Dictionary in view.get("effects", []):
		var line := _label("%s %s — %s" % [effect.name, effect.text, effect.desc], 10)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_theme_color_override("font_color", PAPER if effect.open else MUTED)
		_rows.add_child(line)
	if view.is_empty():
		for delivery in deliveries:
			_render_order(delivery)
		return
	for card: Dictionary in view.get("companies", []):
		var actions := _add_row(str(card.name), str(card.desc) + ("" if card.open else "\n" + str(card.closed)))
		if not card.open:
			continue
		var info := _label("%s\n좋아하는 것: %s (★ 점수 ×1.5)" % [card.score, ", ".join(PackedStringArray(card.favorites))], 10)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_theme_color_override("font_color", MUTED)
		_rows.add_child(info)
		for delivery in deliveries:
			if str(delivery.get("company_id", "")) == str(card.id):
				_render_order(delivery)
		_render_free_delivery(card, recipes, actions)

func _render_order(delivery: Dictionary) -> void:
	var id := _item_id(delivery)
	var product_id := str(delivery.get("product", ""))
	var reward := "명성 +%d" % int(delivery.get("reputation", 0)) if int(delivery.get("index", -1)) >= 0 \
		else "보상 %s G" % format_quantity(float(delivery.get("gold_reward", 0)))
	var description := "%s %d개 · 배송비 %d G · %s" % [
		str(delivery.get("product_name", _name_for(product_id))), int(delivery.get("qty", 0)), int(delivery.get("shipping_cost", 0)), reward]
	_add_row("수주 · " + str(delivery.get("company_name", "")), description, "납품", "deliver", id, bool(delivery.get("can_complete", false)))

func _render_free_delivery(card: Dictionary, recipes: Array, actions: VBoxContainer) -> void:
	var id := str(card.id)
	var choice: Dictionary = _ship_choice.get(id, {})
	var keys := PackedStringArray()
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(96, 26)
	for recipe in recipes:
		if bool(recipe.get("locked", false)):
			continue
		var key := _item_id(recipe)
		keys.append(key)
		picker.add_item(_name_for(key) + (" ★" if _name_for(key) in card.favorites else ""))
	if keys.is_empty():
		picker.free()
		return
	var product: String = choice.get("product", keys[0])
	if not keys.has(product):
		product = keys[0]
	var qty := int(choice.get("qty", 1))
	picker.select(keys.find(product))
	picker.set_meta("row_id", "ship_product:" + id)
	_pick_on_release(picker, keys)
	# Every handler reads the picker and the field as they are now (not as they were drawn), so what is typed or
	# picked last is what the preview shows and what is shipped.
	picker.item_selected.connect(_on_ship_product.bind(id))
	picker.get_popup().popup_hide.connect(_schedule_refresh)
	_worker_pickers.append(picker)
	actions.add_child(picker)
	var field := LineEdit.new()
	field.custom_minimum_size = Vector2(60, 25)
	field.max_length = 6
	field.text = str(qty)
	field.set_meta("row_id", "ship_qty:" + id)
	field.set_meta("target_input", true)
	field.text_changed.connect(_on_ship_qty_typed.bind(id))
	field.text_submitted.connect(_on_ship_qty_submitted.bind(id))
	field.focus_exited.connect(_on_ship_qty_done.bind(id))
	actions.add_child(field)
	var preview: Dictionary = _workshop.call("delivery_preview", id, product, qty)
	if not preview.is_empty():
		var text := _label("보유 %s개 · 배송비 %d G · 점수 +%s" % [format_quantity(float(preview.have)), int(preview.cost), format_quantity(float(preview.score))], 9)
		text.add_theme_color_override("font_color", MUTED)
		actions.add_child(text)
	var send := _button("자유 납품", _send_free_delivery.bind(id))
	send.set_meta("row_id", "ship_send:" + id)
	send.disabled = preview.is_empty() or float(preview.have) < qty
	actions.add_child(send)

## A picker opens its list when let go, like a button acts, so a swipe that starts on it scrolls instead.
## Its choices are kept on it, so a redraw keeps the picker only while it offers the same ones.
func _pick_on_release(picker: OptionButton, keys: PackedStringArray) -> void:
	picker.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	picker.set_meta("keys", keys)

## The free delivery quantity typed in a field: a whole number from 1 to 999999, or -1 when it is not a number.
static func ship_quantity(text: String) -> int:
	var value := text.strip_edges()
	if not value.is_valid_int():
		return -1
	return clampi(int(value), 1, 999999)

## What a company's free delivery is set to now: the picked product and the typed quantity (if it is a number).
func _ship_now(id: String) -> Dictionary:
	var choice: Dictionary = _ship_choice.get(id, {}).duplicate()
	var picker: OptionButton = _buttons_by_id.get("ship_product:" + id)
	if is_instance_valid(picker) and picker.selected >= 0:
		var keys: PackedStringArray = picker.get_meta("keys", PackedStringArray())
		if picker.selected < keys.size():
			choice.product = keys[picker.selected]
	var field: LineEdit = _buttons_by_id.get("ship_qty:" + id)
	if is_instance_valid(field):
		choice.typed = field.text
		var qty := ship_quantity(field.text)
		if qty > 0:
			choice.qty = qty
	return choice

func _keep_ship_choice(id: String) -> Dictionary:
	var now := _ship_now(id)
	_ship_choice[id] = {"product": str(now.get("product", "")), "qty": int(now.get("qty", 1))}
	return now

func _on_ship_product(_index: int, id: String) -> void:
	_keep_ship_choice(id) # the typed quantity stays with the new product
	_schedule_refresh()

## Typing updates the choice at once, so the preview (cost, score) follows what will be shipped. What was typed
## is also kept as typed: pressing 자유 납품 moves the focus off the field (which tidies its text) and a redraw may
## show the last good number, but the press is judged on what the player typed.
var _ship_typed := {}

func _on_ship_qty_typed(text: String, id: String) -> void:
	_ship_typed[id] = text
	_keep_ship_choice(id)
	_schedule_refresh()

func _on_ship_qty_submitted(_text: String, id: String) -> void:
	var field: LineEdit = _buttons_by_id.get("ship_qty:" + id)
	if is_instance_valid(field):
		field.release_focus()

## Leaving the field: a number outside 1..999999 becomes the nearest one, anything else 1 (as before).
func _on_ship_qty_done(id: String) -> void:
	var field: LineEdit = _buttons_by_id.get("ship_qty:" + id)
	if is_instance_valid(field):
		var qty := ship_quantity(field.text)
		field.text = str(qty if qty > 0 else 1)
	_keep_ship_choice(id)
	_schedule_refresh()

## Pressing 자유 납품 ships the product picked and the quantity typed right now, typed and not confirmed with Enter
## included. A quantity that is not a whole number from 1 to 999999 is not shipped: the field shows the number it
## would become and the player confirms it with another press. One press ships once: a press that arrives while
## the previous one is still on its way (the same frame) is dropped; presses after that each ship, as fast as the
## player presses (stock and gold are checked by each shipment).
var _ship_pending := {}

func _send_free_delivery(id: String) -> void:
	# The web build hands typed keys to the game a frame later than clicks: a 5 typed just before a click in the
	# same frame would still be on its way. Ship on the next frame, once everything typed before the press is in.
	if _ship_pending.has(id):
		return
	_ship_pending[id] = true
	await get_tree().process_frame
	await get_tree().process_frame
	_ship_pending.erase(id)
	if not is_instance_valid(_workshop) or not is_workshop_open():
		return
	var now := _keep_ship_choice(id)
	var typed := str(_ship_typed.get(id, now.get("typed", str(now.get("qty", 1)))))
	_ship_typed.erase(id)
	var qty := ship_quantity(typed)
	if qty < 0 or qty != int(typed.strip_edges()):
		var field: LineEdit = _buttons_by_id.get("ship_qty:" + id)
		if is_instance_valid(field):
			field.text = str(qty if qty > 0 else int(now.get("qty", 1)))
		_keep_ship_choice(id)
		_show_feedback("납품 수량은 1~999999 사이의 숫자로 입력하세요. 확인 후 다시 눌러 주세요.")
		_schedule_refresh()
		return
	_workshop.call("ship_free", id, str(now.product), qty)
	_schedule_refresh()

func _render_upgrades(upgrades: Array, inventory: Dictionary, gold: float) -> void:
	if upgrades.is_empty():
		return
	_rows.add_child(_label("시설과 인력 강화", 12))
	for upgrade: Dictionary in upgrades:
		var title := "%s Lv.%d" % [upgrade.name, int(upgrade.level)]
		if int(upgrade.level) >= int(upgrade.limit):
			_add_row(title, "최대 레벨")
			continue
		var cost: Dictionary = upgrade.cost
		var money := int(cost.get("gold", 0))
		var needs: Dictionary = cost.get("products", {})
		var details := "%d G" % money if needs.is_empty() else _describe_items(needs)
		_add_row(title, details, "강화", "upgrade", upgrade.id, gold >= money and _has_items(inventory, needs))

var _rest_choice_index := 0

func _render_lodging() -> void:
	if _workshop.state.has("rest"):
		_add_row("숙소", "쉬는 동안에도 공방 생산과 작물 성장이 이어져요.")
		return
	var options: Dictionary = _workshop.REST_RECOVERY
	var hours := options.keys()
	var actions := _add_row("숙소", "휴식 시간과 회복량을 선택하세요.")
	var picker := OptionButton.new()
	picker.set_meta("row_id", "rest_duration")
	for time: float in hours:
		var label := "30분" if time == 0.5 else "%d시간" % int(time)
		picker.add_item("%s · %d%% 회복" % [label, options[time]])
	picker.select(_rest_choice_index)
	picker.item_selected.connect(_choose_rest)
	picker.get_popup().popup_hide.connect(_schedule_refresh)
	actions.add_child(picker)
	var button := _button("휴식 시작", _start_chosen_rest.bind(hours))
	button.set_meta("row_id", "start_rest")
	actions.add_child(button)

func _choose_rest(index: int) -> void:
	_rest_choice_index = index

func _start_chosen_rest(hours: Array) -> void:
	_workshop.begin_rest(str(hours[_rest_choice_index]))

## Who lives in the village and how close the player is to each (bonds rise by talking on different days).
## Names marked 임시 are provisional data.
func _render_residents() -> void:
	if not _workshop.has_method("residents_view"):
		return
	var people: Array = _workshop.residents_view()
	if people.is_empty():
		return
	_rows.add_child(_label("마을 사람들 — 지도에서 가까이 가서 대화해요.", 12))
	for r: Dictionary in people:
		var name := "%s%s" % [r.name, " (임시 이름)" if r.temp_name else ""]
		_add_row("%s · %s" % [name, r.job], "%s · %s" % [r.bond, "밖에 있어요" if r.at != null else "집에 있어요"])

func _render_village(village: Dictionary, inventory: Dictionary, gold: float) -> void:
	if village.is_empty():
		return
	if _workshop.world.seeded.get("size") == 1024:
		var joined: bool = _workshop.state.get("guide_company", false)
		_add_row("마을 길잡이", "낮에는 광장, 저녁에는 공방 앞에서 만나요.", "헤어지기" if joined else "동행", "set_guide_company", "leave" if joined else "join")
		var mounted: bool = _workshop.state.get("travel_mode") == "horse"
		_add_row("마구간", "지상 길에서 말을 타고 이동해요.", "내리기" if mounted else "타기", "change_travel", "walk" if mounted else "horse")
	if _workshop.state.completed_research.get("bicycle", false) == true:
		var cycling: bool = _workshop.state.get("travel_mode") == "bike"
		_add_row("자전거", "지상 길에서 걷기보다 빠르게 달려요(잠정 1.35배).", "내리기" if cycling else "타기", "change_travel", "walk" if cycling else "bike")
	if _workshop.state.completed_research.get("railCart", false) == true:
		_add_row("광차 선로", "터널 안에서는 광차를 타고 빠르게 지나가요(잠정 1.8배).")
	var vigor: int = _workshop.vigor_level()
	var status := " · 활력 충분함" if vigor == 2 else (" · 활력 가벼움" if vigor == 1 else "")
	_add_row("마을 달력", _workshop.calendar_caption() + status)
	_render_lodging()
	_render_residents()
	var life: Dictionary = _workshop.state.get("village_life", {})
	if life.has("harvest_at"):
		var ripe: bool = _workshop.state.active_seconds >= life.harvest_at
		_add_row("허브 텃밭", "수확할 수 있어요." if ripe else "허브가 자라고 있어요.", "수확", "village_activity", "harvest", ripe)
	else:
		_add_row("허브 텃밭", "하루 동안 자라요 · 수확한 허브 %d개" % int(life.get("herbs", 0)), "심기", "village_activity", "plant")
	if _workshop.state.completed_research.get("previewDynamo", false):
		_add_row("손발전기", "저장한 전력 %d" % int(life.get("charge", 0)), "돌리기", "village_activity", "generate")
	if _workshop.state.completed_research.get("previewHeatCooker", false):
		_add_row("축열 조리기", "허브 1개와 전력 1 사용 · 허브차 %d잔" % int(life.get("tea", 0)), "우리기", "village_activity", "heat_cook", life.get("charge", 0) > 0 and life.get("herbs", 0) > 0)
	if life.get("stops", {}).get("canyon", false):
		_add_row("협곡 운반소", "조리한 생선 1개 보내기 · 수령 대기 %d개" % int(life.get("freight", 0)), "보내기", "village_activity", "freight", life.get("meal", 0) > 0)
	var fish := int(life.get("fish", 0))
	_add_row("연못 낚시", "잡은 물고기 %d마리" % fish, "낚기", "village_activity", "fish")
	_add_row("생선구이", "물고기 1마리 사용 · 완성한 요리 %d개" % int(life.get("meal", 0)), "요리", "village_activity", "cook", fish > 0)
	for facility: Dictionary in village.facilities:
		var step: Dictionary = facility.step
		if step.is_empty():
			var caption := str(facility.stage) if facility.open else "감정소를 먼저 복구하세요."
			_add_row(facility.name, caption)
			continue
		var money := int(step.cost.get("gold", 0))
		var needs: Dictionary = step.cost.get("products", {})
		var cost_text := "%d G" % money
		if not needs.is_empty():
			cost_text += " · " + _describe_items(needs)
		_add_row(facility.name, cost_text, step.name, "restore_facility", facility.id, gold >= money and _has_items(inventory, needs))
	_add_row("미감정 유물", "%d개 보유" % village.unidentified, "감정", "appraise_relic", "appraiser", village.can_appraise)
	if village.museum:
		_rows.add_child(_label("박물관 전시 %d / %d" % [village.donations, village.total], 12))
		if int(village.discount) > 0:
			_rows.add_child(_label("연구 비용 %d%% 할인" % village.discount, 10))
	for relic: Dictionary in village.relics:
		if relic.donated:
			_add_row(relic.name, "전시 중")
		else:
			_add_row(relic.name, "%d개 보유" % relic.quantity, "기증", "donate_relic", relic.id, village.museum and relic.quantity > 0)
	for specimen: Dictionary in village.specimens:
		var title := _name_for(specimen.id) + " 표본"
		if specimen.donated:
			_add_row(title, "전시 중")
		else:
			_add_row(title, "%d개 필요" % specimen.quantity, "기증", "donate_specimen", specimen.id,
				float(inventory.get(specimen.id, 0)) >= float(specimen.quantity))

## The garden's decorations to choose from and the museum's collection rewards (web villageGardenCard,
## villageRewardSection).
func _render_garden(garden: Dictionary) -> void:
	if garden.is_empty():
		return
	_rows.add_child(_label("정원 · 장식 %d / %d칸" % [int(garden.placed), int(garden.cells)], 12))
	var tip := _label("정원 칸 앞에서 E로 놓고, 다시 E로 들어 옮겨요. R은 회수, Q는 다음 장식이에요." if garden.has_garden else "마을 광장 자리를 찾는 중이에요.", 10)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_color_override("font_color", MUTED)
	_rows.add_child(tip)
	for kind: Dictionary in garden.kinds:
		var title := ("▶ " if kind.selected else "") + str(kind.name)
		_add_row(title, str(kind.desc) if kind.unlocked else "박물관 보상으로 해금돼요.", "고르기", "decor_select", str(kind.id),
			bool(kind.unlocked) and not bool(kind.selected))
	_rows.add_child(_label("수집 보상 · 수집 %d / %d" % [int(garden.collected), int(garden.total)], 12))
	for r: Dictionary in garden.rewards:
		var line := _label("%s%d점 %s" % ["✓ " if r.earned else "", int(r.need), r.name], 10)
		line.add_theme_color_override("font_color", Color("f1c577") if r.earned else MUTED)
		_rows.add_child(line)
	var note := _label("박물관 보상은 골드를 주지 않아요. 연구 보너스는 연구의 골드 비용에만 적용돼요.", 10)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", MUTED)
	_rows.add_child(note)

## 소리 (bottom of the 저장 tab): the three volumes (music, ambience, effects), each with − and + buttons. A player setting kept apart
## from the save. The sounds are synthesized placeholders until the final music exists.
func _render_sound() -> void:
	var audio: Node = get_node_or_null("/root/Game/Audio")
	if audio == null:
		return
	_rows.add_child(_label("소리 — 지금 음악과 환경음은 임시 합성음이에요.", 12))
	for pair: Array in [["Music", "음악"], ["Ambient", "환경음"], ["Sfx", "효과음"]]:
		var bus: String = pair[0]
		var v: float = audio.volume(bus)
		var actions := _add_row(str(pair[1]), "끔" if v <= 0.0 else "%d%%" % roundi(v * 100.0))
		var buttons := HBoxContainer.new()
		var down := _button("−", _step_volume.bind(bus, -0.1))
		down.set_meta("row_id", "volume_down:" + bus)
		var up := _button("+", _step_volume.bind(bus, 0.1))
		up.set_meta("row_id", "volume_up:" + bus)
		down.disabled = v <= 0.0
		up.disabled = v >= 1.0
		buttons.add_child(down)
		buttons.add_child(up)
		actions.add_child(buttons)

func _step_volume(bus: String, step: float) -> void:
	var audio: Node = get_node_or_null("/root/Game/Audio")
	if audio != null:
		audio.set_volume(bus, audio.volume(bus) + step)
		audio.play_sfx("click")
	_schedule_refresh()

func _render_save() -> void:
	if not _workshop.has_method("import_save"):
		return
	var explanation := _label("웹판에서 내보낸 저장 JSON을 붙여넣으세요. 가져오면 현재 진행이 바뀝니다.", 11)
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(explanation)
	if _save_draft_stale and not _save_draft.strip_edges().is_empty():
		var stale := _label("아래 입력은 방금 가져오기 전에 있던 내용이에요. 지금 게임의 저장이 아니에요. 필요하면 복사해 보관하고, 지금 저장은 '내보내기'로 보세요.", 10)
		stale.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		stale.add_theme_color_override("font_color", Color("f1c577"))
		stale.set_meta("row_id", "save_draft_stale")
		_rows.add_child(stale)
	_save_input = TextEdit.new()
	_save_input.placeholder_text = "저장 JSON"
	_save_input.text = _save_draft
	_save_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_save_input.custom_minimum_size.y = 87
	_save_input.add_theme_font_size_override("font_size", 10)
	_save_input.text_changed.connect(_on_save_input_changed)
	_save_input.set_meta("row_id", "save_input")
	_rows.add_child(_save_input)
	var actions := HBoxContainer.new()
	_rows.add_child(actions)
	actions.add_child(_tagged(_button("가져오기", _import_save), "save_import"))
	if _workshop.has_method("export_save"):
		actions.add_child(_tagged(_button("내보내기", _export_save), "save_export"))
		actions.add_child(_tagged(_button("텍스트 전체 선택", _select_save_text), "save_select"))
	if _workshop.has_method("import_save_bytes"):
		_render_original_controls()
	_render_save_status()
	_render_model_setting()
	_render_world_choice()

## Ui's local model: off unless the player turns it on (Windows desktop only). The web shows only the note.
func _render_model_setting() -> void:
	if not _workshop.has_method("model_status"):
		return
	if bool(_workshop.call("model_supported")):
		var on: bool = _workshop.call("model_enabled")
		_model_toggle = _button("로컬 모델 끄기" if on else "로컬 모델 켜기 (실험)", _toggle_model)
		_rows.add_child(_tagged(_model_toggle, "npc_model_toggle"))
	var note := _label(str(_workshop.call("model_status")), 10)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(_tagged(note, "npc_model_status"))

var _model_toggle: Button

## Development entry to the 1024 world. It has its own save; the main save and default start stay as they are.
func _render_world_choice() -> void:
	if not _workshop.has_method("open_world") or not _workshop.persistence_enabled:
		return
	var preview: bool = _workshop.call("preview_world")
	var button := _button("기본 월드로 돌아가기" if preview else "1024 개발 월드 열기 (별도 저장)", _switch_world)
	_rows.add_child(_tagged(button, "world_choice"))
	var note := _label("1024 개발 월드는 따로 저장돼요. 기본 저장은 바뀌지 않아요." if not preview else "지금은 1024 개발 월드예요. 기본 저장은 따로 그대로 있어요.", 10)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(_tagged(note, "world_choice_note"))

func _switch_world() -> void:
	_workshop.call("open_world", not bool(_workshop.call("preview_world")))

func _toggle_model() -> void:
	var on := not bool(_workshop.call("model_enabled"))
	_workshop.call("set_model_enabled", on)
	if is_instance_valid(_model_toggle):
		_model_toggle.text = "로컬 모델 끄기" if on else "로컬 모델 켜기 (실험)"
	for child in _rows.get_children():
		if child.get_meta("row_id", "") == "npc_model_status":
			child.text = str(_workshop.call("model_status"))

## Gives a control an id, so it is found again after a redraw (focus) and by browser QA.
func _tagged(control: Control, id: String) -> Control:
	control.set_meta("row_id", id)
	return control

## File import keeps a web save's exact bytes; pasting may not (see the note shown here).
func _render_original_controls() -> void:
	var files := HBoxContainer.new()
	_rows.add_child(files)
	files.add_child(_tagged(_button("파일에서 가져오기", _import_save_file), "save_import_file"))
	var info: Dictionary = _workshop.call("legacy_original_info")
	var export_original := _button("원본 JS 파일 저장", _export_original_file)
	export_original.disabled = str(info.status) not in ["ok", "conflict"]
	files.add_child(export_original)
	var lines: PackedStringArray = ["붙여넣기는 줄바꿈(CRLF)이나 일부 문자가 바뀐 채 들어올 수 있어요. 원본 바이트를 그대로 보존하려면 '파일에서 가져오기'를 쓰세요."]
	match str(info.status):
		"ok", "conflict":
			lines.append("보관 중인 JS 원본: %s · %d바이트 · SHA-256 %s…" % ["파일 그대로" if info.origin == "file" else "붙여넣은 텍스트 기준", int(info.size), str(info.sha256).left(12)])
			if info.status == "conflict":
				lines.append("원본과 게임이 쓰는 사본이 달라 사본을 쓰고 있어요. 둘 다 보존합니다.")
		"corrupt":
			lines.append("보관 중인 JS 원본이 손상되어 게임은 저장된 사본을 쓰고 있어요. 원본 데이터는 지우지 않고 그대로 둡니다.")
		"copy_only":
			lines.append("이전 버전에서 가져온 저장이라 원본 바이트가 없어요. 원본이 필요하면 JS 저장 파일을 다시 가져오세요.")
	var note := _label("\n".join(lines), 10)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(note)

func _import_save_file() -> void:
	if OS.has_feature("web"):
		if not bool(_workshop.call("request_import_file")):
			_show_feedback("이 브라우저에서는 파일을 열 수 없어요.")
		return
	_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, _on_import_file_chosen)

func _on_import_file_chosen(path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_show_feedback("파일을 읽지 못했어요.")
		return
	_workshop.call("import_save_bytes", bytes)

func _export_original_file() -> void:
	if OS.has_feature("web"):
		if not bool(_workshop.call("download_legacy_original")):
			_show_feedback("보관 중인 JS 원본이 없어요.")
		return
	_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, _on_original_path_chosen)

func _on_original_path_chosen(path: String) -> void:
	var bytes: PackedByteArray = _workshop.call("legacy_original_bytes")
	var file := FileAccess.open(path, FileAccess.WRITE) if not bytes.is_empty() else null
	if file == null:
		_show_feedback("JS 원본을 저장하지 못했어요.")
		return
	file.store_buffer(bytes)
	file.close()
	_show_feedback("JS 원본을 그대로 저장했어요.")

func _file_dialog(mode: FileDialog.FileMode, chosen: Callable) -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = PackedStringArray(["*.json ; 저장 JSON", "* ; 모든 파일"])
	dialog.file_selected.connect(chosen)
	dialog.file_selected.connect(func(_path: String) -> void: dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.8)

## Below the import/export controls: what is guaranteed now, and the recovery actions on offer.
func _render_save_status() -> void:
	if not _workshop.has_method("save_notice"):
		return
	var notice: Dictionary = _workshop.call("save_notice")
	var status := str(notice.status)
	var lines: PackedStringArray = ["저장 상태: " + str(SAVE_LABELS.get(status, status))]
	if not str(notice.title).is_empty():
		lines.append(str(notice.title) + " — " + str(notice.message))
	if status == "saved_basic":
		lines.append("이 브라우저는 저장이 디스크까지 기록됐는지 확인해 주지 않아요. 중요한 진행은 JSON으로 백업하세요.")
	var persisted := str(_workshop.get("storage_persisted"))
	if persisted == "no":
		lines.append("브라우저가 공간이 부족할 때 사이트 데이터를 정리할 수 있어요. '저장 공간 보호 요청'이나 JSON 백업을 권해요.")
	elif persisted == "yes":
		lines.append("브라우저가 이 사이트의 저장 공간을 보호하고 있어요(사이트 데이터 삭제 시에는 사라져요).")
	var summary := _label("\n".join(lines), 10)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(summary)
	var extra := HFlowContainer.new()
	extra.add_theme_constant_override("h_separation", 6)
	_rows.add_child(extra)
	var list: Array = notice.get("actions", []).duplicate()
	if OS.has_feature("web"):
		list.append({"id": "download", "label": "파일로 내려받기", "enabled": true})
		if persisted in ["no", ""]:
			list.append({"id": "persist", "label": "저장 공간 보호 요청", "enabled": true})
	_fill_save_actions(extra, list)
	_save_tab_key = _save_notice_key(notice)

func _on_save_input_changed() -> void:
	_save_draft = _save_input.text
	if _save_draft_stale:
		_save_draft_stale = false # edited: it is the player's text now
		_stale_import_armed = false
		_hide_stale_note() # not a redraw: the field keeps the focus and the caret

## Only once an import has been applied (stored): a failed import leaves the draft as it was.
func _on_imported() -> void:
	_stale_import_armed = false
	if _save_draft.strip_edges().is_empty():
		return
	_save_draft_stale = true
	if _active_tab == TAB_SAVE and is_workshop_open():
		_rerender_save_tab()

func _import_save() -> void:
	if _save_input.text.strip_edges().is_empty():
		_show_feedback("가져올 저장 JSON을 입력하세요.")
		return
	if _save_draft_stale and not _stale_import_armed:
		_stale_import_armed = true
		_show_feedback("이 입력은 지금 게임의 저장이 아니에요. 그래도 가져오려면 '가져오기'를 한 번 더 누르세요.")
		return
	_stale_import_armed = false
	var started: bool = _workshop.call("import_save", _save_input.text)
	# Refused (a save still being written, or the text is not a save): the draft is as it was, so the player's
	# next press tries again at once instead of asking for the confirmation twice more.
	if not started and _save_draft_stale:
		_stale_import_armed = true

func _export_save() -> void:
	var exported := str(_workshop.call("export_save"))
	if exported.is_empty():
		_show_feedback("내보낼 저장 데이터가 없어요.")
		return
	_save_input.text = exported
	_save_draft = exported
	_mark_draft_current()
	_select_save_text()
	_show_feedback("선택된 저장 텍스트를 복사할 수 있어요.")

## The draft was just filled from the game's save: drop the "not the current save" note.
func _mark_draft_current() -> void:
	_stale_import_armed = false
	if _save_draft_stale:
		_save_draft_stale = false
		_hide_stale_note() # not a redraw: the exported text stays selected for copying

func _hide_stale_note() -> void:
	var note: Control = _buttons_by_id.get("save_draft_stale")
	if is_instance_valid(note):
		note.hide()

func _download_save() -> void:
	if not bool(_workshop.call("download_save")):
		_show_feedback("내보낼 저장 데이터가 없어요.")

func _select_save_text() -> void:
	_save_input.grab_focus()
	_save_input.select_all()

func _add_toggle(actions: VBoxContainer, caption: String, method: String, id: String, enabled: bool) -> void:
	var toggle := CheckButton.new()
	toggle.text = caption
	toggle.custom_minimum_size.y = 24
	toggle.set_pressed_no_signal(enabled)
	for style in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		toggle.add_theme_color_override(style, PAPER)
	var key := "%s:%s" % [method, id]
	toggle.set_meta("row_id", key)
	_buttons_by_id[key] = toggle
	toggle.toggled.connect(_toggle_automation.bind(method, id))
	actions.add_child(toggle)

func _toggle_automation(enabled: bool, method: String, id: String) -> void:
	_workshop.call(method, id, enabled)
	_schedule_refresh()

func _add_craft_target(actions: VBoxContainer, id: String, target: int) -> void:
	var field := LineEdit.new()
	# The hint is set when the field is shown: a redraw draws every row outside the tree first and keeps the shown
	# field, and shaping this text there (without the menu's font) cost about 1 ms per field, every redraw.
	field.tree_entered.connect(func() -> void: field.placeholder_text = "목표 (0 = 무제한)", CONNECT_ONE_SHOT)
	field.custom_minimum_size = Vector2(100, 25)
	field.max_length = 6
	field.text = str(target)
	field.set_meta("craft_target", true)
	field.set_meta("row_id", "craft_target:" + id)
	field.text_submitted.connect(func(_text: String) -> void: field.release_focus())
	field.focus_exited.connect(_commit_craft_target.bind(field, id))
	actions.add_child(field)

func _commit_craft_target(field: LineEdit, id: String) -> void:
	var previous := int(_workshop.get("state").automation.get("target", {}).get(id, 0)) # now, not when drawn
	var value := field.text.strip_edges()
	if not value.is_empty() and not value.is_valid_int():
		field.text = str(previous)
		_show_feedback("목표 수량은 숫자로 입력하세요.")
		return
	var amount := clampi(int(value), 0, 999999)
	if amount != previous:
		_workshop.call("set_craft_target", id, amount)
	_schedule_refresh()

func _add_row(title: String, details: String, action := "", method := "", id := "", available := true) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(Color("352d27"), Color("514236"), 4))
	_rows.add_child(card)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	card.add_child(line)
	var text_column := VBoxContainer.new()
	text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_column.add_theme_constant_override("separation", 2)
	line.add_child(text_column)
	var heading := _label(title, 12)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_column.add_child(heading)
	var description := _label(details, 10)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_color_override("font_color", MUTED)
	text_column.add_child(description)
	var actions := VBoxContainer.new()
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(actions)
	if not action.is_empty():
		var button := _button(action, _perform.bind(method, id))
		button.custom_minimum_size = Vector2(48, 27)
		button.disabled = not available
		# Rows are found again by this id after a redraw (focus, place on screen). Two rows acting on the same id
		# (마을: 잔해 치우기 and 감정 both on "appraiser") keep apart: the second one is "method:id".
		var row_id := id if not _buttons_by_id.has(id) else "%s:%s" % [method, id]
		button.set_meta("row_id", row_id)
		_buttons_by_id[row_id] = button
		actions.add_child(button)
	return actions

func _perform(method: String, id: String) -> void:
	var done: Variant = _workshop.call(method, id)
	_sound_for(method, done)

## The effect for a menu action that went through (a refused one only clicks).
func _sound_for(method: String, done: Variant) -> void:
	var audio: Node = get_node_or_null("/root/Game/Audio")
	if audio == null:
		return
	var kind := "click"
	if done == true or (done is String and not str(done).is_empty()):
		if method.begins_with("craft"):
			kind = "craft"
		elif method.begins_with("sell"):
			kind = "coin"
		elif method in ["unlock", "complete_historic_followup"]:
			kind = "learn"
	audio.play_sfx(kind)

func _perform2(method: String, id: String, value: String) -> void:
	_workshop.call(method, id, value)

## The 채굴 tab (web 채굴 panel): the next step, the base, the found veins and the mining lines.
func _render_mining(mining: Dictionary, hint: String, inventory: Dictionary, gold: float) -> void:
	if mining.is_empty():
		return
	if not hint.is_empty():
		var tip := _label(hint, 10)
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip.add_theme_color_override("font_color", Color("f1c577"))
		_rows.add_child(tip)
	var base: Dictionary = mining.base
	var next: Dictionary = base.get("next", {})
	var where := "위치 (%d, %d) · 인부 정원 %d명" % [int(base.x), int(base.y), int(base.worker_cap)]
	if next.is_empty():
		_add_row("거점 Lv.%d" % int(base.level), where + " · 모든 지역을 개척했어요.")
	else:
		var cost: Dictionary = next.cost
		_add_row("거점 Lv.%d" % int(base.level), where + " · 다음 지역 확장: %s (%s) · 확장하면 인부 정원 +%d명" % [next.name, _cost_text(cost), int(base.get("cap_step", 0))],
			"확장", "expand_base", "expand_base", gold >= float(cost.gold) and _has_items(inventory, cost.products))
	_rows.add_child(_label("월드 광맥", 12))
	var veins: Array = mining.get("veins", [])
	if veins.is_empty() and int(mining.get("hidden", 0)) == 0:
		_rows.add_child(_label("아직 발견된 광맥이 없어요.", 10))
	for vein: Dictionary in veins:
		var secured := str(vein.action) == "mine"
		var details := "위치 (%d, %d) · 등급 %d · 채굴력 %d · %s초당 +%s" % [int(vein.x), int(vein.y), int(vein.grade), int(vein.power),
			"확보 완료 · " if secured else "미확보 · 확보하면 ", format_quantity(float(vein.rate))]
		var caption := "확보됨" if secured else ("잠김 · %s 해금 필요" % vein.site_name if vein.action == "locked" else "광맥 확보")
		var actions := _add_row(str(vein.name), details, caption, "secure_vein", str(vein.id), str(vein.action) == "secure")
		var mine_button := _button("채굴하기 (+%s)" % format_quantity(float(vein.haul)), _perform.bind("mine_vein", str(vein.id)))
		mine_button.disabled = not secured
		actions.add_child(mine_button)
	if int(mining.get("hidden", 0)) > 0:
		var note := _label("미발견 광맥 %d개 — 걸어 다니며 가까이 가면 발견돼요." % int(mining.hidden), 10)
		note.add_theme_color_override("font_color", MUTED)
		_rows.add_child(note)
	_rows.add_child(_label("채굴장", 12))
	for group: Dictionary in mining.get("lines", []):
		if not group.unlocked:
			var names := PackedStringArray()
			for row: Dictionary in group.resources:
				names.append(str(row.name))
			var text := "아직 탐사하지 않은 채굴장이에요. 고유 광물: %s" % ", ".join(names)
			if not group.recipes.is_empty():
				text += " · 관련 제작품: " + ", ".join(PackedStringArray(group.recipes))
			# Same price and the same room for workers as 확장 above; only the base level stays.
			text += " · 탐사로 열어도 인부 정원 +%d명 (거점 레벨은 그대로)" % int(mining.base.get("cap_step", 0))
			var cost: Dictionary = group.cost
			_add_row("잠김 · " + str(group.name), text, "탐사 (%s)" % _cost_text(cost), "open_site", str(group.id),
				gold >= float(cost.gold) and _has_items(inventory, cost.products))
			continue
		for row: Dictionary in group.resources:
			var auto := float(row.auto)
			var rate := "자동 +%.1f/초" % auto if auto > 0.0 else "수동 채굴만 가능"
			var actions := _add_row("%s · %s" % [group.name, row.name], "보유 %s · %s" % [format_quantity(float(row.amount)), rate],
				"채굴 +%.1f" % float(row.manual), "mine", str(row.id), true)
			for kind: String in ["facility", "workforce"]:
				var lever: Dictionary = row[kind]
				var at_max := int(lever.level) >= int(lever.max)
				var label := "채굴 도구" if kind == "facility" else "인력"
				var button := _button("%s Lv.%d · %s" % [label, int(lever.level), "최대" if at_max else "%s %d개" % [row.name, int(lever.cost)]],
					_perform.bind("upgrade", "%s:%s" % [kind, row.id]))
				button.disabled = at_max or float(row.amount) < float(lever.cost)
				actions.add_child(button)

func _cost_text(cost: Dictionary) -> String:
	var text := "%s G" % format_quantity(float(cost.get("gold", 0)))
	var parts: Dictionary = cost.get("products", {})
	if not parts.is_empty():
		text += " + " + _describe_items(parts)
	return text

func _show_save_status(status: String) -> void:
	if not is_instance_valid(_save_indicator):
		return
	var label: String = SAVE_LABELS.get(status, "")
	var detail := str(_workshop.get("save_detail")) if is_instance_valid(_workshop) else ""
	if status == "loading" and not detail.is_empty():
		label += " (%s)" % detail
	var attention := status in SAVE_ATTENTION
	for indicator in [_save_indicator, _panel_save_indicator]:
		indicator.text = label
		indicator.add_theme_color_override("font_color", Color("ffc18c") if attention else PAPER)
	# Keep the import UI and its draft visible until the transaction answers.
	_overlay.process_mode = Node.PROCESS_MODE_DISABLED if status == "importing" else Node.PROCESS_MODE_INHERIT
	_update_recovery()
	# Re-render the save tab only when what it offers changed, not on every routine save, so a
	# selection being copied is not lost.
	if is_workshop_open() and _active_tab == TAB_SAVE and _workshop.has_method("save_notice"):
		if _save_notice_key(_workshop.call("save_notice")) != _save_tab_key:
			_rerender_save_tab()

# --- save recovery ------------------------------------------------------------------------------------

func _build_recovery(surface: Control) -> void:
	_recovery = ColorRect.new()
	_recovery.color = Color(0.03, 0.03, 0.04, 0.78)
	_recovery.mouse_filter = Control.MOUSE_FILTER_STOP
	_recovery.hide()
	surface.add_child(_recovery)
	_recovery.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color("2c2420"), Color("e0a36b"), 8))
	_recovery.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 24
	panel.offset_top = 18
	panel.offset_right = -24
	panel.offset_bottom = -18
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6)
	panel.add_child(layout)
	_recovery_title = _label("", 14)
	_recovery_title.add_theme_color_override("font_color", Color("ffc18c"))
	layout.add_child(_recovery_title)
	_recovery_message = _label("", 11)
	_recovery_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_recovery_message)
	_recovery_actions = HFlowContainer.new()
	_recovery_actions.add_theme_constant_override("h_separation", 6)
	_recovery_actions.add_theme_constant_override("v_separation", 4)
	layout.add_child(_recovery_actions)
	_recovery_text = TextEdit.new()
	_recovery_text.editable = false
	_recovery_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_recovery_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_recovery_text.add_theme_font_size_override("font_size", 10)
	_recovery_text.placeholder_text = "내보낸 저장이 여기에 나타나요. 전체 선택 후 복사해 보관하세요."
	_recovery_text.hide()
	layout.add_child(_recovery_text)

func _update_recovery() -> void:
	if not is_instance_valid(_recovery) or not is_instance_valid(_workshop) or not _workshop.has_method("save_notice"):
		return
	var notice: Dictionary = _workshop.call("save_notice")
	if not bool(notice.get("modal", false)):
		_recovery.hide()
		_recovery_status = ""
		_recovery_text.text = ""
		_recovery_text.hide()
		return
	if is_workshop_open():
		close_workshop()
	if _recovery_status != str(notice.status):
		_recovery_text.text = ""
		_recovery_text.hide()
	_recovery_status = str(notice.status)
	_recovery_title.text = str(notice.title)
	_recovery_message.text = str(notice.message)
	_fill_save_actions(_recovery_actions, notice.get("actions", []))
	_recovery.show()

func _fill_save_actions(container: Container, actions: Array) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	for action: Dictionary in actions:
		var button := _button(str(action.label), _on_save_action.bind(str(action.id), container == _recovery_actions))
		button.disabled = not bool(action.get("enabled", true))
		button.set_meta("save_action", str(action.id))
		container.add_child(button)

func _on_save_action(id: String, from_recovery: bool) -> void:
	if id == "download":
		_download_save()
		return
	var text := str(_workshop.call("save_action", id))
	if text.is_empty():
		_update_recovery()
		return
	if from_recovery:
		_recovery_text.text = text
		_recovery_text.show()
		_recovery_text.grab_focus()
		_recovery_text.select_all()
	elif is_instance_valid(_save_input):
		_save_input.text = text
		_save_draft = text
		_mark_draft_current()
		_select_save_text()
	_show_feedback("선택된 저장 텍스트를 복사해 보관하세요." + (" 파일로도 내려받았어요." if OS.has_feature("web") and (id == "export_raw" or (id == "export_current" and str(_workshop.get("save_status")) == "conflict")) else ""))
	_update_recovery()

func _save_notice_key(notice: Dictionary) -> String:
	var status := str(notice.get("status", ""))
	if status in ["pending", "saving", "saved", "importing", "loading", "idle"]:
		status = "ok"
	return status + "|" + JSON.stringify(notice.get("actions", [])) + "|" + str(_workshop.get("storage_persisted"))

func _rerender_save_tab() -> void:
	_save_input = null
	_refresh(true)

## The last messages, newest first (web log(): the 기록 list keeps 40).
var _log: Array[String] = []

func _show_feedback(message: String) -> void:
	if not message.is_empty():
		_log.push_front(message)
		if _log.size() > 40:
			_log.resize(40)
	if not is_node_ready():
		return
	if is_workshop_open():
		_panel_note.text = message
	else:
		_toast_text.text = message
		_toast.visible = not message.is_empty()
		_toast_timer.start(2.6)

func _item_id(item: Dictionary) -> String:
	return str(item.get("id", item.get("key", "")))

func _name_for(id: String) -> String:
	return id.trim_prefix("ore:") if Ores.is_new_ore(id) else str(_names.get(id, id))

func _has_items(inventory: Dictionary, required: Dictionary) -> bool:
	for id in required:
		if int(inventory.get(id, 0)) < int(required[id]):
			return false
	return true

func _describe_items(items: Dictionary) -> String:
	if items.is_empty():
		return "재료 없음"
	var parts := PackedStringArray()
	for id in items:
		parts.append("%s %d개" % [_name_for(str(id)), int(items[id])])
	return ", ".join(parts)

func _label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	return label

func _button(value: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 24
	button.pressed.connect(callback)
	return button

func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = preload("res://fonts/Galmuri9.ttf")
	theme.default_font_size = 11
	theme.set_color("font_color", "Label", PAPER)
	theme.set_color("font_color", "Button", PAPER)
	theme.set_color("font_hover_color", "Button", PAPER)
	theme.set_color("font_pressed_color", "Button", Color("fff4e1"))
	theme.set_color("font_focus_color", "Button", PAPER)
	theme.set_color("font_disabled_color", "Button", Color("a39282"))
	theme.set_stylebox("panel", "PanelContainer", _box(Color("292521"), Color("695241"), 3))
	theme.set_stylebox("normal", "Button", _box(Color("4b392d"), Color("866349"), 3))
	theme.set_stylebox("hover", "Button", _box(Color("604737"), Color("c39668"), 3))
	theme.set_stylebox("pressed", "Button", _box(Color("76563e"), Color("e4b77d"), 3))
	theme.set_stylebox("disabled", "Button", _box(Color("372d26"), Color("635044"), 3))
	theme.set_stylebox("focus", "Button", _box(Color.TRANSPARENT, Color("efc47d"), 3))
	return theme

func _box(fill: Color, border: Color, padding: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, padding)
	return box

func _render_tunnel(tunnel: Dictionary, completed: Dictionary, inventory: Dictionary, gold: float) -> void:
	if tunnel.is_empty():
		return
	if tunnel.open:
		_add_row("산맥 터널", "개통 완료 · 산 너머로 걸어갈 수 있어요.")
	elif bool(tunnel.get("building", int(tunnel.remaining) > 0)):
		var left := int(tunnel.remaining)
		_add_row("터널 공사 중", "%d:%02d 남음 · 게임을 꺼 두어도 공사는 계속돼요." % [left / 60, left % 60])
	else:
		var cost: Dictionary = tunnel.cost
		_add_row("터널 공사 의뢰", "%d G · %s · %d초 · 터널 굴착 연구 필요" % [cost.COMMISSION_GOLD, _describe_items(cost.COMMISSION_PRODUCTS), cost.DURATION_SEC],
			"의뢰", "order_tunnel", "tunnel", bool(completed.get("tunnelWork", false)) and gold >= cost.COMMISSION_GOLD and _has_items(inventory, cost.COMMISSION_PRODUCTS))

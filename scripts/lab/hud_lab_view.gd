extends Node
## HUD LAB: puts the compass and the map window on the world map, moves the bag, map and torch into slots at the
## bottom, and keeps the one destination. A child of the world map; only made while the lab is on.

const Lab := preload("res://scripts/lab/hud_lab.gd")
const Goals := preload("res://scripts/lab/hud_goals.gd")
const Compass := preload("res://scripts/lab/hud_compass.gd")
const MapWindow := preload("res://scripts/lab/hud_map.gd")

var map: Node2D
var economy: Node
var hud: CanvasLayer
var compass: Control
var window: CanvasLayer
var _caption: Label
var _slots: PanelContainer
var _map_slot: Button
var _torch_slot: Button
var _seen_zone := ""
var _check_left := 0.0
var _qa_callback: JavaScriptObject


func _ready() -> void:
	name = "HudLab"
	map = get_parent()
	economy = map._economy()
	hud = get_node("/root/Game")._hud
	if Lab.goal_world != map.state:
		Lab.goal_world = map.state
		Lab.goal = {}
	_seen_zone = _zone()
	if not _seen_zone.is_empty():
		Lab.goal = Goals.find("zone:" + _seen_zone, map.state, economy.state)
	var ui: CanvasLayer = map.get_node("WorldUI")
	ui.get_node("Minimap").hide()
	ui.get_node("Minimap").set_process(false)
	var region: Label = map._region_label
	region.position = Vector2(6, 4)
	region.clip_text = true
	region.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	region.size.x = 325
	compass = Compass.new()
	ui.add_child(compass)
	compass.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	compass.position = Vector2(get_viewport().get_visible_rect().size.x - Compass.DIAL - 5.0, 5.0)
	_caption = Label.new()
	_caption.add_theme_font_override("font", map.FONT)
	_caption.add_theme_font_size_override("font_size", 10)
	_caption.add_theme_color_override("font_outline_color", Color("211c18"))
	_caption.add_theme_constant_override("outline_size", 4)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ui.add_child(_caption)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_caption.offset_left = -150
	_caption.offset_right = -5
	_caption.offset_top = 61
	window = MapWindow.new()
	window.name = "MapWindow"
	window.setup(map.state, economy, map.player)
	add_child(window)
	window.chosen.connect(choose)
	if hud != null:
		_dress_hud()
	if OS.has_feature("web"):
		_qa_callback = JavaScriptBridge.create_callback(func(_args: Array) -> void:
			JavaScriptBridge.get_interface("window").__trial_compass_out = JSON.stringify(report()))
		JavaScriptBridge.get_interface("window").__trial_compass = _qa_callback


## The HUD outlives the scene, so it is rearranged once; the slots are found again after a scene change.
func _dress_hud() -> void:
	_slots = hud._bar.get_parent().get_node_or_null("LabSlots")
	if _slots == null:
		_slots = PanelContainer.new()
		_slots.name = "LabSlots"
		_slots.add_theme_stylebox_override("panel", MapWindow.box(MapWindow.PAPER, Color("8a6a3c"), 3))
		hud._bar.get_parent().add_child(_slots)
		hud._bar.get_parent().move_child(_slots, hud._bar.get_index())
		var line := HBoxContainer.new()
		line.name = "Line"
		line.add_theme_constant_override("separation", 3)
		_slots.add_child(line)
		var bag: Button = hud._inventory_button
		bag.reparent(line, false)
		for pair: Array in [["Map", "지도", "지도 열기 (M)"], ["Torch", "횃불", "횃불 놓기·줍기 (T)"]]:
			var button := Button.new()
			button.name = pair[0]
			button.text = pair[1]
			button.tooltip_text = pair[2]
			line.add_child(button)
		for button: Button in line.get_children():
			button.custom_minimum_size = Vector2(38, 26)
			button.focus_mode = Control.FOCUS_NONE # Space stays the world's action key after a click here
		# The gold stays at the top, left of the compass, with the save state under it.
		hud._bar.offset_right = -66
		hud._bar.offset_left = -132
		hud._bar.offset_top = 5
		hud._save_indicator.offset_right = -66
		hud._save_indicator.offset_left = -230
		hud._save_indicator.offset_top = 27
	var width := 126.0
	if DisplayServer.is_touchscreen_available():
		# the right half, beside the action button: a thumb on the stick (left half) never starts on a slot
		_slots.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		_slots.offset_right = -115
		_slots.offset_left = -115 - width
	else:
		_slots.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_slots.offset_left = -width / 2.0
		_slots.offset_right = width / 2.0
	_slots.offset_top = -39
	_slots.offset_bottom = -7
	_map_slot = _slots.get_node("Line/Map")
	_torch_slot = _slots.get_node("Line/Torch")
	_map_slot.pressed.connect(toggle_map)
	_torch_slot.pressed.connect(map.torch_act)
	_map_slot.disabled = false
	_torch_slot.disabled = false


func _exit_tree() -> void:
	# a place without this map (the house): the bag stays, the map and the torch have nothing to act on
	if is_instance_valid(_map_slot):
		_map_slot.disabled = true
		_torch_slot.disabled = true


func _zone() -> String:
	return str(economy.state.get("compass_goal", "")) if Goals.is_large(map.state) else ""


## One destination at most: choosing one replaces the last, "" clears it.
func choose(id: String) -> void:
	var next := Goals.find(id, map.state, economy.state) if not id.is_empty() else {}
	if Goals.arrived(next, map.player.position / 64.0):
		map.show_toast("이미 %s에 있어요." % next.name)
		next = {}
	_set_goal(next)


func _set_goal(next: Dictionary) -> void:
	Lab.goal = next
	if Goals.is_large(map.state):
		# a region is the destination the game already keeps; anything else is this session's only
		var zone := str(next.get("id", "")).trim_prefix("zone:") if str(next.get("id", "")).begins_with("zone:") else ""
		if zone != _zone():
			economy.set_compass_goal(zone)
		_seen_zone = zone
	if window.visible:
		window.goal_id = str(next.get("id", ""))
		window.refresh()


func toggle_map() -> void:
	if window.visible:
		window.close()
	elif not get_node("/root/Game").world_input_blocked():
		window.goal_id = str(Lab.goal.get("id", ""))
		window.open()


func map_is_open() -> bool:
	return window != null and window.visible


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_M:
		toggle_map()
		get_viewport().set_input_as_handled()
	elif window.visible:
		# the map is modal: Esc closes it, no other key reaches the world or the bag
		if key.physical_keycode == KEY_ESCAPE:
			window.close()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not is_instance_valid(map.player):
		return
	if hud != null:
		_slots.visible = hud._bar.visible and not hud._world_controls_hidden
		hud._torch.hide()
		hud._hint_card.position = Vector2(6, map._region_label.position.y + map._region_label.size.y + 3)
	var zone := _zone()
	if zone != _seen_zone: # picked or cleared in the bag
		_seen_zone = zone
		if not zone.is_empty():
			Lab.goal = Goals.find("zone:" + zone, map.state, economy.state)
		elif str(Lab.goal.get("id", "")).begins_with("zone:"):
			Lab.goal = {}
	_check_left -= delta
	if _check_left <= 0.0 and not Lab.goal.is_empty():
		_check_left = 0.5
		if Goals.find(Lab.goal.id, map.state, economy.state).is_empty(): # a finished journal goal
			_set_goal({})
	var here: Vector2 = map.player.position / 64.0
	if Goals.arrived(Lab.goal, here):
		map.show_toast("도착: " + str(Lab.goal.name))
		_set_goal({})
	var view: float = map.get_viewport().get_canvas_transform().get_rotation()
	var set_now := not Lab.goal.is_empty()
	compass.point(view, set_now, Goals.bearing(here, Lab.goal.at, view) if set_now else 0.0)
	_caption.text = "%s\n%d칸" % [Lab.goal.name, roundi(here.distance_to(Lab.goal.at))] if set_now else ""


## Test aid (window.__trial_compass on the web): reports only.
func report() -> Dictionary:
	var to_window := get_viewport().get_final_transform()
	var area := func(c: Control) -> Variant:
		if not c.is_visible_in_tree():
			return null
		var r: Rect2 = to_window * c.get_global_rect()
		return [r.position.x, r.position.y, r.size.x, r.size.y]
	var rects := {"compass": area.call(compass), "chart": area.call(window.chart), "close": area.call(window.close_button),
		"clear": area.call(window.clear_button), "view": area.call(window.view_button)}
	if hud != null:
		rects.merge({"bag": area.call(hud._inventory_button), "map": area.call(_map_slot), "torch": area.call(_torch_slot)})
	var rows := {}
	for id: String in window.row_buttons:
		rows[id] = area.call(window.row_buttons[id])
	var targets: Array = []
	for entry: Dictionary in Goals.list(map.state, economy.state):
		targets.append({"id": entry.id, "name": entry.name, "x": entry.at.x, "y": entry.at.y})
	var here: Vector2 = map.player.position / 64.0
	return {"north": compass.north, "extend": compass.extend, "needle": compass.shown_angle, "goal": str(Lab.goal.get("id", "")),
		"bearing": Goals.bearing(here, Lab.goal.at) if not Lab.goal.is_empty() else null, "caption": _caption.text,
		"map_open": window.visible, "rects": rects, "rows": rows, "targets": targets, "player": [here.x, here.y],
		"minimap": map.get_node("WorldUI/Minimap").visible, "torches": map.state.torches.size(), "toast": map._toast.text,
		"world": map.state.seeded.get("size", 0), "persistence": economy.persistence_enabled, "compass_goal": economy.state.get("compass_goal", "")}

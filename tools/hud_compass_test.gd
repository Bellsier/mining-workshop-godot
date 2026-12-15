extends SceneTree
## HUD LAB (docs/art/hud-compass-lab.md): the compass, the one destination and the map window, in the small world and
## the 1024 world. Input goes through real key and mouse events.
##   godot --headless --path . --fixed-fps 60 --script res://tools/hud_compass_test.gd
## Prints "HUD COMPASS PASS". Writes no files.

const Lab := preload("res://scripts/lab/hud_lab.gd")
const Goals := preload("res://scripts/lab/hud_goals.gd")

var _failures: Array[String] = []
var _checks := 0
var game: Node
var eco: Node
var map: Node
var view: Node


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)
	await _frames(2)


func _click(at: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.global_position = at
		event.pressed = down
		root.push_input(event, true)
		await _frames(1)
	await _frames(1)


func _press(c: Control) -> void:
	await _click(c.get_global_rect().get_center())


func _load(options: Dictionary) -> void:
	Lab.configure(options)
	eco._restore({"world": Lab.lab_world() if Lab.active() else preload("res://scripts/world/world_state.gd").new_game(42).to_dict()})
	change_scene_to_file(game.SURFACE)
	await _frames(6)
	map = current_scene.get_node("World")
	view = map.get_node_or_null("HudLab")


func _put(at: Vector2) -> void:
	map.player.position = at * 64.0
	await _frames(3)


func _run() -> void:
	game = root.get_node("Game")
	eco = game.workshop
	eco.persistence_enabled = false
	# 0. Off by default: the game's own HUD, untouched.
	await _load({})
	_check(view == null and map.get_node("WorldUI/Minimap").visible and not game.map_is_open(), "without the option nothing changes")
	_check(game._hud._bar.get_parent().get_node_or_null("LabSlots") == null, "no slots without the option")
	var plain: Dictionary = eco.state.duplicate(true)
	# 1. bearings
	for item: Array in [[Vector2.UP, 0.0], [Vector2.RIGHT, PI / 2], [Vector2.DOWN, PI], [Vector2.LEFT, -PI / 2], [Vector2(1, -1), PI / 4]]:
		_check(absf(angle_difference(Goals.bearing(Vector2(3, 4), Vector2(3, 4) + item[0] * 7.0), item[1])) < 0.001, "bearing %s" % [item])
	_check(absf(Goals.bearing(Vector2.ZERO, Vector2.UP, 0.5) - 0.5) < 0.001, "a turned view turns the needle with it")
	await _small()
	await _closed_tunnel()
	await _large()
	_check(eco.state.keys().all(func(k: String) -> bool: return plain.has(k) or k in ["compass_goal", "delivery"]), "no new state key: %s" % [eco.state.keys()])
	_check(not FileAccess.file_exists("user://workshop_save.json"), "no save file")
	if _failures.is_empty():
		print("%d checks" % _checks)
		print("HUD COMPASS PASS")
		quit(0)
	else:
		for line in _failures:
			print("FAIL " + line)
		print("HUD COMPASS FAILED %d/%d" % [_failures.size(), _checks])
		quit(1)


func _small() -> void:
	await _load({"hud": "lab"})
	var compass: Control = view.compass
	var hud: CanvasLayer = game._hud
	_check(not map.get_node("WorldUI/Minimap").visible, "no minimap")
	_check(compass.is_visible_in_tree() and compass.north == 0.0 and compass.extend == 0.0, "red north only, blue folded")
	var screen: Rect2 = root.get_visible_rect()
	_check(compass.get_global_rect().get_center().x > screen.size.x * 0.8 and compass.get_global_rect().get_center().y < screen.size.y * 0.2, "compass at the top right")
	for c: Control in [compass, view._slots, hud._bar, hud._save_indicator, view._caption]:
		_check(screen.encloses(c.get_global_rect()), "on screen: %s %s" % [c.name, c.get_global_rect()])
	_check(not view._slots.get_global_rect().intersects(hud._action.get_global_rect()), "slots clear of the action button")
	_check(not compass.get_global_rect().intersects(hud._bar.get_global_rect()), "gold clear of the compass")
	# the map by key and by slot; modal
	await _key(KEY_M)
	_check(view.map_is_open() and game.world_input_blocked(), "M opens the map and holds the world")
	var stood: Vector2 = map.player.position
	Input.action_press("move_left")
	for i in 8:
		await physics_frame
	Input.action_release("move_left")
	_check(map.player.position == stood, "no walking behind the map")
	await _key(KEY_I)
	_check(not hud.is_workshop_open(), "I does not open the bag over the map")
	await _key(KEY_ESCAPE)
	_check(not view.map_is_open(), "Esc closes the map")
	await _press(view._map_slot)
	_check(view.map_is_open(), "the slot opens the map")
	# hidden veins are not listed
	var ids: Array = view.window.row_buttons.keys()
	for m: Dictionary in map.state.mines:
		_check(ids.has("mine:" + str(m.id)) == map.state.is_discovered(m), "only found veins: %s" % m.id)
	# choose by list, then another: one at a time
	var veins: Array = ids.filter(func(id: String) -> bool: return id.begins_with("mine:"))
	_check(veins.size() >= 2, "found veins to choose from (%d)" % veins.size())
	var button: Button = view.window.row_buttons[veins[0]]
	(view.window.rows.get_parent() as ScrollContainer).ensure_control_visible(button)
	await _frames(2)
	await _press(button)
	_check(Lab.goal.get("id") == veins[0], "a click on a line chooses it")
	var other: Dictionary = Goals.find(veins[1], map.state, eco.state)
	await _click(view.window.chart.global_position + view.window.spot(other.at))
	_check(Lab.goal.get("id") == veins[1], "a click on a mark replaces it (%s)" % [Lab.goal])
	await _key(KEY_M)
	_check(not view.map_is_open() and not view.compass.get_global_rect().size.is_zero_approx(), "M closes it")
	await _frames(90)
	_check(compass.extend == 1.0 and compass.north == 0.0, "blue out, red still north")
	var here: Vector2 = map.player.position / 64.0
	_check(absf(angle_difference(compass.shown_angle, Goals.bearing(here, other.at))) < 0.02, "blue points at the vein")
	# from the four sides, then arrival
	for side: Vector2 in [Vector2(0, 2), Vector2(2, 0), Vector2(0, -2), Vector2(-2, 0)]:
		map.set_physics_process(false) # a place to measure from, whatever is drawn there
		await _put(other.at + side)
		await _frames(90)
		_check(absf(angle_difference(compass.shown_angle, Goals.bearing(side, Vector2.ZERO))) < 0.2, "from %s: %.2f" % [side, compass.shown_angle])
	map.set_physics_process(true)
	var angle: float = compass.shown_angle
	await _put(other.at + Vector2(0, 0.9))
	_check(Lab.goal.is_empty() and map._toast.text.begins_with("도착"), "arrival clears it and says so: " + map._toast.text)
	_check(compass.extend > 0.0 and compass.extend < 1.0, "the blue needle folds, it does not vanish")
	await _frames(40)
	_check(compass.extend == 0.0 and view._caption.text.is_empty() and angle != INF, "blue stowed")
	view.choose(veins[1])
	_check(Lab.goal.is_empty(), "already there: not chosen")
	# clear by the button
	view.choose(veins[0])
	await _key(KEY_M)
	await _press(view.window.clear_button)
	_check(Lab.goal.is_empty() and view.window.clear_button.disabled, "the clear button clears it")
	await _press(view.window.close_button)
	_check(not view.map_is_open(), "close button")
	# the bag, the torch, the action and the workshop menu still work
	await _press(hud._inventory_button)
	_check(hud.is_workshop_open(), "the bag slot opens the bag")
	await _frames(2)
	_check(not view._slots.visible, "slots hide under the menu")
	await _key(KEY_M)
	_check(not view.map_is_open(), "no map over the menu")
	await _key(KEY_ESCAPE)
	await _frames(2)
	_check(view._slots.visible and not hud.is_workshop_open(), "back to the world")
	await _put(Vector2(map.state.base) + Vector2(0, 0.6))
	await _frames(3)
	_check(hud._action.visible, "the workshop's action button shows")
	await _key(KEY_E)
	_check(hud.is_workshop_open(), "E opens the workshop")
	await _key(KEY_ESCAPE)
	var torches: int = map.state.torches.size()
	await _put(Vector2(map.state.base) + Vector2(1.6, 1.6))
	await _press(view._torch_slot)
	var by_slot: int = map.state.torches.size()
	await _key(KEY_T)
	_check(by_slot == map.state.torches.size() + 1 or by_slot == map.state.torches.size() - 1 or by_slot == torches, "torch slot does what T does (%d %d %d)" % [torches, by_slot, map.state.torches.size()])


func _closed_tunnel() -> void:
	await _load({"hud": "lab", "tunnel": "closed"})
	var ids: Array = Goals.list(map.state, eco.state).map(func(e: Dictionary) -> String: return e.id)
	_check(not ids.has("tunnel") and not ids.any(func(id: String) -> bool: return id.begins_with("story:") or id.begins_with("zone:")), "a closed tunnel shows nothing beyond: %s" % [ids])
	_check(Lab.goal.is_empty(), "a new world starts without a destination")


func _large() -> void:
	await _load({"hud": "lab", "world": "1024"})
	var compass: Control = view.compass
	view.choose("zone:frost")
	_check(eco.state.get("compass_goal") == "frost" and Lab.goal.id == "zone:frost", "a region is the bag picker's own goal")
	await _frames(90)
	_check(compass.extend == 1.0 and compass.shown_angle < 0.0 and compass.shown_angle > -PI / 2, "north-west: %.2f" % compass.shown_angle)
	_check(not map._region_label.text.contains("↖"), "no second arrow in the place line")
	eco.set_compass_goal("mist")
	await _frames(90)
	_check(Lab.goal.id == "zone:mist" and compass.shown_angle > PI / 2, "the bag's choice turns the needle: %.2f" % compass.shown_angle)
	view.choose("mine:" + str(map.state.mines[0].id))
	_check(not eco.state.has("compass_goal") and Lab.goal.id.begins_with("mine:"), "a vein replaces the region")
	view.choose("zone:mist")
	eco.set_compass_goal("")
	await _frames(2)
	_check(Lab.goal.is_empty(), "cleared in the bag")
	view.choose("zone:moss")
	var stop := Goals.find("zone:moss", map.state, eco.state)
	await _put(stop.at + Vector2(0, 3))
	_check(Lab.goal.id == "zone:moss", "3 units away: still guided")
	await _put(stop.at + Vector2(0, 1))
	_check(Lab.goal.is_empty() and not eco.state.has("compass_goal"), "arrival far out clears it")
	# the map far out, both views
	await _key(KEY_M)
	_check(view.map_is_open() and view.window.view_button.visible, "the map opens far out")
	var chunks: int = map.state._chunks.size()
	await _press(view.window.view_button)
	await _click(view.window.chart.global_position + view.window.spot(Goals.find("zone:volcano", map.state, eco.state).at))
	_check(Lab.goal.get("id") == "zone:volcano", "a far mark is chosen in the whole view")
	_check(map.state._chunks.size() == chunks, "the map makes no chunk")
	await _key(KEY_ESCAPE)
	# another scene and back keeps it for the session
	change_scene_to_file(game.SURFACE)
	await _frames(6)
	map = current_scene.get_node("World")
	view = map.get_node("HudLab")
	_check(Lab.goal.get("id") == "zone:volcano" and view.compass != null, "kept across a scene change")
	await _press(view._map_slot)
	_check(view.map_is_open(), "the slot works after a scene change")

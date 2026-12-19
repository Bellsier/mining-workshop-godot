extends SceneTree
## LIFE AND RELATIONS (candidate) in the real scenes, offline, no save written:
## 1. E next to a resident who is only a friend gives the ordinary talk line (no window);
## 2. once a choice beyond talking is open, E opens the relation menu above the HUD; walking and map actions
##    stop while it is open; a greyed choice says why; choosing confess answers and shows the title card;
##    Esc closes it and the world moves again;
## 3. a spouse at their home hours stands in their corner of the house and greets with E; at work hours the
##    corner is empty (their own job and routine go on).
##   godot --headless --path . --fixed-fps 60 --script res://tools/relations_scene_test.gd
## Prints "RELATIONS SCENE PASS (<checks> checks)" and exits 0, or lists failures and exits 1.

const Residents := preload("res://scripts/world/village_residents.gd")

var _failures := 0
var _checks := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("RELATIONS SCENE FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _arrive(scene: String) -> Node:
	for i in 240:
		await process_frame
		if current_scene != null and current_scene.name == scene and current_scene.has_node("Player"):
			await _frames(6)
			return current_scene
	return null


func _press(map: Node, id: String) -> void:
	var r: Dictionary = map.residents.outdoors().filter(func(x: Dictionary) -> bool: return x.id == id)[0]
	map.player.position = map.to_px(r.at + Vector2(0.3, 0.3))
	map._target = {"type": "villager", "id": id, "x": r.at.x, "y": r.at.y, "label": "%s와 대화" % r.name}
	map.interact(map.context_id(map._target))


func _run() -> void:
	var game := root.get_node("Game")
	var eco: Node = game.workshop
	eco.persistence_enabled = false
	eco.model_setting_path = "user://__never_written_npc_model.cfg"
	eco._restore({})
	eco.state.active_seconds = 900 * 6 + 160.0 # day 6, about 10 o'clock: people are out
	game.go(game.SURFACE, "Start")
	var scene := await _arrive("WorldMap")
	var map: Node = scene.get_node("World")
	await _frames(10)
	var out: Array = map.residents.outdoors().map(func(x: Dictionary) -> String: return x.id)
	_check("merchant" in out and "gardener" in out, "merchant and gardener are out (%s)" % [out])

	# 1. a friend: the plain talk
	_press(map, "merchant")
	_check(not map.relation_menu.is_open() and int(eco.state.residents.merchant.days) == 1, "a new friend gets the talk line, no window")

	# 2. a close friend: the menu
	eco.state.residents["gardener"] = {"days": 5, "last": 5, "talks": 9}
	_press(map, "gardener")
	var menu: Node = map.relation_menu
	_check(menu.is_open() and game.dialog_is_open() and game.world_input_blocked(), "E opens the relation menu and blocks the world")
	var modal: CanvasLayer = menu.get_parent()
	_check(modal.layer > game._hud.layer and (modal.get_node("DialogBlocker") as Control).visible, "drawn above the HUD with a blocker")
	await _frames(2)
	var labels: Array = menu._choices.get_children().map(func(b: Button) -> String: return b.text)
	_check(labels.has("이야기하기") and labels.has("마음 전하기"), "talk and confess are offered (%s)" % [labels])
	var start: Vector2 = map.player.position
	Input.action_press("move_right")
	for f in 6:
		await physics_frame
	Input.action_release("move_right")
	_check(map.player.position == start, "the player does not move while the menu is open")
	var r: Dictionary = menu.choose("confess")
	_check(r.ok and eco.relations().partner == "gardener" and menu._card.visible and menu._card.text.contains("고백"), "confess: a yes and the title card")
	await _frames(2)
	labels = menu._choices.get_children().map(func(b: Button) -> String: return b.text)
	var greyed: Array = menu._choices.get_children().filter(func(b: Button) -> bool: return b.disabled).map(func(b: Button) -> String: return b.text)
	_check(labels.any(func(t: String) -> bool: return t.begins_with("광장 산책")) and greyed.any(func(t: String) -> bool: return t.begins_with("청혼하기 (")), "dates open, the proposal greyed with its reason (%s)" % [greyed])
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc, true)
	await _frames(3)
	_check(not menu.is_open() and not game.world_input_blocked(), "Esc closes it and the world moves again")
	_press(map, "merchant")
	_check(not menu.is_open(), "another friend still gets the plain talk")

	# 3. the spouse at home
	eco.state["relations"] = {"partner": "gardener", "stage": "married", "since": 3, "married_day": 3}
	eco.state.active_seconds = 900 * 6 + 600.0 # 22 o'clock: the gardener is home (20:00-6:00)
	game.go("res://scenes/world/house.tscn", "Start")
	var house := await _arrive("House")
	var room: Node = house.get_node("World")
	var slot_now := str(Residents.slot(Residents.find("gardener"), Residents.hour_of(float(eco.state.active_seconds)))[0])
	_check(slot_now == "home" and room.partner_id == "gardener", "the spouse is home at home hours (%s, %s)" % [slot_now, room.partner_id])
	_check(room.context_at(room.PARTNER_CORNER * room.UNIT) == "home:partner", "E next to their corner")
	room.interact("home:partner")
	_check(room.greeting.begins_with("솔"), "they greet: " + room.greeting)
	eco.state.active_seconds = 900 * 8 + 300.0 # 14 o'clock: at the garden
	game.go(game.SURFACE, "Start")
	await _arrive("WorldMap")
	game.go("res://scenes/world/house.tscn", "Start")
	house = await _arrive("House")
	_check(house.get_node("World").partner_id == "", "at work hours the corner is empty")

	if _failures == 0:
		print("RELATIONS SCENE PASS (%d checks)" % _checks)
	quit(0 if _failures == 0 else 1)

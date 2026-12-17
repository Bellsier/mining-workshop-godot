extends Node2D

const Regions := preload("res://scripts/expedition/regions.gd")
const Temple := preload("res://scripts/expedition/temple.gd")
const Guidance := preload("res://scripts/expedition/guidance.gd")
const FONT := preload("res://fonts/Galmuri9.ttf")
const STEPS := {"up": Vector2i.UP, "down": Vector2i.DOWN, "left": Vector2i.LEFT, "right": Vector2i.RIGHT}
const KEYS := {KEY_W: "up", KEY_UP: "up", KEY_S: "down", KEY_DOWN: "down", KEY_A: "left", KEY_LEFT: "left",
	KEY_D: "right", KEY_RIGHT: "right", KEY_E: "use", KEY_SPACE: "use", KEY_R: "dose", KEY_I: "notebook", KEY_ESCAPE: "exit"}

@onready var game: Node = get_node("/root/Game")
var region: String
var room: Node2D
var temple: RefCounted
var status: Label
var message: Label
var action: Button
var retreat: Button
var echo: AudioStreamPlayer
var finished := false
var direction_held := ""
var repeat_after := 0.0
var direction_buttons := {}
var direction_pointer := -2
const NO_POINTER := -2
const MOUSE_POINTER := -1

func _ready() -> void:
	region = game.expedition_region
	if not Regions.PORTALS.has(region):
		game.leave_expedition()
		return
	game._transitioning = false
	game.report("Expedition/" + region, Vector2(1, 3), "")
	if region == "temple":
		temple = Temple.new()
		temple.restore(game.workshop.world.expedition.get("temple"), game.workshop.world.expedition)
		room = preload("res://scripts/expedition/temple_view.gd").new()
		room.model = temple
	else:
		room = preload("res://scripts/expedition/topdown.gd").new()
		room.region = region
		room.progress = game.workshop.world.expedition
	add_child(room)
	status = _label(Rect2(8, 3, 362, 20), 11)
	message = _label(Rect2(153, 215, 180, 50), 10)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if region == "temple":
		_setup_audio()
		_button("항정신제", Rect2(341, 185, 130, 31), "dose")
	_button("수첩", Rect2(397, 1, 74, 26), "notebook")
	_button("↑", Rect2(51, 205, 44, 31), "up")
	_button("←", Rect2(4, 237, 44, 32), "left")
	_button("↓", Rect2(51, 237, 44, 32), "down")
	_button("→", Rect2(98, 237, 44, 32), "right")
	action = _button("조사", Rect2(341, 217, 130, 26), "use")
	retreat = _button("지상으로", Rect2(341, 244, 130, 26), "exit")
	get_viewport().size_changed.connect(_center)
	_center()
	message.text = _entry_message()
	_refresh()

## The first line on entering. In the temple it follows the saved seal progress, as the journal's objective
## does (guidance.gd _temple): the warning mural at 0/2, the second circuit at 1/2, the remaining ending at 2/2.
func _entry_message() -> String:
	if region != "temple":
		return "빛나는 조사 지점 위에서 행동"
	var goal: Dictionary = Guidance._temple(game.workshop.world.expedition)
	return str(goal.local) if not goal.is_empty() else "두 결말을 모두 보았다 · 지상으로 돌아가자"

func _center() -> void:
	position = ((get_viewport_rect().size - Vector2(480, 270)) * 0.5).floor()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(-position, get_viewport_rect().size), Color("#181e23"))

func _label(rect: Rect2, font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.position = rect.position
	label.size = rect.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label

func _button(text: String, rect: Rect2, id: String) -> Button:
	var button := Button.new()
	button.name = "Action_" + id
	button.text = text
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", FONT)
	button.add_theme_font_size_override("font_size", 11)
	if STEPS.has(id):
		# Movement is handled by native pointer events. Keep the buttons as visual controls.
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		direction_buttons[id] = button
	else:
		button.pressed.connect(_command.bind(id))
	add_child(button)
	return button

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_press_direction(event.index, event.position)
		else:
			_release_direction(event.index)
	elif event is InputEventScreenDrag:
		_move_direction_pointer(event.index, event.position)
	elif event.device != InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_direction(MOUSE_POINTER, event.position)
			else:
				_release_direction(MOUSE_POINTER)
		elif event is InputEventMouseMotion:
			_move_direction_pointer(MOUSE_POINTER, event.position)


func _press_direction(pointer: int, at: Vector2) -> void:
	if direction_pointer != NO_POINTER or _movement_blocked():
		return
	for id: String in direction_buttons:
		if direction_buttons[id].get_global_rect().has_point(at):
			direction_pointer = pointer
			direction_held = id
			repeat_after = 0.33
			direction_buttons[id].set_pressed_no_signal(true)
			get_viewport().set_input_as_handled()
			_command(id)
			return


func _release_direction(pointer: int) -> void:
	if pointer == direction_pointer:
		_cancel_direction()
		get_viewport().set_input_as_handled()


func _move_direction_pointer(pointer: int, at: Vector2) -> void:
	if pointer != direction_pointer:
		return
	if not direction_held.is_empty() and not direction_buttons[direction_held].get_global_rect().has_point(at):
		_stop_repeat()
	get_viewport().set_input_as_handled()


func _stop_repeat() -> void:
	if not direction_held.is_empty():
		direction_buttons[direction_held].set_pressed_no_signal(false)
		direction_held = ""


func _cancel_direction() -> void:
	_stop_repeat()
	direction_pointer = NO_POINTER


func _movement_blocked() -> bool:
	return finished or game._transitioning or game.workshop_is_open() or game.workshop.input_frozen()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_EXIT_TREE]:
		_cancel_direction()


func _process(delta: float) -> void:
	if direction_held.is_empty():
		return
	if _movement_blocked():
		_cancel_direction()
		return
	repeat_after -= delta
	if repeat_after <= 0.0:
		repeat_after = 0.16
		_command(direction_held)


func _unhandled_key_input(event: InputEvent) -> void:
	if game.workshop_is_open():
		return
	if not event is InputEventKey or not event.pressed or not KEYS.has(event.physical_keycode):
		return
	var id: String = KEYS[event.physical_keycode]
	if event.echo and id not in STEPS:
		return
	_command(id)
	get_viewport().set_input_as_handled()

func _command(id: String) -> void:
	if game._transitioning or (game.workshop.input_frozen() and id != "exit"):
		return
	if id == "exit":
		_cancel_direction()
		game.leave_expedition()
		return
	if id == "notebook":
		_cancel_direction()
		game.open_expedition_notebook()
		return
	if game.workshop_is_open() or finished:
		return
	if region == "temple":
		_temple_command(id)
	elif STEPS.has(id):
		if not room.step(STEPS[id]):
			message.text = "길이 막혀 있다"
		else:
			message.text = ""
	elif id == "use" and not room.target().is_empty():
		message.text = game.workshop.expedition_action(region, room.target())
	_refresh()

func _temple_command(id: String) -> void:
	match id:
		"up", "down":
			if temple.step(1 if id == "up" else -1):
				if temple.fear >= 20 and temple.moves % 5 == 0:
					echo.play()
				message.text = "발소리가 뒤에서 들린다" if temple.fear >= 55 else ""
				if temple.fear >= 100:
					temple.recover_at_entrance()
					message.text = "방향을 잃었다 · 입구 벽화에서 정신을 차렸다"
			else:
				message.text = "발밑에 돌벽이 닿는다"
		"left", "right":
			temple.turn(-1 if id == "left" else 1)
		"use":
			var before: int = temple.endings.size()
			message.text = temple.use()
			if temple.endings.size() > before:
				finished = true
				room.ending = temple.endings.back()
				retreat.text = "엔딩 · 지상으로"
		"dose":
			message.text = temple.medicate()
	game.workshop.record_temple(temple.checkpoint(), temple.endings)

func _refresh() -> void:
	var p: Vector2i = room.pos if temple == null else temple.pos
	if temple == null:
		var info: Dictionary = Regions.ROOMS[region]
		var target: String = room.target()
		var extra := ""
		if region == "swamp":
			extra = "  ·  배수기 가동 / 저수위" if room.progress.has("swamp_open") else "  ·  고수위"
		status.text = str(info.title) + extra
		room.objective = ""
		for goal: Dictionary in game.workshop.expedition_goals():
			if goal.region == region:
				room.objective = goal.site
				break
		action.text = "조사" if target.is_empty() else info.sites[target][1]
		action.disabled = target.is_empty()
	else:
		status.text = "고대 사원  |  환각 %d%%  ·  항정신제 %d  ·  봉인 %d/2" % [roundi(temple.fear), temple.doses, temple.circuit]
		action.text = Temple.MARKS.get(p, "둘러보기")
		action.disabled = finished
	room.queue_redraw()
	game.report("Expedition/" + region, Vector2(p), str(temple.facing) if temple != null else "")

func _setup_audio() -> void:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 12000
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var bytes := PackedByteArray()
	bytes.resize(18000)
	for i in range(9000):
		var time := i / 12000.0
		var envelope := sin(minf(1.0, time / 0.75) * PI)
		var tone := sin(time * TAU * (83.0 - time * 14.0)) + 0.6 * sin(time * TAU * 134.0)
		bytes.encode_s16(i * 2, roundi(tone * envelope * 1800))
	wave.data = bytes
	echo = AudioStreamPlayer.new()
	echo.stream = wave
	echo.volume_db = -17.0
	echo.bus = "Sfx"
	add_child(echo)

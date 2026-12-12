extends SceneTree
## The resident dialog window (Ui pilot, scripts/world/npc_dialog.gd), offline (no model, no network).
##   godot --headless --path . --script res://tools/npc_dialog_test.gd
## 1. E next to Ui opens the window and she greets with a built-in line; while it is open the player cannot
##    move or trigger map actions, and E again does nothing extra.
## 2. Typed words go out as a Contract v1 "talk" request with player_text (cut to 200 characters); empty or
##    blank input sends nothing; only one request at a time.
## 3. Esc / the close button close the window and cancel a waiting request; its late reply is ignored; reopening
##    starts a fresh greeting. Leaving the map cancels too and nothing calls back into a freed window.
## 4. Talking changes no game state and the typed words are not kept in the state (so never in the save).
## Prints "NPC DIALOG PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const World := preload("res://scripts/world/world_state.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := root.get_node("Game")
	var economy: Node = game.workshop
	economy.persistence_enabled = false
	economy.model_setting_path = "user://__never_written_npc_model.cfg"
	var world := World.new_game(42, true, 12345)
	world.seeded["size"] = 1024
	economy._restore({"world": world.to_dict()})
	change_scene_to_file(game.SURFACE)
	for frame in 4:
		await process_frame
	var map: Node = current_scene.get_node("World")
	var dialog: Node = map.dialog
	_check(dialog != null and not dialog.is_open(), "the dialog exists and starts closed")

	var ui: Vector2 = map._resident_position(economy, "ui")
	map.player.position = map.to_px(ui + Vector2(0.3, 0.3))
	var found: Dictionary = map.find_target(ui + Vector2(0.3, 0.3), "down")
	map._target = found
	var before := _gameplay(economy.state)

	# 1. Open and greet.
	_talk_to_ui(map, economy)
	await _settle(economy)
	_check(dialog.is_open() and dialog.shown.size() == 1 and not str(dialog.shown[0]).is_empty(),
		"E next to Ui opens the dialog with a greeting (%s)" % [dialog.shown])
	_check(game.dialog_is_open() and game.world_input_blocked(), "an open dialog blocks walking and map actions")
	await process_frame
	var hud: CanvasLayer = game._hud
	var modal: CanvasLayer = dialog.get_parent()
	_check(modal.layer > hud.layer and (modal.get_node("DialogBlocker") as Control).visible,
		"the dialog is drawn above the HUD with a blocker behind it (layer %d over %d)" % [modal.layer, hud.layer])
	_check(not hud._action.visible and not hud._context_hint.visible and not map._region_label.visible,
		"the world action button, key hint and place line are hidden while the dialog is open")
	var start: Vector2 = map.player.position
	Input.action_press("move_right")
	for frame in 6:
		await physics_frame
	Input.action_release("move_right")
	_check(map.player.position == start, "the player does not move while the dialog is open")
	_talk_to_ui(map, economy)
	await _settle(economy)
	_check(dialog.shown.size() == 1, "E on Ui again keeps the open talk (no second greeting)")

	# 2. Talk.
	dialog.entry.text = "   "
	dialog.send_text()
	_check(dialog.pending_id.is_empty() and dialog.shown.size() == 1, "blank input sends nothing")
	dialog.entry.text = "안녕하세요, 물가는 어때요?"
	dialog.send_text()
	_check(not dialog.pending_id.is_empty() or dialog.shown.size() == 2, "typed words go out")
	await _settle(economy)
	_check(dialog.shown.size() == 2 and dialog.entry.text.is_empty(), "a reply comes and the box is cleared (%s)" % [dialog.shown])
	var req: Dictionary = economy.npc_request("ui", "probe", "talk", "물가", "가".repeat(300).left(200))
	_check(str(req.player_text).length() == 200 and req.event == "talk", "npc_request carries player_text")
	_check(dialog.entry.keep_editing_on_text_submit, "Enter keeps the box editing so Korean input stays on")
	dialog.entry.grab_focus()
	var beside := InputEventMouseButton.new()
	beside.button_index = MOUSE_BUTTON_LEFT
	beside.pressed = true
	beside.position = Vector2(4, 4)
	dialog._input(beside)
	_check(not dialog.entry.has_focus(), "a press beside the box takes its focus away (it is clicked again to type)")
	dialog.entry.grab_focus()
	var inside := beside.duplicate()
	inside.position = dialog.entry.get_global_rect().get_center()
	dialog._input(inside)
	_check(dialog.entry.has_focus(), "a press on the box keeps its focus")
	dialog.entry.text = "나".repeat(250)
	_check(dialog.entry.text.length() <= 200, "the text box holds at most 200 characters")
	await _settle(economy)

	# 3. Cancel: hold a request open with a client that never answers, then close.
	var silent := SilentClient.new()
	economy.npc_talk.client = silent
	dialog.entry.text = "기다려 줄래요?"
	dialog.send_text()
	var waiting: String = dialog.pending_id
	_check(not waiting.is_empty() and economy.npc_talk.is_busy("ui"), "a request is waiting")
	dialog.entry.text = "또 보낼게요"
	dialog.send_text()
	_check(silent.requests.size() == 1, "only one request at a time")
	var shown_before: int = dialog.shown.size()
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.physical_keycode = KEY_ESCAPE
	dialog._unhandled_key_input(esc)
	_check(not dialog.is_open() and dialog.pending_id.is_empty() and not economy.npc_talk.is_busy("ui"),
		"Esc closes the window and cancels the waiting request")
	_check(silent.cancelled.has(waiting), "the client is told to stop")
	silent.answer_late(waiting)
	await process_frame
	_check(dialog.shown.size() == shown_before and not dialog.is_open(), "a late reply after closing is ignored")
	_check(not game.dialog_is_open() and not game.world_input_blocked(), "closing gives the player control back")
	await process_frame
	_check(not (dialog.get_parent().get_node("DialogBlocker") as Control).visible and map._region_label.visible
		and game._hud._action.visible == not game._hud._action_label.is_empty(), "closing brings the world controls back")

	economy.npc_talk.client = null
	_talk_to_ui(map, economy)
	await _settle(economy)
	_check(dialog.is_open() and dialog.shown.size() == 1, "reopening starts a fresh greeting (%s)" % [dialog.shown])
	dialog.entry.grab_focus()
	dialog._on_entry_input(esc)
	_check(not dialog.is_open(), "Esc while typing in the box closes the window")
	_talk_to_ui(map, economy)
	await _settle(economy)
	dialog.close_button.emit_signal("pressed")
	_check(not dialog.is_open(), "the close button closes the window")

	# Leaving the map while a request waits.
	economy.npc_talk.client = silent
	_talk_to_ui(map, economy)
	var left_waiting: String = dialog.pending_id
	_check(not left_waiting.is_empty(), "a greeting is waiting before leaving the map")
	map.queue_free()
	await process_frame
	await process_frame
	_check(not economy.npc_talk.is_busy("ui"), "leaving the map cancels the waiting request")
	silent.answer_late(left_waiting)
	await process_frame
	economy.npc_talk.client = null

	# 4. No game change, nothing typed kept.
	var after := _gameplay(economy.state)
	var changed: Array = []
	for k in after:
		if after[k] != before[k]:
			changed.append(k)
	_check(changed.is_empty(), "talking changes no game state %s" % [changed])
	_check(not JSON.stringify(economy.state).contains("물가는 어때요"), "typed words are not kept in the state")
	_check(not FileAccess.file_exists(economy.model_setting_path), "the test wrote no model setting")

	if _failures.is_empty():
		print("NPC DIALOG PASS")
		quit(0)
	else:
		for f in _failures:
			printerr("NPC DIALOG FAIL " + f)
		quit(1)


## Press E on Ui herself. A vein found later can appear next to her stop and win the nearest-target pick,
## so the test aims at her directly instead of at whatever is closest.
func _talk_to_ui(map: Node, economy: Node) -> void:
	var ui: Vector2 = map._resident_position(economy, "ui")
	map.player.position = map.to_px(ui + Vector2(0.3, 0.3))
	map._target = {"type": "resident", "id": "ui", "x": ui.x, "y": ui.y, "label": "우이와 대화"}
	map.interact(map.context_id(map._target))


func _settle(economy: Node) -> void:
	for frame in 30:
		if not economy.npc_talk.is_busy("ui"):
			break
		await process_frame
	await process_frame


func _gameplay(state: Dictionary) -> Dictionary:
	var copy := {}
	for key in ["gold", "inventory", "story", "research", "tunnel_unlocked", "guide_company", "village_life",
			"world", "expedition", "wildlife_notes", "travel_mode"]:
		copy[key] = state.get(key)
	return copy.duplicate(true)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


## A provider client that never answers on its own, so a request stays waiting.
class SilentClient extends RefCounted:
	var requests: Array = []
	var cancelled: Array = []
	var _callbacks := {}

	func request(req: Dictionary, callback: Callable) -> void:
		requests.append(req)
		_callbacks[str(req.request_id)] = callback

	func cancel(id: String) -> void:
		cancelled.append(id)

	func set_timeout_ms(_ms: float) -> void:
		pass

	func answer_late(id: String) -> void:
		if _callbacks.has(id):
			_callbacks[id].call({"request_id": id, "ok": true, "text": "늦은 대답", "source": "llm"})

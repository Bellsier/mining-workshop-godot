extends SceneTree
## The shared contract v1 fixture (tests/fixtures/npc_talk_v1_cases.json, from crown-chime-ai 12a5346, 24 cases) run
## through the game's whole host path: workshop -> npc_talk_adapter -> crown_chime_provider -> vendored NpcTalk.
## Fake model clients only (no HTTP, no model).
##   godot --headless --path . --script res://tools/npc_contract_fixture_test.gd
## Also checks, per case, that the game save is unchanged unless the case changes NPC state, and that a
## changed NPC block is written to state.crown_chime once and read back after a reload.
## Prints "NPC CONTRACT FIXTURE PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const LocalModel = preload("res://scripts/npc/local_model_client.gd")
const FIXTURE := "res://tests/fixtures/npc_talk_v1_cases.json"
const RESULT_KEYS := ["request_id", "ok", "text", "source", "state_dirty", "event_applied"]
const REASONS := ["offline", "timeout", "cancelled", "bad_request", "busy", "invalid_output"]


class FixtureClient:
	extends RefCounted
	var mode := "ok"
	func is_available() -> bool:
		return true
	func chat(_m: Array, cb: Callable, _mt: int = -1, _o: Dictionary = {}) -> void:
		if mode.begins_with("error:"):
			cb.call_deferred(false, "", mode.trim_prefix("error:"))
		elif mode.begins_with("reply:"):
			cb.call_deferred(true, mode.trim_prefix("reply:"), "")
		elif mode == "double":
			cb.call_deferred(true, "비 오는 호수, 반짝반짝해!", "")
			cb.call_deferred(true, "두 번째 콜백은 무시돼야 해!", "")
		else:
			cb.call_deferred(true, "와, 반가워! 같이 호수 보자!", "")
	func cancel_tag(_tag: String) -> int:
		return 1


var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	_check(data is Dictionary and (data.get("cases", []) as Array).size() == 24, "the fixture has 24 cases")
	if data is Dictionary:
		for c: Dictionary in data.cases:
			await _case(data.base_request, c)
	await _guide_stays_host()
	_local_model_client_rules()
	await _slots_keep_their_own_npc_memory()
	if _failures.is_empty():
		print("NPC CONTRACT FIXTURE PASS")
		quit(0)
	else:
		print("NPC CONTRACT FIXTURE FAIL %d" % _failures.size())
		quit(1)


func _game() -> Node:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	return game


## One NPC's state as JSON (Ui unless a case names another NPC, as the Crown/Chime cases do).
func _npc_snapshot(game: Node, npc_id := "ui") -> String:
	var s: Dictionary = game.npc_provider.talk.state.get(npc_id, {})
	return JSON.stringify([s.get("relationship", {}), s.get("memories", []), s.get("mind", {}), s.get("events", [])])


func _expand(v: Variant) -> Variant:
	if v is String and str(v).begins_with("@repeat:"):
		var parts := str(v).split(":")
		return parts[1].repeat(int(parts[2]))
	return v


func _case(base: Dictionary, c: Dictionary) -> void:
	var game := _game()
	var mode := str(c.client)
	if mode != "null":
		var client := FixtureClient.new()
		client.mode = mode
		game.npc_provider.set_model_client(client)
	var req: Dictionary = base.duplicate(true)
	for k: String in c.request:
		req[k] = _expand(c.request[k])
	req["request_id"] = "fx-" + str(c.id)
	var npc := str(req.get("npc_id", "ui"))
	var npc_before := _npc_snapshot(game, npc)
	var save_before: String = game.export_save()
	var got: Array = []
	game.npc_talk.request(req, func(r: Dictionary) -> void: got.append(r))
	var t0 := Time.get_ticks_msec()
	while got.is_empty() and Time.get_ticks_msec() - t0 < 3000:
		await process_frame
	for i in 4:
		await process_frame
	var ex: Dictionary = c.expect
	var r: Dictionary = got[0] if not got.is_empty() else {}
	var bad := PackedStringArray()
	if got.size() != int(ex.get("callbacks", 1)):
		bad.append("callbacks %d" % got.size())
	for k: String in RESULT_KEYS:
		if not r.has(k):
			bad.append("no %s" % k)
	if r.has("reason") and not str(r.reason) in REASONS:
		bad.append("unknown reason %s" % r.reason)
	if r.get("ok", false) == r.has("reason"):
		bad.append("ok and reason disagree")
	for k: String in ["ok", "source", "reason", "state_dirty", "event_applied"]:
		if ex.has(k) and r.get(k) != ex[k]:
			bad.append("%s=%s (want %s)" % [k, r.get(k), ex[k]])
	if str(r.get("text", "")).strip_edges().is_empty():
		bad.append("empty text")
	var unchanged := _npc_snapshot(game, npc) == npc_before
	if ex.has("state_unchanged") and unchanged != bool(ex.state_unchanged):
		bad.append("NPC state changed=%s (want %s)" % [not unchanged, not ex.state_unchanged])
	if game.npc_talk.is_busy():
		bad.append("still pending")
	var save_after: String = game.export_save()
	if unchanged and save_after != save_before:
		bad.append("the save changed without an NPC state change")
	if not unchanged:
		var block: Variant = JSON.parse_string(save_after).state.get("crown_chime")
		if not block is Dictionary or not block.get("npcs", {}).has(npc):
			bad.append("state.crown_chime was not written")
		var copy := _game()
		# JSON has one number type, so compare as JSON values.
		if not copy.import_save(save_after) or JSON.parse_string(_npc_snapshot(copy, npc)) != JSON.parse_string(_npc_snapshot(game, npc)):
			bad.append("the NPC block did not come back after a reload: %s / %s" % [_npc_snapshot(copy, npc), _npc_snapshot(game, npc)])
		copy.queue_free()
	_check(bad.is_empty(), "fixture %s: %s" % [c.id, ", ".join(bad)])
	game.queue_free()


## The host-authored guide keeps the host's lines and never reaches NpcTalk.
func _guide_stays_host() -> void:
	var game := _game()
	var got: Array = []
	game.npc_talk.request(game.guide_request("guide-1", "greet", "광장"), func(r: Dictionary) -> void: got.append(r))
	await process_frame
	_check(got.size() == 1 and got[0].text == game.guide_reply({"event": "greet"}).text and got[0].reason == "offline",
		"the frontier guide answers with the host's own greeting")
	game.queue_free()


## NPC memory belongs to the save it was made in: another slot starts clean and gets it only by loading.
func _slots_keep_their_own_npc_memory() -> void:
	var game := _game()
	var fresh := _npc_snapshot(game)
	var got: Array = []
	game.npc_talk.request({"request_id": "slot-help", "npc_id": "ui", "event": "help", "player_text": "", "event_id": "slot-help-1",
		"scene": {"place": "호숫가", "time": "", "weather": ""}, "day": 1}, func(r: Dictionary) -> void: got.append(r))
	for i in 4:
		await process_frame
	var slot_a: String = game.export_save()
	_check(got.size() == 1 and _npc_snapshot(game) != fresh, "slots: help changes Ui's state in slot A")
	game._restore({})
	_check(_npc_snapshot(game) == fresh and not JSON.parse_string(game.export_save()).state.has("crown_chime"),
		"slots: another slot starts with Ui's default state and writes no NPC block")
	_check(game.import_save(slot_a) and JSON.parse_string(_npc_snapshot(game)) != JSON.parse_string(fresh), "slots: loading slot A brings its NPC state back")
	game.queue_free()


## The opt-in model client only talks to this computer and reads replies like NpcTalk's own client.
func _local_model_client_rules() -> void:
	_check(LocalModel.is_local("http://127.0.0.1:8080/v1/chat/completions") and not LocalModel.is_local("https://example.com/v1"),
		"local model client: only 127.0.0.1/localhost endpoints")
	var r: Dictionary = LocalModel.extract_reply({"choices": [{"message": {"content": "<think>음</think> 안녕!"}}]})
	_check(r.ok and r.text == "안녕!", "local model client: think blocks are removed")
	_check(LocalModel.extract_reply({"choices": [{"message": {"content": "", "reasoning_content": "생각"}}]}).error == "thinking_only",
		"local model client: thinking only is reported")
	_check(LocalModel.extract_reply("garbage").error == "bad_response", "local model client: a bad body is reported")
	var game := _game()
	_check(game.npc_provider.talk.client == null, "the game starts with no model client (built-in lines only)")
	game.queue_free()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("NPC CONTRACT FIXTURE FAIL ", what)

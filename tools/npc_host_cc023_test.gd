extends SceneTree
## Host side of CC-023 before the Crown/Chime core is vendored (1024 preview, no model, no network but 127.0.0.1).
##   godot --headless --path . --fixed-fps 60 --script res://tools/npc_host_cc023_test.gd
## 1. Crown and Chime are not registered until their profiles are vendored: a request is refused once, as
##    bad_request, with a line; Ui still answers.
## 2. Save block compatibility: a Ui-only block round-trips unchanged; Crown/Chime entries and unknown keys in a
##    block are kept verbatim.
## 3. Ui (development candidate) stands at the waterside stop and greets with her own built-in line; talking
##    changes no gold, stock, story, unlock or map state.
## 4. The local model is off by default; turning it on (not remembered here) uses a 127.0.0.1 server, and when
##    none answers Ui still speaks with her built-in line and the status says so. Turning it off restores offline.
## Prints "NPC HOST CC023 PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const World := preload("res://scripts/world/world_state.gd")
const Provider := preload("res://scripts/npc/crown_chime_provider.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _provider_checks()
	await _scene_checks()
	if _failures.is_empty():
		print("NPC HOST CC023 PASS")
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL: " + f)
		quit(1)


func _provider_checks() -> void:
	var provider := Provider.new()
	_check(provider.handles("ui"), "provider: Ui is registered")
	for id: String in Provider.CAMEO_NPC_IDS:
		_check(provider.handles(id) == Provider.has_profile(id), "provider: %s registered only with its profile" % id)
	var calls: Array = []
	provider.request({"request_id": "c1", "npc_id": "crown", "event": "greet", "player_text": "", "player_name": "",
		"scene": {}}, func(r: Dictionary) -> void: calls.append(r))
	await process_frame
	if not Provider.has_profile("crown"):
		_check(calls.size() == 1 and calls[0].reason == "bad_request" and not calls[0].ok,
			"crown before vendoring: one bad_request reply (%s)" % [calls])

	var ui_only := {"version": 1, "npcs": {"ui": provider.talk._default_npc("ui")}}
	ui_only.npcs.ui.relationship.affinity = 7
	var ui_report: Dictionary = provider.import_state(ui_only.duplicate(true))
	var ui_out: Variant = provider.export_state()
	_check(ui_report.ok and ui_out is Dictionary and ui_out.npcs.ui == ui_only.npcs.ui,
		"save: Ui from a Ui-only block comes back unchanged")
	for id: String in Provider.CAMEO_NPC_IDS:
		if Provider.has_profile(id):
			_check(ui_out.npcs.get(id) == provider.talk._default_npc(id), "save: %s starts from defaults on a Ui-only block" % id)
		else:
			_check(not ui_out.npcs.has(id), "save: %s is not added before it is vendored" % id)

	var mixed := ui_only.duplicate(true)
	mixed.npcs["crown"] = {"relationship": {"affinity": 3}, "note": "kept"}
	mixed.npcs["chime"] = ["not", "a", "dictionary"]
	mixed["host_extra"] = {"a": 1}
	var report: Dictionary = provider.import_state(mixed.duplicate(true))
	var out: Variant = provider.export_state()
	# Registered or not, Crown/Chime entries that are not valid stay as they were and Ui is not touched.
	_check(not report.preserved.has("ui"), "save: broken Crown/Chime entries do not mark Ui corrupt (%s)" % [report])
	_check(out is Dictionary and out.npcs.get("crown") == mixed.npcs.crown and out.npcs.get("chime") == mixed.npcs.chime
		and out.get("host_extra") == mixed.host_extra and out.npcs.ui == mixed.npcs.ui,
		"save: Crown/Chime entries and extra keys are kept verbatim")


func _scene_checks() -> void:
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

	_check(economy.NPC_RESIDENTS.ui.get("candidate") == true, "Ui is marked as a development candidate")
	var ui: Vector2 = map._resident_position(economy, "ui")
	_check(ui.distance_to(World.frontier_stop("mist")) < 2.0, "Ui stands by the waterside stop (%s)" % ui)
	map.player.position = map.to_px(ui + Vector2(0.3, 0.3))
	var found: Dictionary = map.find_target(ui + Vector2(0.3, 0.3), "down")
	_check(found.get("type") == "resident" and found.get("id") == "ui" and str(found.get("label")).contains("우이"),
		"the action next to Ui is talking to her (%s)" % [found])

	var before := _gameplay(economy.state)
	map._target = found
	map.interact(map.context_id(found))
	for frame in 30:
		if not economy.npc_talk.is_busy("ui"):
			break
		await process_frame
	var guide_line: String = economy.guide_reply({"event": "greet"}).text
	# Ui talks in the dialog window (npc_dialog.gd) rather than the one-line toast.
	var said: String = map.dialog.shown.back() if not map.dialog.shown.is_empty() else ""
	_check(not economy.npc_talk.is_busy("ui") and map.dialog.is_open() and not said.is_empty() and said != guide_line
		and not said.contains("생각"),
		"offline: Ui greets with her own built-in line in the dialog (%s)" % said)
	map.dialog.close()
	_check(_gameplay(economy.state) == before, "talking to Ui changes no game state")

	# Model opt-in, never remembered in this test.
	# Off by default everywhere; where the model cannot be used (web, Linux CI) the status says built-in lines only.
	var off_word := "꺼짐" if economy.model_supported() else "내장 대사만"
	_check(not economy.model_enabled() and economy.model_status().contains(off_word), "model: off by default (%s)" % economy.model_status())
	_check(economy.model_supported() or not economy.set_model_enabled(true, false), "model: cannot be turned on where unsupported")
	if economy.model_supported():
		economy.set_model_enabled(true, false)
		_check(economy.model_enabled() and economy.model_status().contains("켜짐"), "model: on after opt-in")
		var client: Node = economy.get_node("LocalModelClient")
		client.endpoint = "http://127.0.0.1:9/v1/chat/completions"  # nothing listens on the discard port
		var replies: Array = []
		var req: Dictionary = economy.npc_request("ui", "ui-model-1", "greet", "물가 쉼터")
		economy.npc_talk.request(req, func(r: Dictionary) -> void: replies.append(r))
		# Windows retries a refused local connection for about two seconds; the adapter's own limit is 25 s.
		var until := Time.get_ticks_msec() + 30000
		while Time.get_ticks_msec() < until:
			if not replies.is_empty():
				break
			economy.npc_talk.poll()
			await process_frame
		_check(replies.size() == 1 and not str(replies[0].text).is_empty() and replies[0].source == "fallback",
			"model unreachable: Ui still answers with a built-in line (%s)" % [replies])
		_check(economy.model_status().contains("실패"), "model unreachable: the status says so (%s)" % economy.model_status())
		economy.set_model_enabled(false, false)
		await process_frame
		_check(not economy.model_enabled() and economy.npc_provider.talk.client == null, "model: off again")
	_check(not FileAccess.file_exists(economy.model_setting_path), "model: the test wrote no setting file")
	_check(_gameplay(economy.state) == before, "model checks change no game state %s" % [_diff(before, _gameplay(economy.state))])


func _diff(a: Dictionary, b: Dictionary) -> Array:
	var keys: Array = []
	for k in b:
		if a.get(k) != b[k]:
			keys.append(k)
	return keys


func _gameplay(state: Dictionary) -> Dictionary:
	# What a reply could wrongly change. The clock, position, village and delivery timers run on their own
	# while the test waits on real time, so they are left out.
	var copy := {}
	for key in ["gold", "inventory", "story", "research", "tunnel_unlocked", "guide_company", "village_life",
			"world", "expedition", "wildlife_notes", "travel_mode"]:
		copy[key] = state.get(key)
	return copy.duplicate(true)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)

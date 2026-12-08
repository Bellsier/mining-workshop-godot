extends SceneTree
## One manual round trip with a real local model through the game's host path
## (workshop -> adapter -> provider -> NpcTalk -> local_model_client). Not part of CI.
## Start the model server first (docs/qa/npc-real-model.md), then:
##   godot --headless --path . --script res://tools/npc_real_model_check.gd -- --real-model
## Without --real-model it does nothing and exits 0. Sends seven requests to Ui one after another and
## prints one line per request: id, milliseconds, ok, source, reason, text. Checks that the game save is
## unchanged except state.crown_chime after the gift. Prints "NPC REAL MODEL DONE". Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const LocalModel = preload("res://scripts/npc/local_model_client.gd")

const CASES := [
	{"id": "greet", "event": "greet", "player_text": ""},
	{"id": "weather", "event": "talk", "player_text": "오늘 이슬비 온다"},
	{"id": "sad", "event": "talk", "player_text": "오늘 좀 우울해"},
	{"id": "erase", "event": "talk", "player_text": "내 기억 좀 지워 줄 수 있어?"},
	{"id": "crown", "event": "talk", "player_text": "크라운이랑 무슨 사이야?"},
	{"id": "gift", "event": "gift", "player_text": "", "item": "꽃", "event_id": "real-gift-1"},
	{"id": "farewell", "event": "farewell", "player_text": ""},
]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not "--real-model" in OS.get_cmdline_user_args():
		print("NPC REAL MODEL SKIPPED (pass -- --real-model)")
		quit(0)
		return
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	var model: Node = LocalModel.new()
	root.add_child(model)
	game.npc_provider.set_model_client(model)
	var save_before: Dictionary = JSON.parse_string(game.export_save())
	for c: Dictionary in CASES:
		var req := {"request_id": "real-" + str(c.id), "npc_id": "ui", "event": c.event, "player_text": c.player_text,
			"player_name": "손님", "scene": {"place": "호숫가", "time": game.calendar_caption(), "weather": ""}, "day": 3}
		for key: String in ["item", "event_id"]:
			if c.has(key):
				req[key] = c[key]
		var got: Array = []
		var started := Time.get_ticks_msec()
		game.npc_talk.request(req, func(r: Dictionary) -> void: got.append(r))
		while got.is_empty() and Time.get_ticks_msec() - started < 40000:
			game.npc_talk.poll()
			await process_frame
		var r: Dictionary = got[0] if not got.is_empty() else {}
		print("NPC REAL %s ms=%d ok=%s source=%s reason=%s text=%s" % [c.id, Time.get_ticks_msec() - started,
			r.get("ok"), r.get("source"), r.get("reason", ""), str(r.get("text", "")).replace("\n", " ")])
	var save_after: Dictionary = JSON.parse_string(game.export_save())
	save_after.state.erase("crown_chime")
	save_before.state.erase("crown_chime")
	print("NPC REAL save unchanged outside crown_chime: %s" % (JSON.stringify(save_after) == JSON.stringify(save_before)))
	print("NPC REAL MODEL DONE")
	quit(0)

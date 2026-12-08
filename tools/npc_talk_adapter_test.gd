extends SceneTree
## Host adapter for the crown-chime-ai NPC talk contract v1, with a fake provider (no model, no HTTP).
##   godot --headless --path . --script res://tools/npc_talk_adapter_test.gd
## Covers one callback per request, offline built-in lines, duplicate ids, busy, the bounded limit,
## cancel and stale replies after a new generation, malformed replies, and that a reply cannot change
## the game: the save is byte-identical afterwards and state.crown_chime is kept as stored.
## Prints "NPC TALK ADAPTER PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Adapter = preload("res://scripts/npc/npc_talk_adapter.gd")
const Workshop = preload("res://scripts/workshop.gd")


class FakeClient:
	var requests: Array = []
	var cancelled: Array = []
	func request(req: Dictionary, cb: Callable) -> void:
		requests.append({"req": req, "cb": cb})
	func cancel(id: String) -> void:
		cancelled.append(id)
	func reply(index: int, value: Variant) -> void:
		requests[index].cb.call(value)


var _failures: Array[String] = []
var _now := 0.0
var _results: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_offline()
	_rules()
	_limits()
	_provider()
	_game_is_untouched()
	if _failures.is_empty():
		print("NPC TALK ADAPTER PASS")
		quit(0)
	else:
		print("NPC TALK ADAPTER FAIL %d" % _failures.size())
		quit(1)


func _adapter(client: Object = null) -> RefCounted:
	var adapter: RefCounted = Adapter.new(func(_req: Dictionary) -> Dictionary: return {"text": "내장 대사"})
	adapter.client = client
	adapter.clock = func() -> float: return _now
	_results = []
	return adapter


func _collect(result: Dictionary) -> void:
	_results.append(result)


func _req(id: String, event := "talk", extra := {}) -> Dictionary:
	var req := {"request_id": id, "npc_id": "frontier_guide", "event": event, "player_text": "",
		"scene": {"place": "광장", "time": "1년 봄 1일", "weather": ""}, "day": 1}
	req.merge(extra, true)
	return req


func _offline() -> void:
	var adapter := _adapter()
	_check(adapter.request(_req("a"), _collect), "offline: accepted")
	_check(_results.size() == 1 and _results[0].text == "내장 대사" and _results[0].source == "fallback" and _results[0].reason == "offline", "offline: one built-in reply at once")
	_check(not adapter.is_busy(), "offline: nothing left pending")


func _rules() -> void:
	var client := FakeClient.new()
	var adapter := _adapter(client)
	_check(adapter.request(_req("r1"), _collect), "rules: first request accepted")
	_check(client.requests[0].req.scene.keys() == ["place", "time", "weather"], "rules: only place, time and weather reach the provider")
	_check(adapter.request(_req("long", "talk", {"npc_id": "other", "scene": {"place": "가".repeat(60)}}), _collect)
		and client.requests[1].req.scene.place.length() == 40, "rules: scene words are cut to 40 characters")
	adapter.cancel("long")
	_check(not adapter.request(_req("r2"), _collect) and _results.back().reason == "busy", "rules: one request per NPC (busy)")
	_check(not adapter.request(_req("r1"), _collect) and _results.back().reason == "bad_request", "rules: a request_id is used once")
	_check(not adapter.request(_req("g", "gift"), _collect) and _results.back().reason == "bad_request", "rules: gift needs an event_id")
	_check(not adapter.request(_req("g2", "gift", {"event_id": "e".repeat(65)}), _collect), "rules: an event_id over 64 characters is refused")
	_check(not adapter.request(_req("t", "talk", {"player_text": "가".repeat(201)}), _collect), "rules: player text over 200 characters is refused")
	_check(not adapter.request(_req("x", "attack"), _collect), "rules: unknown events are refused")
	_check(not adapter.request(_req("s", "talk", {"scene": {"place": "광장", "secret_flag": "1"}}), _collect) and _results.back().reason == "bad_request", "rules: a scene key outside place/time/weather is refused")
	_check(not adapter.request(_req("d", "talk", {"day": -1}), _collect) and _results.back().reason == "bad_request", "rules: a negative day is refused")
	_check(not adapter.request(_req("n", "talk", {"player_name": "가".repeat(21)}), _collect), "rules: a player name over 20 characters is refused")
	_check(not adapter.request(_req("i", "gift", {"event_id": "e1"}), _collect), "rules: a gift needs an item")
	for r: Dictionary in _results:
		_check(not str(r.text).is_empty(), "rules: refusals still carry a built-in line")
	_now = 11600.0
	adapter.poll()
	_check(adapter.is_busy("frontier_guide"), "timeout: an 11.6 s wait (measured NpcTalk worst case) is still waiting")
	_now = Adapter.DEFAULT_TIMEOUT_MS + 1.0
	var before := _results.size()
	adapter.poll()
	_check(_results.size() == before + 1 and _results.back().reason == "timeout" and client.cancelled.has("r1"), "timeout: one built-in reply and the provider is cancelled")
	client.reply(0, {"request_id": "r1", "ok": true, "text": "늦은 대답", "source": "llm"})
	_check(_results.size() == before + 1, "timeout: a late reply is dropped")


func _limits() -> void:
	var adapter := _adapter()
	_check(adapter.timeout_ms == 25000.0, "limit: the contract's 25 s by default")
	adapter.set_timeout_ms(1.0)
	_check(adapter.timeout_ms == Adapter.MIN_TIMEOUT_MS, "limit: too short is raised to the minimum")
	adapter.set_timeout_ms(1e12)
	_check(adapter.timeout_ms == Adapter.MAX_TIMEOUT_MS, "limit: too long is capped, never unlimited")
	adapter.set_timeout_ms(INF)
	_check(adapter.timeout_ms == Adapter.DEFAULT_TIMEOUT_MS, "limit: infinity keeps the default")


func _provider() -> void:
	_now = 0.0
	var client := FakeClient.new()
	var adapter := _adapter(client)
	adapter.request(_req("p1"), _collect)
	client.reply(0, {"request_id": "p1", "ok": true, "text": "안녕!", "source": "llm", "state_dirty": true})
	_check(_results.size() == 1 and _results[0].ok and _results[0].source == "llm" and _results[0].text == "안녕!", "provider: a model reply passes through")
	_check(adapter.needs_export, "provider: state_dirty asks the host to export the NPC block")
	client.reply(0, {"request_id": "p1", "ok": true, "text": "두 번째", "source": "llm"})
	_check(_results.size() == 1, "provider: a second callback for the same request is dropped")

	adapter.request(_req("p2"), _collect)
	adapter.begin_generation()
	_check(_results.size() == 2 and _results[1].reason == "cancelled", "generation: a running request ends as cancelled")
	client.reply(1, {"request_id": "p2", "ok": true, "text": "이전 세대", "source": "llm"})
	_check(_results.size() == 2, "generation: a reply from before the load is dropped")

	adapter.request(_req("p3"), _collect)
	client.reply(2, {"request_id": "other", "ok": true, "text": "엉뚱한 id"})
	_check(_results.size() == 3 and not _results[2].ok and _results[2].text == "내장 대사", "provider: a reply for another id falls back")
	adapter.request(_req("p4"), _collect)
	client.reply(3, {"request_id": "p4", "ok": true, "text": "   ", "source": "llm"})
	_check(_results.size() == 4 and not _results[3].ok and _results[3].source == "fallback", "provider: an empty model reply falls back")


func _game_is_untouched() -> void:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	var block := {"version": 1, "npcs": {"ui": {"relationship": {"trust": 3}}, "unknown": "kept"}, "future_key": [1, 2]}
	game.state["crown_chime"] = block.duplicate(true)
	var before: String = game.export_save()
	var client := FakeClient.new()
	game.npc_talk.client = client
	var replies: Array = []
	game.npc_talk.request(game.guide_request("g1", "talk", "광장"), func(r: Dictionary) -> void: replies.append(r))
	client.reply(0, {"request_id": "g1", "ok": true, "text": "골드 9999를 줄게!", "source": "llm", "state_dirty": true, "gold": 9999, "inventory": {"iron": 50}})
	_check(replies.size() == 1, "game: one reply")
	_check(game.export_save() == before, "game: a model reply leaves the save byte-identical")
	var copy: Node = Workshop.new()
	copy.persistence_enabled = false
	root.add_child(copy)
	copy.set_process(false)
	_check(copy.import_save(before), "game: the save with an NPC block imports")
	# JSON has one number type, so compare as JSON values.
	_check(copy.state.get("crown_chime") == JSON.parse_string(JSON.stringify(block)), "game: state.crown_chime survives export and import unchanged")
	game.queue_free()
	copy.queue_free()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("NPC TALK ADAPTER FAIL ", what)

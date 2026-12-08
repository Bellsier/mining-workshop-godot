extends RefCounted
## Host side of the crown-chime-ai NPC talk contract v1 (docs/CONTRACT_NPC_TALK.md, read at 003f2c0).
## No provider is wired in yet: with `client == null` every request gets the built-in line at once,
## without HTTP or a model, as the contract requires for the web and for the model being off.
##
## The adapter only passes words. It holds no reference to the game state, so a reply cannot change
## stock, progress or saves. A result can only ask the host to export the NPC block again (state_dirty).
##
## Guarantees, each covered by tools/npc_talk_adapter_test.gd:
## - exactly one callback per request, accepted or refused;
## - a request_id is used once; a second request with it is refused as bad_request;
## - one request per NPC at a time (busy);
## - a finite overall limit including queueing (timeout_ms), then the built-in line (timeout);
## - replies from an earlier generation (load, import, slot change) or after cancel are dropped.

## Contract v1: 25 s is the overall limit including queueing. NpcTalk replies measured at most 11.6 s;
## the 24.6-30.7 s seen earlier was another (streaming) path, as the NPC side corrected on 2026-12-08.
## The limit can be set within MIN..MAX for tests and future contract versions, never unlimited.
const DEFAULT_TIMEOUT_MS := 25000.0
const MIN_TIMEOUT_MS := 5000.0
const MAX_TIMEOUT_MS := 120000.0
const EVENTS := ["talk", "greet", "gift", "help", "farewell"]
const STATE_EVENTS := ["gift", "help"]
const MAX_PLAYER_TEXT := 200
const SCENE_KEYS := ["place", "time", "weather"]
const MAX_SCENE_TEXT := 40
const MAX_EVENT_ID := 64

## NpcTalk-compatible provider: request(req: Dictionary, cb: Callable) and cancel(request_id: String).
var client: Object = null
## (request: Dictionary) -> Dictionary with at least "text": the host's built-in line.
var fallback: Callable
## () -> float milliseconds; tests replace it.
var clock: Callable = func() -> float: return float(Time.get_ticks_msec())
var generation := 0
## Set when a reply reports state_dirty; the host exports the NPC block with its next save.
var needs_export := false
var timeout_ms := DEFAULT_TIMEOUT_MS

var _pending := {}
var _used_ids := {}


func _init(fallback_lines: Callable) -> void:
	fallback = fallback_lines


## Load, import and slot changes start a new generation: running requests end as cancelled and any
## late reply from before is dropped.
func begin_generation() -> void:
	cancel_all()
	generation += 1


## Sets the overall limit; values outside MIN..MAX are clamped and anything not finite keeps the default.
func set_timeout_ms(value: float) -> void:
	timeout_ms = clampf(value, MIN_TIMEOUT_MS, MAX_TIMEOUT_MS) if is_finite(value) else DEFAULT_TIMEOUT_MS


func is_busy(npc_id := "") -> bool:
	if npc_id.is_empty():
		return not _pending.is_empty()
	for entry: Dictionary in _pending.values():
		if entry.npc_id == npc_id:
			return true
	return false


## Returns true when the request was accepted. The callback always runs exactly once.
func request(req: Dictionary, callback: Callable) -> bool:
	var id := str(req.get("request_id", ""))
	var clean := _clean(req)
	if clean.is_empty() or _used_ids.has(id):
		callback.call(_result(req, false, "bad_request"))
		return false
	if is_busy(str(clean.npc_id)):
		callback.call(_result(clean, false, "busy"))
		return false
	_used_ids[id] = true
	_pending[id] = {"npc_id": clean.npc_id, "generation": generation, "started": float(clock.call()),
		"callback": callback, "request": clean}
	if client == null:
		_finish(id, _result(clean, false, "offline"))
	else:
		client.call("request", clean, _on_reply.bind(id, generation))
	return true


func cancel(id: String) -> void:
	if not _pending.has(id):
		return
	if client != null:
		client.call("cancel", id)
	_finish(id, _result(_pending[id].request, false, "cancelled"))


func cancel_all() -> void:
	for id: String in _pending.keys():
		cancel(id)


## Call every frame or so: ends requests that ran past the overall limit.
func poll() -> void:
	var now := float(clock.call())
	for id: String in _pending.keys():
		if _pending.has(id) and now - float(_pending[id].started) >= timeout_ms:
			if client != null:
				client.call("cancel", id)
			_finish(id, _result(_pending[id].request, false, "timeout"))


func _on_reply(reply: Variant, id: String, from_generation: int) -> void:
	if from_generation != generation or not _pending.has(id):
		return
	var request: Dictionary = _pending[id].request
	if not reply is Dictionary or str(reply.get("request_id", "")) != id:
		_finish(id, _result(request, false, "invalid_output"))
		return
	var text := str(reply.get("text", "")).strip_edges()
	var source := "llm" if reply.get("source") == "llm" and not text.is_empty() else "fallback"
	var result := _result(request, bool(reply.get("ok", false)) and not text.is_empty(), str(reply.get("reason", "")))
	if not text.is_empty():
		result.text = text
	result.source = source
	result.state_dirty = reply.get("state_dirty") == true
	result.event_applied = reply.get("event_applied") == true
	_finish(id, result)


func _finish(id: String, result: Dictionary) -> void:
	var entry: Dictionary = _pending[id]
	_pending.erase(id)
	if result.state_dirty:
		needs_export = true
	entry.callback.call(result)


## The request as the contract allows it, or {} when it breaks a rule.
func _clean(req: Dictionary) -> Dictionary:
	var id := str(req.get("request_id", ""))
	var npc := str(req.get("npc_id", ""))
	var event := str(req.get("event", ""))
	var text := str(req.get("player_text", ""))
	if id.is_empty() or npc.is_empty() or event not in EVENTS or text.length() > MAX_PLAYER_TEXT:
		return {}
	if event in STATE_EVENTS and (str(req.get("event_id", "")).is_empty() or str(req.event_id).length() > MAX_EVENT_ID):
		return {}
	var scene := {}
	var raw_scene: Variant = req.get("scene", {})
	if raw_scene is Dictionary:
		for key: String in SCENE_KEYS:
			scene[key] = str(raw_scene.get(key, "")).left(MAX_SCENE_TEXT)
	var clean := {"request_id": id, "npc_id": npc, "event": event, "player_text": text,
		"player_name": str(req.get("player_name", "")), "scene": scene, "item": str(req.get("item", "")) if event == "gift" else "",
		"stream": false}
	var day: Variant = req.get("day")
	if (day is int or day is float) and float(day) >= 1.0 and floorf(float(day)) == float(day):
		clean["day"] = int(day)
	if event in STATE_EVENTS:
		clean["event_id"] = str(req.event_id)
	return clean


func _result(req: Dictionary, ok: bool, reason: String) -> Dictionary:
	var line: Variant = fallback.call(req) if fallback.is_valid() else {}
	var text := str(line.get("text", "")) if line is Dictionary else ""
	var result := {"request_id": str(req.get("request_id", "")), "ok": ok, "text": text, "source": "fallback",
		"state_dirty": false, "event_applied": false}
	if not reason.is_empty():
		result["reason"] = reason
	return result

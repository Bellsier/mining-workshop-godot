extends Node
## Minimal model client for the vendored NpcTalk: one non-streaming OpenAI-style chat request at a time to
## a model server on this computer (llama.cpp llama-server, started by hand; see docs/qa/npc-real-model.md).
## Off by default: the game never creates it on its own. Only 127.0.0.1/localhost endpoints are accepted,
## so dialogue never leaves this computer.
##
## NpcTalk interface: is_available() -> bool, chat(messages, cb(ok, text, error), max_tokens, opts),
## cancel_tag(tag) -> int. Errors use NpcTalk's codes: connect_failed, server_error, bad_response,
## empty, thinking_only, user_cancel, timeout.

const DEFAULT_ENDPOINT := "http://127.0.0.1:8080/v1/chat/completions"

var endpoint := DEFAULT_ENDPOINT
var timeout_sec := 25.0
## The last outcome, for the HUD status line: "" (none yet), "ok", or an error code.
var last_error := ""

var _http: HTTPRequest
var _cb := Callable()
var _tag := ""


static func is_local(url: String) -> bool:
	return url.begins_with("http://127.0.0.1:") or url.begins_with("http://localhost:")


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = timeout_sec
	add_child(_http)
	_http.request_completed.connect(_on_completed)


func is_available() -> bool:
	return is_local(endpoint) and is_inside_tree() and _http != null


func chat(messages: Array, cb: Callable, max_tokens: int = -1, opts: Dictionary = {}) -> void:
	if not is_available():
		last_error = "connect_failed"
		cb.call_deferred(false, "", "connect_failed")
		return
	if _cb.is_valid():
		cb.call_deferred(false, "", "preempted")
		return
	var body := {"messages": messages, "max_tokens": max_tokens if max_tokens > 0 else 90, "temperature": 0.8,
		"stream": false, "chat_template_kwargs": {"enable_thinking": false}, "think": false}
	_http.timeout = timeout_sec
	var err := _http.request(endpoint, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST,
		JSON.stringify(body))
	if err != OK:
		last_error = "connect_failed"
		cb.call_deferred(false, "", "connect_failed")
		return
	_cb = cb
	_tag = str(opts.get("tag", ""))


func cancel_tag(tag: String) -> int:
	if not _cb.is_valid() or (not tag.is_empty() and tag != _tag):
		return 0
	_http.cancel_request()
	var cb := _cb
	_cb = Callable()
	_tag = ""
	cb.call_deferred(false, "", "user_cancel")
	return 1


func _on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not _cb.is_valid():
		return
	var cb := _cb
	_cb = Callable()
	_tag = ""
	if result == HTTPRequest.RESULT_TIMEOUT:
		last_error = "timeout"
		cb.call(false, "", "timeout")
		return
	if result != HTTPRequest.RESULT_SUCCESS:
		last_error = "connect_failed"
		cb.call(false, "", "connect_failed")
		return
	if code < 200 or code >= 300:
		last_error = "server_error"
		cb.call(false, "", "server_error")
		return
	var reply := extract_reply(JSON.parse_string(body.get_string_from_utf8()))
	last_error = "ok" if reply.ok else str(reply.error)
	cb.call(reply.ok, reply.text, reply.error)


## {"ok", "text", "error"} from an OpenAI-style response; <think> blocks are removed.
static func extract_reply(d: Variant) -> Dictionary:
	if not d is Dictionary or not d.get("choices") is Array or (d.choices as Array).is_empty():
		return {"ok": false, "text": "", "error": "bad_response"}
	var first: Variant = d.choices[0]
	if not first is Dictionary or not first.get("message") is Dictionary:
		return {"ok": false, "text": "", "error": "bad_response"}
	var message: Dictionary = first.message
	var content: Variant = message.get("content")
	if content != null and not content is String:
		return {"ok": false, "text": "", "error": "bad_response"}
	var text := str(content if content is String else "")
	var re := RegEx.create_from_string("(?s)<think>.*?(</think>|$)")
	text = re.sub(text, "", true).strip_edges()
	if text.is_empty():
		var thinking: Variant = message.get("reasoning_content")
		return {"ok": false, "text": "", "error": "thinking_only" if thinking is String and not str(thinking).is_empty() else "empty"}
	return {"ok": true, "text": text, "error": ""}

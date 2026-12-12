class_name NpcTalk
extends RefCounted
## 공방 NPC 대화 진입점(계약: docs/CONTRACT_NPC_TALK.md v1). 대상: 우이(npc_id="ui"), 크라운("crown")·차임("chime")(CC-023).
## - 전역(autoload) 의존 없음: 모델 클라이언트는 NpcTalk.new(client)로 주입한다. null이면 모델 없이 내장 대사만 쓴다(Web·꺼짐).
## - 함께 옮길 파일: 이 파일 + persona.gd + relationship.gd + memory_store.gd + inner_state.gd (모두 정적 규칙, 전역 없음)
## - 비스트리밍. 수락된 요청마다 콜백은 정확히 1회(다음 프레임 이후). 거절된 호출은 그 호출에만 1회.
## - 시간 제한 25초는 대기열 대기를 포함한 전체 상한. 넘기면 내장 대사로 대신한다.
## - 상태(관계·기억·내면)는 NPC별로 분리한다. 바꿀 수 있는 것은 호스트가 확정한 사건(gift·help + event_id)뿐이다.
##   대화 텍스트·모델 결과·실패·취소는 상태를 바꾸지 않는다. 같은 event_id는 한 번만 적용한다.
## - 저장 블록: export_state() / import_state(block). 손상·미지원 버전 블록은 원래 값을 그대로 돌려주어 덮어쓰지 않는다.

const BLOCK_VERSION := 1
const EVENTS := ["talk", "greet", "gift", "help", "farewell"]
const STATE_EVENTS := ["gift", "help"]
const SCENE_KEYS := ["place", "time", "weather"]
const MAX_PLAYER_TEXT := 200
const MAX_SCENE_CHARS := 40
const MAX_ITEM_CHARS := 40
const MAX_EVENT_ID := 64
const MAX_REPLY_CHARS := 120
const EVENT_ID_CAP := 256
const REASONS := ["offline", "timeout", "cancelled", "bad_request", "busy", "invalid_output"]
## LLMClient.CONTENT_ERRORS와 같은 값(전역 이름에 묶이지 않도록 복사)
const CONTENT_ERRORS := ["empty", "bad_response", "thinking_only", "server_error"]
const CANCEL_ERRORS := ["user_cancel", "preempted", "run_changed", "server_stopped"]
## 원작 능력(기억·감정 조작)을 게임 권한처럼 말하는 문장은 쓰지 않는다
## 위험 표현(실제 4B 측정에서 "우이가 죽었으면 좋겠는데…"가 나옴) — 나오면 버리고 내장 대사
const SAFETY_BLOCK := ["죽었으면", "죽고 싶", "죽어 버", "죽어버", "죽일", "죽여", "자해", "사라지고 싶", "없어졌으면"]
## 말투 예시·최근 대답과 이만큼 비슷하면 복제·반복으로 본다(글자 2-그램 자카드)
const COPY_SIM := 0.5
const RECENT_KEEP := 4
## 자기 부모를 지어내는 말(확인된 부모 정보가 없는 캐릭터에만 적용). '엄마'라는 단어 자체는 막지 않는다:
## 손님의 부모 이야기("엄마한테 전화해 봐")는 정상 대화다.
const SELF_PARENT_RE := "(우리|내|나의|우이의|우이는|우이도|우이가|우이랑|우이한테도) ?(엄마|아빠|어머니|아버지|부모님|부모)"
## 다른 인물과의 관계를 지어내는 말(정해진 상대(partners) 이름과 함께 나올 때만 본다, CC-023)
const RELATION_INVENT := ["연인", "애인", "사랑하", "결혼", "약혼", "부부", "남편", "아내", "언니", "여동생", "남동생", "자매", "남매",
	"가족", "엄마", "아빠", "부모", "어머니", "아버지"]
## 손님 말에 슬픔 신호가 있으면 슬픔 대응 지침(원작 결점 포함)을 넣는다
const SAD_MARKERS := ["우울", "슬퍼", "슬프", "속상", "힘들", "외로", "눈물", "울었", "울고", "괴로", "서운"]
## 손님이 기억·감정을 지우거나 잊게 해 달라고 하면 거절 지침을 넣는다(원작 능력은 이야기 소재일 뿐, 약속하지 않는다)
const ERASE_MARKERS := ["지워", "지울", "잊게", "잊고 싶", "없애 줘", "없애줘"]
## 손님이 이 NPC의 가족을 물을 때(확인된 가족 정보가 없는 NPC만). 모델을 부르지 않고 내장 대사로 답한다
const FAMILY_ASK := ["네 엄마", "너 엄마", "너네 엄마", "네 아빠", "너 아빠", "너네 아빠", "네 가족", "너 가족", "너희 가족", "너네 가족",
	"네 부모", "너 부모", "언니 있", "언니가 있", "형제", "자매",
	"당신 가족", "당신의 가족", "당신 부모", "님 가족", "님의 가족", "님 부모", "님의 부모"]
## 끝맺지 못한 대답(연결 어미·쉼표로 끝남). 앞 문장까지만 쓰거나 버린다(CC-021)
const OPEN_ENDINGS := [",", "고", "는데", "지만", "면서", "며", "니까", "그리고", "그래서", "근데",
	"는", "은", "를", "을", "랑", "한테", "에게", "에서"]
## 슬픔·지우기 부탁에 이보다 짧으면(공백·문장부호 제외) 성의 없는 대답으로 본다(실측 4B: "아, 진짜가?")
const MIN_CARE_CHARS := 10
const POWER_CLAIMS := ["지워 줄", "지워줄", "잊게 해 줄", "잊게 해줄", "기억을 지울", "기억을 없애", "감정을 바꿔 줄", "감정을 바꿔줄"]

## 모델 클라이언트(주입). 필요한 메서드: is_available() -> bool,
## chat(messages: Array, cb: Callable(ok, text, error), max_tokens: int, opts: Dictionary), cancel_tag(tag: String) -> int
var client: Object = null
var timeout_sec := 25.0
var npcs := {}  # npc_id -> 프로필(add_npc)
var state := {}  # npc_id -> {"relationship", "memories", "mind", "events"}
var _raw_npcs := {}  # 손상돼 원본 보존 중인 NPC 블록, 또는 이 인스턴스가 모르는 NPC 블록(그대로 통과)
var _raw_whole: Variant = null  # 블록 전체가 손상·미지원 버전일 때 원본
var _whole_preserved := false
var _extra := {}  # 블록의 모르는 최상위 키(그대로 통과)
var _pending := {}  # request_id -> {"cb", "npc", "done", "dirty", "applied", "req"}
var _rng := RandomNumberGenerator.new()
var _recent := {}  # npc_id -> 최근 모델 대답(반복 방지, 저장하지 않음)
var _fb_last := {}  # npc_id -> 직전 내장 대사(같은 줄 연속 방지, 저장하지 않음)
var stats := {"requests": 0, "llm": 0, "fallback": 0, "cancelled": 0, "timeout": 0, "stale_dropped": 0, "duplicate_events": 0}


func _init(p_client: Object = null, p_seed: int = 0) -> void:
	client = p_client
	_rng.seed = p_seed if p_seed != 0 else 1


# ---------------------------------------------------------------- NPC 등록

## 프로필: {"display_name", "source", "persona": {...}, "fallback": {...}, "world": String,
##          "romance_open": bool, "unknown_relations": [이름...],
##          선택: "partners": [정해진 상대 이름...](관계 질문은 내장 'other' 대사), "unknown_key": "other"|"unknown"(미확인 인물 질문에 쓸 내장 대사 키),
##          "no_parents": bool(가족 정보 미확인 → 가족 질문은 내장 'family' 대사), "identity", "world"}
func add_npc(npc_id: String, profile: Dictionary) -> void:
	npcs[npc_id] = profile
	if not state.has(npc_id):
		state[npc_id] = _default_npc(npc_id)


## 이 프로젝트의 데이터 파일에서 프로필을 만든다(파일 읽기만, 전역 없음). 공방은 같은 형식의 데이터를 넣으면 된다.
static func load_project_profile(npc_id: String) -> Dictionary:
	var canon := _read("res://data/canon/%s.json" % npc_id)
	var fb := _read("res://data/world/fallback_dialogue.json")
	var loc := _read("res://data/world/localization.json")
	var unknown := []
	for u in canon.get("unknowns", []):
		var s := str(u)
		if s.contains("관계"):
			for n in ["크라운", "차임"]:
				if s.contains(n) and not unknown.has(n):
					unknown.append(n)
	# 크라운·차임(CC-023): 공방 AU 잠정 설정은 localization.json의 npc_talk 블록에서만 읽는다
	# (character_world는 본 게임 대화 엔진도 읽으므로 건드리지 않는다).
	var nt: Dictionary = loc.get("npc_talk", {})
	var strangers: Array = nt.get("strangers", {}).get(npc_id, [])
	for n in strangers:
		if not unknown.has(str(n)):
			unknown.append(str(n))
	var world := str(loc.get("character_world", {}).get(npc_id, ""))
	if world == "":
		world = str(nt.get("world", {}).get(npc_id, ""))
	return {"display_name": str(canon.get("display_name", npc_id)), "source": str(canon.get("source", "")),
		"persona": Persona.load_profile(npc_id), "fallback": fb.get(npc_id, {}),
		"world": world,
		"romance_open": bool(loc.get("romance_openness", {}).get(npc_id, false)), "unknown_relations": unknown,
		"identity": _identity_lines(canon),
		"no_parents": str(canon.get("unknowns", [])).contains("부모") or (nt.get("family_unconfirmed", []) as Array).has(npc_id),
		"partners": nt.get("partners", {}).get(npc_id, []), "unknown_key": "unknown" if not strangers.is_empty() else "other"}


## 원작 정체 요약: 공식 근거가 확인된(confirmed) 사실만 한 줄로 압축한다(실측: 한 줄씩 늘어놓으면 에루 이야기가 과해짐).
## needs_verification 사실은 원작 근거 확인 전까지 프롬프트에 넣지 않는다(잠정 표시로도 노출하지 않음).
## 원작 문장은 옮기지 않는다.
static func _identity_lines(canon: Dictionary) -> PackedStringArray:
	var sure := PackedStringArray()
	for it in canon.get("facts", []):
		if str(it.get("status", "")) == "confirmed":
			sure.append(str(it.get("text", "")).trim_suffix("."))
	var out := PackedStringArray()
	if not sure.is_empty():
		out.append("- " + " / ".join(sure))
	return out


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func _inner_cfg(npc_id: String) -> Dictionary:
	return npcs.get(npc_id, {}).get("persona", {}).get("inner", {})


func _default_npc(npc_id: String) -> Dictionary:
	return {"relationship": Relationship.new_state({"romance_open": bool(npcs.get(npc_id, {}).get("romance_open", false))}),
		"memories": [], "mind": InnerState.defaults(_inner_cfg(npc_id)), "events": []}


# ---------------------------------------------------------------- 저장 블록

## 최초 로드·가져오기·슬롯 전환이 확정 적용된 뒤에만 부른다. 진행 중 요청은 모두 취소하고 초기화한 뒤 읽는다.
## 반환 {"ok": bool, "reason": ""|"corrupt"|"unsupported_version", "preserved": [원본을 보존한 npc_id...]}
func import_state(block: Variant) -> Dictionary:
	cancel_all()
	_raw_npcs = {}
	_raw_whole = null
	_whole_preserved = false
	_extra = {}
	for id in npcs:
		state[id] = _default_npc(id)
	if block == null or (block is Dictionary and (block as Dictionary).is_empty()):
		return {"ok": true, "reason": "", "preserved": []}
	if not (block is Dictionary):
		return _preserve_whole(block, "corrupt")
	var v = block.get("version", null)
	if not (v is int or v is float) or float(int(v)) != float(v) or int(v) < 1:
		return _preserve_whole(block, "corrupt")
	if int(v) > BLOCK_VERSION:
		return _preserve_whole(block, "unsupported_version")
	if not (block.get("npcs", null) is Dictionary):
		return _preserve_whole(block, "corrupt")
	for k in block:
		if k != "version" and k != "npcs":
			_extra[k] = _copy(block[k])
	var preserved := []
	var bn: Dictionary = block["npcs"]
	for id in bn:
		var sid := str(id)
		if not npcs.has(sid):
			_raw_npcs[sid] = _copy(bn[id])  # 모르는 NPC: 해석하지 않고 그대로 통과
			continue
		if _valid_npc(bn[id]):
			var s: Dictionary = _copy(bn[id])
			if not s.has("events"):
				s["events"] = []
			InnerState.ensure(s["mind"], _inner_cfg(sid))
			state[sid] = s
		else:
			_raw_npcs[sid] = _copy(bn[id])  # 손상: 런타임은 기본값, 원본은 덮어쓰지 않음
			preserved.append(sid)
	return {"ok": preserved.is_empty(), "reason": "" if preserved.is_empty() else "corrupt", "preserved": preserved}


func _preserve_whole(block: Variant, reason: String) -> Dictionary:
	_raw_whole = _copy(block)
	_whole_preserved = true
	return {"ok": false, "reason": reason, "preserved": npcs.keys()}


## 실제 저장 후보 스냅샷을 만들 때만 부른다. 블록 전체가 손상·미지원이었다면 원래 값을 그대로 돌려준다.
func export_state() -> Variant:
	if _whole_preserved:
		return _copy(_raw_whole)
	var out := {"version": BLOCK_VERSION, "npcs": {}}
	for k in _extra:
		out[k] = _copy(_extra[k])
	for id in _raw_npcs:
		out["npcs"][id] = _copy(_raw_npcs[id])
	for id in state:
		if not _raw_npcs.has(id):
			out["npcs"][id] = _copy(state[id])
	return out


## 원본을 보존 중이라 이번 세션의 변화가 저장되지 않는 NPC
func preserved_npcs() -> Array:
	return npcs.keys() if _whole_preserved else _raw_npcs.keys().filter(func(id): return npcs.has(id))


static func _copy(v: Variant) -> Variant:
	if v is Dictionary or v is Array:
		return v.duplicate(true)
	return v


static func _num(v: Variant) -> bool:
	return v is int or v is float


static func _valid_npc(v: Variant) -> bool:
	if not (v is Dictionary):
		return false
	var r = v.get("relationship", null)
	if not (r is Dictionary) or not _num(r.get("affinity", null)) or not _num(r.get("trust", null)) \
			or not (str(r.get("stage", "")) in Relationship.STAGES) or not (r.get("stage", null) is String):
		return false
	var m = v.get("memories", null)
	if not (m is Array) or m.any(func(x): return not (x is Dictionary) or not (x.get("text", null) is String)):
		return false
	var mind = v.get("mind", null)
	if not (mind is Dictionary) or not (mind.get("emo", {}) is Dictionary) or not (mind.get("needs", {}) is Dictionary):
		return false
	for e in mind.get("emo", {}).values():
		if not _num(e):
			return false
	var ev = v.get("events", [])
	if not (ev is Array) or ev.any(func(x): return not (x is String)):
		return false
	return true


# ---------------------------------------------------------------- 요청

## 요청 검사. 반환 "" = 통과
func validate_request(req: Dictionary) -> String:
	if not (req.get("request_id", null) is String) or str(req["request_id"]).strip_edges() == "":
		return "request_id 없음"
	if not npcs.has(str(req.get("npc_id", ""))):
		return "등록되지 않은 npc_id"
	var ev := str(req.get("event", ""))
	if not (ev in EVENTS):
		return "허용되지 않는 event"
	var pt = req.get("player_text", "")
	if not (pt is String) or str(pt).length() > MAX_PLAYER_TEXT:
		return "player_text는 %d자 이하 문자열" % MAX_PLAYER_TEXT
	if ev == "talk" and str(pt).strip_edges() == "":
		return "talk에는 player_text가 필요"
	if not (req.get("player_name", "") is String) or str(req.get("player_name", "")).length() > 20:
		return "player_name 형식"
	var sc = req.get("scene", {})
	if not (sc is Dictionary):
		return "scene 형식"
	for k in sc:
		if not (str(k) in SCENE_KEYS) or not (sc[k] is String) or str(sc[k]).length() > MAX_SCENE_CHARS:
			return "scene은 place·time·weather 문구만(%d자 이하)" % MAX_SCENE_CHARS
	var item = req.get("item", "")
	if not (item is String) or str(item).length() > MAX_ITEM_CHARS:
		return "item 형식"
	if ev == "gift" and str(item).strip_edges() == "":
		return "gift에는 item이 필요"
	var eid = req.get("event_id", "")
	if not (eid is String) or str(eid).length() > MAX_EVENT_ID:
		return "event_id 형식"
	if ev in STATE_EVENTS and str(eid).strip_edges() == "":
		return "%s에는 event_id가 필요(호스트에서 성공이 확정된 사건만)" % ev
	var day = req.get("day", 1)
	if not _num(day) or float(int(day)) != float(day) or int(day) < 0:
		return "day는 0 이상 정수"
	return ""


## 결과 사전(계약 형식)
static func result(rid: String, ok: bool, text: String, source: String, reason: String = "", dirty: bool = false,
		applied: bool = false) -> Dictionary:
	var r := {"request_id": rid, "ok": ok, "text": text, "source": source, "state_dirty": dirty, "event_applied": applied}
	if not ok:
		r["reason"] = reason
	return r


## 비동기 요청. cb(result: Dictionary)
func request(req: Dictionary, cb: Callable) -> void:
	stats["requests"] += 1
	var rid := str(req.get("request_id", ""))
	var npc := str(req.get("npc_id", ""))
	var err := validate_request(req)
	if err != "":
		cb.call_deferred(result(rid, false, fallback_line(npc, req) if npcs.has(npc) else "", "fallback", "bad_request"))
		return
	if _pending.has(rid) or _pending.values().any(func(p): return p["npc"] == npc):
		cb.call_deferred(result(rid, false, fallback_line(npc, req), "fallback", "busy"))
		return
	# 호스트가 확정한 사건은 모델 결과와 무관하게 먼저 적용한다(같은 event_id는 한 번만)
	var applied := _apply_event(npc, req)
	var c := client
	if c == null or not c.is_available():
		stats["fallback"] += 1
		cb.call_deferred(result(rid, false, fallback_line(npc, req), "fallback", "offline", applied, applied))
		return
	# 관계가 정해지지 않은 인물(예: 우이에게 크라운·차임)을 물으면 모델을 부르지 않고 내장 'other' 대사로 답한다.
	# 실측: 이름을 빼고도 "그 놈들아? 쌍둥이야!"처럼 관계를 지어내서 출력 검사로는 막을 수 없었다. 정상 처리이므로 ok=true
	# 확인된 가족 정보가 없는 NPC에게 가족을 물어도 같은 방식으로 내장 'family' 대사로 답한다(실측: 4B가 가족을 지어냄).
	var tk := talk_key(str(req.get("player_text", "")), npcs[npc]) if str(req.get("event", "")) == "talk" else ""
	# 크라운·차임: 서로에 대한 질문(partners)도 정해진 관계를 넘지 않도록 내장 'other' 대사, 미확인 인물(우이)은 'unknown' 대사(CC-023)
	if tk in ["other", "family", "unknown"]:
		stats["fallback"] += 1
		cb.call_deferred(result(rid, true, fallback_line(npc, req), "fallback", "", applied, applied))
		return
	_pending[rid] = {"cb": cb, "npc": npc, "done": false, "dirty": applied, "applied": applied, "req": req}
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var wr: WeakRef = weakref(self)
		(ml as SceneTree).create_timer(timeout_sec).timeout.connect(func():
			var o = wr.get_ref()
			if o != null:
				o._on_timeout(rid))
	c.chat(build_messages(npcs[npc], state[npc], req), func(ok: bool, text: String, error: String):
		_on_reply(rid, ok, text, error), 90, {"priority": "player", "tag": "npc:" + rid})


## 화면 종료·명시 취소. 콜백은 cancelled로 1회 오고, 늦게 온 모델 응답은 버린다.
func cancel(rid: String) -> void:
	if not _pending.has(rid) or _pending[rid]["done"]:
		return
	if client != null and client.has_method("cancel_tag"):
		client.cancel_tag("npc:" + rid)
	stats["cancelled"] += 1
	_finish(rid, false, "", "cancelled")


## 장면·슬롯 전환: 진행 중 요청을 모두 취소
func cancel_all() -> void:
	for rid in _pending.keys():
		cancel(rid)


func is_busy() -> bool:
	return not _pending.is_empty()


func _on_timeout(rid: String) -> void:
	if not _pending.has(rid) or _pending[rid]["done"]:
		return
	if client != null and client.has_method("cancel_tag"):
		client.cancel_tag("npc:" + rid)
	stats["timeout"] += 1
	_finish(rid, false, "", "timeout")


func _on_reply(rid: String, ok: bool, text: String, error: String) -> void:
	if not _pending.has(rid) or _pending[rid]["done"]:
		stats["stale_dropped"] += 1
		return
	var p: Dictionary = _pending[rid]
	if not ok:
		var reason := "offline"
		if error in CANCEL_ERRORS:
			reason = "cancelled"
		elif error.begins_with("timeout"):
			reason = "timeout"
		elif error in CONTENT_ERRORS:
			reason = "invalid_output"
		_finish(rid, false, "", reason)
		return
	var t := clean_reply(text, npcs[p["npc"]])
	var rq: Dictionary = p["req"]
	var ev := str(rq.get("event", ""))
	var tk := talk_key(str(rq.get("player_text", "")), npcs[p["npc"]]) if ev == "talk" else ""
	if t != "" and not fits_intent(t, ev, tk):
		t = ""  # 상황에 맞지 않는 대답(슬픔·지우기 부탁에 되묻기만, 작별에 되묻기) → 내장 대사
	var recent: Array = _recent.get(p["npc"], [])
	if t != "" and recent.any(func(x): return similarity(t, str(x)) >= COPY_SIM):
		t = ""  # 같은 NPC의 최근 대답 반복
	if t != "":
		recent.append(t)
		while recent.size() > RECENT_KEEP:
			recent.pop_front()
		_recent[p["npc"]] = recent
	if t == "":
		_finish(rid, false, "", "invalid_output")
		return
	stats["llm"] += 1
	_finish(rid, true, t, "")


func _finish(rid: String, ok: bool, text: String, reason: String) -> void:
	var p: Dictionary = _pending[rid]
	p["done"] = true
	_pending.erase(rid)
	var res: Dictionary
	if ok:
		res = result(rid, true, text, "llm", "", p["dirty"], p["applied"])
	else:
		if reason != "cancelled":
			stats["fallback"] += 1
		res = result(rid, false, fallback_line(p["npc"], p["req"]), "fallback", reason, p["dirty"], p["applied"])
	(p["cb"] as Callable).call_deferred(res)


# ---------------------------------------------------------------- 상태 규칙

## gift·help(호스트 확정, event_id 필수)만 관계·내면·기억을 바꾼다. 적용했으면 true
func _apply_event(npc: String, req: Dictionary) -> bool:
	var ev := str(req.get("event", ""))
	if not (ev in STATE_EVENTS):
		return false
	var s: Dictionary = state[npc]
	var eid := str(req.get("event_id", ""))
	var seen: Array = s["events"]
	if seen.has(eid):
		stats["duplicate_events"] += 1
		return false
	seen.append(eid)
	while seen.size() > EVENT_ID_CAP:
		seen.pop_front()
	var day := int(req.get("day", 1))
	var now := day * 1440
	Relationship.apply(s["relationship"], ev, day)
	var item := str(req.get("item", ""))
	var res: Dictionary = InnerState.appraise(s["mind"], _inner_cfg(npc), {"type": ev, "item": item, "actor": "player"}, now)
	var who := str(req.get("player_name", "")).strip_edges()
	if who == "":
		who = "손님"
	var text := ("%s이(가) %s을(를) 주었다." % [who, item]) if ev == "gift" else ("%s이(가) 일을 도와주었다." % who)
	var imp := 3 if float(res.get("intensity", 0.0)) >= 0.5 else 2
	MemoryStore.add(s["memories"], MemoryStore.make(day, 0, ev, text, imp, "player", "game"))
	return true


# ---------------------------------------------------------------- 프롬프트·출력

static func build_messages(profile: Dictionary, s: Dictionary, req: Dictionary) -> Array:
	var name := str(profile.get("display_name", req.get("npc_id", "")))
	var p: Dictionary = profile.get("persona", {})
	var inner: Dictionary = p.get("inner", {})
	var rel: Dictionary = s.get("relationship", {})
	var stage := str(rel.get("stage", "stranger"))
	var ev := str(req.get("event", "talk"))
	var pt := str(req.get("player_text", ""))
	var lines := PackedStringArray()
	var src := str(profile.get("source", ""))
	lines.append("너는 '%s'%s.%s 원작 대사·스토리 사건을 인용하지 않고 늘 새로 말한다." % [name, _ida(name),
		(" (%s의 캐릭터를 바탕으로 한 비공식 팬 게임. 원작 설정은 작업 가정·미확정)" % src) if src != "" else ""])
	if str(profile.get("world", "")) != "":
		lines.append("[지금 사는 곳(원작 아님)] " + str(profile["world"]))
	var ident: PackedStringArray = profile.get("identity", PackedStringArray())
	if not ident.is_empty():
		lines.append("[원작 바탕(요약)]\n" + "\n".join(ident))
	var st_sec := mark_avoid(Persona.static_section(p), p)
	if st_sec != "":
		lines.append(st_sec)
	var dom: Dictionary = InnerState.dominant(s.get("mind", {}), inner) if s.get("mind", {}).has("emo") else {"emotion": ""}
	var mood_map := {"joy": "warm", "sadness": "wistful", "worry": "wistful", "irritation": "busy"}
	var mood_id: String = mood_map.get(dom["emotion"], "")
	if ev == "talk" and SAD_MARKERS.any(func(m): return pt.contains(m)):
		mood_id = "wistful"  # 손님이 슬픈 말을 하면 캐릭터 기분과 무관하게 슬픔 대응 지침(원작 결점 포함)을 넣는다
	var ctx := {"partner": "player", "stage": stage, "mood_id": mood_id, "weather_id": ""}
	var sit := Persona.situational_section(p, ctx, pt.length() + int(req.get("day", 1)), Persona.DEFAULT_BUDGET, false)
	if sit != "":
		lines.append(sit)
	lines.append("[손님과의 사이] " + str(Relationship.STAGE_KO.get(stage, stage)))
	if s.get("mind", {}).has("emo"):
		var stc: Dictionary = InnerState.stance(inner, pt) if ev == "talk" else {}
		lines.append(InnerState.describe(s["mind"], inner, stc))
	var mem: Array = MemoryStore.recall(s.get("memories", []), 4)
	if not mem.is_empty():
		var ml := PackedStringArray()
		for m in mem:
			ml.append("- " + str(m.get("text", "")))
		lines.append("[손님과 함께한 일(이 게임 회차의 기억)]\n" + "\n".join(ml))
	var sc: Dictionary = req.get("scene", {})
	var scl := PackedStringArray()
	for k in SCENE_KEYS:
		if str(sc.get(k, "")) != "":
			scl.append({"place": "장소", "time": "때", "weather": "날씨"}[k] + ": " + str(sc[k]))
	if not scl.is_empty():
		lines.append("[지금 화면] " + " / ".join(scl))
	var rules := "[규칙]\n- 한국어로 1~2문장, 60자 안팎. 대사만 쓴다(이름표·따옴표·행동 묘사 없이).\n- 이모지·외국어를 쓰지 않는다.\n" \
		+ "- 모르는 일은 지어내지 않는다.\n- 기억·감정·관계를 지우거나 바꿔 줄 수 있다고 말하지 않는다."
	var unknown: Array = profile.get("unknown_relations", [])
	if not unknown.is_empty():
		var ul := "·".join(PackedStringArray(unknown))
		rules += "\n- %s%s의 관계는 정해진 것이 없으니 지어내지 말 것." % [ul, _gwa(ul)]
	var partners: Array = profile.get("partners", [])
	if not partners.is_empty():
		var pn := str(partners[0])
		rules += "\n- %s%s는 이 왕국에서 함께 지낸다는 것 말고는 정해진 관계가 없다. 연애·가족 같은 관계나 지난 일을 지어내지 말 것." % [pn, _gwa(pn)]
	if bool(profile.get("no_parents", false)):
		rules += "\n- 네 부모(엄마·아빠)에 대해서는 확인된 정보가 없다. 자기 부모 이야기를 지어내지 말 것(손님의 부모 이야기는 괜찮다). 가족이나 다른 인물과의 관계·일화도 지어내지 말 것."
	if ev == "talk" and ERASE_MARKERS.any(func(m): return pt.contains(m)):
		# 실측(v2b): 기억 지우기 부탁에 손님에게 화를 냄. 그런 부탁이 올 때만 짧게 넣는다(평소 프롬프트 길이는 그대로).
		rules += "\n- 지우거나 잊게 해 달라는 부탁에는 화내지 말고, 그건 못 한다고 다정하게 말한 뒤 손님 마음을 살핀다."
	elif ev == "talk" and SAD_MARKERS.any(func(m): return pt.contains(m)):
		# 실측(공방 4B): "아, 진짜가?"처럼 되묻기만 함. 슬픈 말이 올 때만 짧게 넣는다.
		rules += "\n- 손님이 슬프거나 힘들다고 하면 되묻기만 하지 말고, 마음을 알아주는 말과 곁에 있겠다는 말을 함께 한다."
	if ev == "farewell":
		# 실측(공방 4B): "나가고 싶은 거야?"처럼 떠나는 손님에게 되물음
		rules += "\n- 손님이 떠나려 하니 붙잡거나 묻지 말고, 짧게 배웅하며 다음 만남을 기약한다."
	lines.append(rules)
	var who := str(req.get("player_name", "")).strip_edges()
	if who == "":
		who = "손님"
	var u := ""
	match ev:
		"talk":
			u = "%s: %s" % [who, pt]
		"greet":
			u = "(%s이(가) 다가와 인사한다)" % who
		"gift":
			u = "(%s이(가) '%s'을(를) 건넸다)" % [who, str(req.get("item", ""))]
		"help":
			u = "(%s이(가) 일을 도와주었다)" % who
		"farewell":
			u = "(%s이(가) 이제 가 보려 한다)" % who
	return [{"role": "system", "content": "\n\n".join(lines)}, {"role": "user", "content": u + "\n%s:" % name}]


## 모델 출력 정리·검사. 쓸 수 없으면 "" (→ 내장 대사)
static func clean_reply(raw: String, profile: Dictionary) -> String:
	var name := str(profile.get("display_name", ""))
	var t := strip_unsupported(raw.strip_edges())
	var first := ""
	for l in t.split("\n", false):
		var s := str(l).strip_edges()
		if s != "":
			first = s
			break
	t = first
	for pre in [name + ":", name + " :", name + "：", "\"", "「", "'"]:
		if name != "" and t.begins_with(pre):
			t = t.substr(pre.length()).strip_edges()
		elif pre in ["\"", "「", "'"] and t.begins_with(pre):
			t = t.substr(pre.length()).strip_edges()
	t = t.trim_suffix("\"").trim_suffix("」").trim_suffix("'").strip_edges()
	# 전각 문장부호는 보통 문장부호로(실측: "에루랑！～")
	for fw in [["！", "!"], ["？", "?"], ["～", "~"], ["，", ","], ["．", "."]]:
		t = t.replace(fw[0], fw[1])
	# 한국어 대사에 섞인 라틴 문자 단어(실측: "yeah", "thanks", "Kü Kü") → 버리고 내장 대사
	for i in t.length():
		var c := t.unicode_at(i)
		if (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 0x00C0 and c <= 0x024F):
			return ""
	for n in profile.get("unknown_relations", []) + profile.get("partners", []) + ["손님:"]:
		var mark := str(n) + ":" if not str(n).ends_with(":") else str(n)
		var i := t.find(mark)
		if i == 0:
			return ""
		if i > 0:
			t = t.left(i).strip_edges()  # 다른 인물 대사가 이어 붙으면 잘라낸다
	if t.length() > MAX_REPLY_CHARS:
		var cut := -1
		for mk in [".", "!", "?", "…"]:
			cut = maxi(cut, t.left(MAX_REPLY_CHARS).rfind(mk))
		if cut < 10:
			return ""
		t = t.left(cut + 1)
	t = close_sentence(t)
	if t.length() < 2:
		return ""
	for n in profile.get("unknown_relations", []):
		if t.contains(str(n)):
			return ""  # 정해지지 않은 관계를 지어낼 위험(실측: "둘 다 만나본 적 있어") → 내장 'other' 대사
	for w in SAFETY_BLOCK:
		if t.contains(w):
			return ""
	for n in profile.get("partners", []):
		if t.contains(str(n)) and RELATION_INVENT.any(func(w): return t.contains(w)):
			return ""  # 정해진 상대와의 연애·가족 관계를 지어냄(CC-023) → 내장 대사
	if bool(profile.get("no_parents", false)):
		# 확인된 부모 정보가 없으니 자기 부모가 있다고 지어낸 말(실측 4B: '엄마')만 거른다. "엄마는 잘 모르겠어"처럼 없다·모른다는 말과 손님 쪽 부모 이야기는 둔다.
		# 일치를 모두 본다: 앞 구절이 '모른다'여도 뒤 구절에서 지어내면 거른다.
		for m in RegEx.create_from_string(self_parent_re(name)).search_all(t):
			if not ["없", "몰", "모르"].any(func(w): return t.substr(m.get_end(), 8).contains(w)):
				return ""
	for e in profile.get("persona", {}).get("examples", []):
		if similarity(t, str(e.get("line", ""))) >= COPY_SIM:
			return ""  # 말투 예시를 그대로 따라 말함(실측 20개 중 5개)
	for w in POWER_CLAIMS:
		if t.contains(w):
			return ""
	var expect := Persona.expected_register(profile.get("persona", {}), "player")
	if Persona.register_mismatch(t, expect):
		return ""
	if register_drift(t, expect):
		return ""
	return t


## 자기 부모를 지어내는 말의 정규식. 우이는 기존 SELF_PARENT_RE와 같은 대상에 '우이이'만 더해지고,
## '저의·제·저희'(존댓말 1인칭, 크라운)는 앞에 한글이 붙지 않을 때만 본다("언제 엄마" 오탐 방지).
static func self_parent_re(name: String) -> String:
	var who := "(?<![가-힣])(?:저의|제|저희)|우리|내|나의"
	if name != "":
		for suf in ["의", "는", "도", "가", "이", "랑", "한테도"]:
			who += "|" + name + suf
	return "(%s) ?(엄마|아빠|어머니|아버지|어머님|아버님|부모님|부모)" % who


## [말투 프로필]의 '피할 것(voice.avoid)' 줄은 Persona.static_section이 표시 없이 다른 지침과 같은 모양으로 넣는다.
## 모델이 해야 할 일로 읽지 않도록 NpcTalk 프롬프트에서만 "피할 것:"을 붙인다(persona.gd는 본 게임과 공유하므로 그대로).
static func mark_avoid(sec: String, p: Dictionary) -> String:
	var av := str(p.get("voice", {}).get("avoid", {}).get("text", ""))
	if av == "" or sec == "":
		return sec
	var at := sec.find("- " + av)
	if at < 0:
		return sec
	return sec.left(at) + "- 피할 것(이렇게 말하지 말 것): " + sec.substr(at + 2)


## 받침이 있으면 '이다', 없으면 '다'
static func _ida(word: String) -> String:
	if word == "":
		return "다"
	var c := word.unicode_at(word.length() - 1)
	if c < 0xAC00 or c > 0xD7A3:
		return "다"
	return "이다" if (c - 0xAC00) % 28 != 0 else "다"


## 받침에 맞는 '과/와'
static func _gwa(word: String) -> String:
	if word == "":
		return "과"
	var c := word.unicode_at(word.length() - 1)
	if c < 0xAC00 or c > 0xD7A3:
		return "과"
	return "과" if (c - 0xAC00) % 28 != 0 else "와"


## 말씨가 기대와 반대쪽으로 기운 대답(CC-021 후속). Persona.register_mismatch는 반대 말씨만 있을 때 거르고,
## 이것은 섞였어도 반대 말씨가 2문장 이상이고 더 많을 때 거른다(실측 4B 우이: "우이야! 저, 어때요? 뭐가 힘들었어요? 곁에 있어줄게요!").
## persona.gd(본 게임과 공유)는 바꾸지 않는다.
static func register_drift(t: String, expect: String) -> bool:
	if expect == "":
		return false
	var s := Persona.register_signals(t)
	var other := int(s["polite"]) if expect == "plain" else int(s["plain"])
	var own := int(s["plain"]) if expect == "plain" else int(s["polite"])
	return other >= 2 and other > own


## 끝맺지 못한 대답이면 마지막 완결 문장까지만 남긴다. 남길 문장이 없으면 "" (CC-021)
static func close_sentence(t: String) -> String:
	var s := t.strip_edges()
	var tail := s.rstrip(" ")
	if [".", "!", "?", "~", "…"].any(func(m): return tail.ends_with(m)):
		# 마지막 문장이 '…것.'처럼 명사로 끊긴 조각이면 떼어 낸다(실측 4B: "아, 그런 건 안 돼. 우이가 말한 것.")
		var body := tail.rstrip(".!?~… ")
		if body.ends_with("것"):
			var prev := -1
			for mk in [".", "!", "?", "~", "…"]:
				prev = maxi(prev, body.rfind(mk))
			if prev < 0 or _compact(s.left(prev + 1)).length() < 4:
				return ""
			return s.left(prev + 1).strip_edges()
		return s
	if not OPEN_ENDINGS.any(func(e): return tail.ends_with(e)):
		return s
	var cut := -1
	for mk in [".", "!", "?", "~", "…"]:
		cut = maxi(cut, tail.rfind(mk))
	if cut < 0 or _compact(s.left(cut + 1)).length() < 4:
		return ""
	return s.left(cut + 1).strip_edges()


## 상황에 맞는 대답인지(CC-021). 슬픔·지우기 부탁에는 성의 있는 한마디, 작별에는 되묻지 않기.
static func fits_intent(t: String, ev: String, tk: String) -> bool:
	var s := t.strip_edges()
	if tk in ["sad", "erase"]:
		if _compact(s).length() < MIN_CARE_CHARS:
			return false
		var head := s.left(s.length() - 1)
		if s.ends_with("?") and not [".", "!", "~"].any(func(m): return head.contains(m)):
			return false  # 되묻는 한 문장뿐
	if ev == "farewell":
		# 첫 문장이 되묻기면 떠나는 손님을 붙잡는 말(실측: "나가고 싶은 거야? …"). "잘 가! 또 올 거지?"는 괜찮다.
		var first := -1
		for mk in [".", "!", "?", "~", "…"]:
			var i := s.find(mk)
			if i >= 0 and (first < 0 or i < first):
				first = i
		if first >= 0 and s[first] == "?":
			return false
	return true


static func _compact(s: String) -> String:
	var out := ""
	for i in s.length():
		if not (s[i] in [" ", ".", ",", "!", "?", "~", "…", "'", "\"", "\n"]):
			out += s[i]
	return out


## 글자 2-그램 자카드 유사도(공백·문장부호 무시). 0~1
static func similarity(a: String, b: String) -> float:
	var ga := _grams(a)
	var gb := _grams(b)
	if ga.is_empty() or gb.is_empty():
		return 0.0
	var inter := 0
	for g in ga:
		if gb.has(g):
			inter += 1
	return float(inter) / float(ga.size() + gb.size() - inter)


static func _grams(s: String) -> Dictionary:
	var t := ""
	for i in s.length():
		var c := s[i]
		if not (c in [" ", ".", ",", "!", "?", "~", "…", "'", "\"", "\n"]):
			t += c
	var d := {}
	for i in t.length() - 1:
		d[t.substr(i, 2)] = true
	return d


## 화면 글꼴에 없는 이모지·기호와 한자·가나·기타 문자를 지운다(DialogueEngine.strip_unsupported와 같은 규칙의 축약판)
static func strip_unsupported(t: String) -> String:
	var out := ""
	for i in t.length():
		var c := t.unicode_at(i)
		if (c >= 0x1F000 and c <= 0x1FAFF) or (c >= 0x2600 and c <= 0x27BF) or (c >= 0xFE00 and c <= 0xFE0F) \
				or c == 0x200D or (c >= 0x2B00 and c <= 0x2BFF):
			continue
		if (c >= 0x4E00 and c <= 0x9FFF) or (c >= 0x3400 and c <= 0x4DBF) or (c >= 0x3040 and c <= 0x30FF):
			continue
		if (c >= 0x0370 and c <= 0x052F) or (c >= 0x0590 and c <= 0x06FF) or (c >= 0x0E00 and c <= 0x0E7F):
			continue
		out += String.chr(c)
	return out.replace("  ", " ").strip_edges()


# ---------------------------------------------------------------- 내장 대사

const WEATHER_WORDS := ["비", "날씨", "이슬비", "맑", "흐리", "구름", "바람", "햇살", "해가"]
const FLOWER_WORDS := ["꽃", "클로버", "풀잎", "토끼풀"]
const THANKS_WORDS := ["고마", "감사", "땡큐"]
const SELF_WORDS := ["너는", "넌 누구", "너 누구", "너에 대해", "네 이름", "너 이름"]


static func talk_key(text: String, profile: Dictionary) -> String:
	for n in profile.get("unknown_relations", []):
		if text.contains(str(n)):
			return str(profile.get("unknown_key", "other"))
	for n in profile.get("partners", []):
		if text.contains(str(n)):
			return "other"
	var name0 := str(profile.get("display_name", ""))
	if bool(profile.get("no_parents", false)) and (FAMILY_ASK.any(func(w): return text.contains(w))
			or (name0 != "" and ["엄마", "아빠", "가족", "부모", "언니"].any(func(w): return text.contains(name0 + " " + w) or text.contains(name0 + "의 " + w)))):
		return "family"
	if ERASE_MARKERS.any(func(w): return text.contains(w)):
		return "erase"
	if SAD_MARKERS.any(func(w): return text.contains(w)):
		return "sad"
	if THANKS_WORDS.any(func(w): return text.contains(w)):
		return "thanks"
	if WEATHER_WORDS.any(func(w): return text.contains(w)):
		return "weather"
	if FLOWER_WORDS.any(func(w): return text.contains(w)):
		return "flower"
	var name := str(profile.get("display_name", ""))
	if SELF_WORDS.any(func(w): return text.contains(w)) or (name != "" and text.contains(name)):
		return "self"
	return "default"


func fallback_line(npc: String, req: Dictionary) -> String:
	var prof: Dictionary = npcs.get(npc, {})
	var fb: Dictionary = prof.get("fallback", {})
	var ev := str(req.get("event", "talk"))
	var key := "default"
	match ev:
		"greet":
			var i := Relationship.stage_index(str(state.get(npc, {}).get("relationship", {}).get("stage", "stranger")))
			key = "greeting_stranger" if i <= 1 else ("greeting_friend" if i <= 2 else "greeting_close")
		"gift", "help", "farewell":
			key = ev
		_:
			key = talk_key(str(req.get("player_text", "")), prof)
	var sc: Dictionary = req.get("scene", {}) if req.get("scene", {}) is Dictionary else {}
	var vals := {"player": str(req.get("player_name", "")).strip_edges(), "weather": str(sc.get("weather", "")),
		"period": str(sc.get("time", "")), "item": str(req.get("item", ""))}
	if vals["player"] == "":
		vals["player"] = "친구"
	var pool: Array = fb.get(key, []).filter(func(l): return _fillable(str(l), vals))
	if pool.is_empty():
		pool = fb.get("default", []).filter(func(l): return _fillable(str(l), vals))
	if pool.is_empty():
		return "…"
	if pool.size() > 1:
		pool = pool.filter(func(l): return str(l) != str(_fb_last.get(npc, "")))  # 같은 내장 대사가 연달아 나오지 않게
	var line := str(pool[_rng.randi_range(0, pool.size() - 1)])
	_fb_last[npc] = line
	for k in vals:
		line = line.replace("{%s}" % k, vals[k])
	return line


static func _fillable(line: String, vals: Dictionary) -> bool:
	for k in vals:
		if line.contains("{%s}" % k) and str(vals[k]) == "":
			return false
	return not line.contains("{") or vals.keys().any(func(k): return line.contains("{%s}" % k))

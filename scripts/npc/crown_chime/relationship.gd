class_name Relationship
extends RefCounted
## 인연 규칙(순수 로직). 상태는 Dictionary로 저장 데이터에 그대로 들어간다.
##
## 단계: stranger → acquaintance → friend → trusted  (자연 발전, 자동)
##        trusted → lover → spouse                  (선택 사항, 플레이어 제안 + 캐릭터 동의 필요)
## 연애·결혼은 자동으로 진행되지 않는다. 플레이어가 제안하지 않으면 우정/신뢰 루트로 끝까지 유지된다.
## 거절 시 불이익 없음, 일정 기간 재제안 쿨다운만 둔다. 플레이어는 언제든 연애 관계를 되돌릴 수 있다.

const STAGES := ["stranger", "acquaintance", "friend", "trusted", "lover", "spouse"]
const STAGE_KO := {"stranger": "처음 만남", "acquaintance": "아는 사이", "friend": "친구", "trusted": "깊은 신뢰",
	"lover": "연인", "spouse": "배우자"}

## 상호작용별 기본 증가량과 하루 '온전히 반영되는' 횟수
const GAINS := {
	"talk": {"affinity": 2.0, "trust": 1.0, "daily": 6},
	"gift": {"affinity": 5.0, "trust": 1.0, "daily": 1},
	"help": {"affinity": 2.0, "trust": 4.0, "daily": 2},
	"npc_witness": {"affinity": 0.5, "trust": 0.5, "daily": 2},
}

const AUTO_RULES := {
	"acquaintance": {"affinity": 10.0, "trust": 0.0},
	"friend": {"affinity": 30.0, "trust": 15.0},
	"trusted": {"affinity": 45.0, "trust": 60.0},
}
const LOVER_REQ := {"affinity": 70.0, "trust": 65.0}
const SPOUSE_REQ := {"affinity": 90.0, "trust": 85.0, "days_as_lover": 7}
const DECLINE_COOLDOWN_DAYS := 3
const DEEP_TRUST := 80.0


static func new_state(init: Dictionary = {}) -> Dictionary:
	var s := {"affinity": 0.0, "trust": 0.0, "stage": "stranger", "daily_counts": {}, "count_day": 0,
		"lover_since_day": -1, "decline_until_day": 0, "romance_open": true, "history": []}
	for k in init:
		s[k] = init[k]
	return s


static func stage_index(stage: String) -> int:
	return STAGES.find(stage)


static func _add_history(s: Dictionary, day: int, text: String) -> void:
	var h: Array = s.get("history", [])
	h.append({"day": day, "text": text})
	while h.size() > 50:
		h.pop_front()
	s["history"] = h


## 상호작용 반영. 반환: {"affinity_delta", "trust_delta", "stage_changed", "stage"}
static func apply(s: Dictionary, kind: String, day: int) -> Dictionary:
	var g: Dictionary = GAINS.get(kind, {})
	if g.is_empty():
		return {"affinity_delta": 0.0, "trust_delta": 0.0, "stage_changed": false, "stage": s["stage"]}
	if int(s.get("count_day", 0)) != day:
		s["count_day"] = day
		s["daily_counts"] = {}
	var counts: Dictionary = s["daily_counts"]
	var n := int(counts.get(kind, 0))
	counts[kind] = n + 1
	# 하루 기준 횟수 이후로는 체감(반복 클릭으로 인연을 '찍어내지' 못하게)
	var mult := 1.0 if n < int(g["daily"]) else (0.25 if n < int(g["daily"]) * 2 else 0.0)
	var da := float(g["affinity"]) * mult
	var dt := float(g["trust"]) * mult
	s["affinity"] = clampf(float(s["affinity"]) + da, 0.0, 100.0)
	s["trust"] = clampf(float(s["trust"]) + dt, 0.0, 100.0)
	var before: String = s["stage"]
	_auto_advance(s, day)
	return {"affinity_delta": da, "trust_delta": dt, "stage_changed": before != s["stage"], "stage": s["stage"]}


static func _auto_advance(s: Dictionary, day: int) -> void:
	var order := ["acquaintance", "friend", "trusted"]
	for st in order:
		if stage_index(s["stage"]) >= stage_index(st):
			continue
		var req: Dictionary = AUTO_RULES[st]
		if float(s["affinity"]) >= req["affinity"] and float(s["trust"]) >= req["trust"]:
			s["stage"] = st
			_add_history(s, day, "관계가 '%s'(으)로 발전" % STAGE_KO[st])
		else:
			break


## 제안 가능 여부(플레이어 쪽 조건). 반환 {"ok": bool, "reason": String}
static func can_propose(s: Dictionary, kind: String, day: int) -> Dictionary:
	if not s.get("romance_open", true):
		return {"ok": false, "reason": "romance_closed"}
	if day < int(s.get("decline_until_day", 0)):
		return {"ok": false, "reason": "cooldown"}
	if kind == "lover":
		if s["stage"] != "trusted":
			return {"ok": false, "reason": "stage"}
		return {"ok": true, "reason": ""}
	if kind == "spouse":
		if s["stage"] != "lover":
			return {"ok": false, "reason": "stage"}
		return {"ok": true, "reason": ""}
	return {"ok": false, "reason": "unknown_kind"}


## 기본 최소 조건(수치). 이것만으로는 관계가 바뀌지 않는다 — 캐릭터 판단(judgment)이 함께 필요.
static func meets_base(s: Dictionary, kind: String, day: int, offsets: Dictionary = {}) -> bool:
	var a := float(s["affinity"])
	var t := float(s["trust"])
	var da := float(offsets.get("affinity", 0.0))
	var dt := float(offsets.get("trust", 0.0))
	if kind == "lover":
		return a >= LOVER_REQ["affinity"] + da and t >= LOVER_REQ["trust"] + dt
	if kind == "spouse":
		return a >= SPOUSE_REQ["affinity"] + da and t >= SPOUSE_REQ["trust"] + dt \
			and int(s.get("lover_since_day", -1)) >= 0 \
			and day - int(s["lover_since_day"]) >= int(SPOUSE_REQ["days_as_lover"])
	return false


## 제안 처리. judgment = 캐릭터 판단 결과 {"accept": bool, "reason": String, "cooldown": bool}
## judgment가 없으면 기본 수치 조건만으로 판단한다(하위 호환·단위 테스트용).
## 반환 {"accepted": bool, "reason": String}
static func propose(s: Dictionary, kind: String, day: int, judgment: Dictionary = {}) -> Dictionary:
	var c := can_propose(s, kind, day)
	if not c["ok"]:
		return {"accepted": false, "reason": c["reason"]}
	var ok := meets_base(s, kind, day)
	var reason := "not_ready"
	var cooldown := true
	if not judgment.is_empty():
		ok = bool(judgment.get("accept", false))
		reason = str(judgment.get("reason", "not_ready"))
		cooldown = bool(judgment.get("cooldown", true))
	if ok:
		s["stage"] = kind
		if kind == "lover":
			s["lover_since_day"] = day
		_add_history(s, day, "서로 동의하여 '%s' 관계가 됨" % STAGE_KO[kind])
		return {"accepted": true, "reason": ""}
	if cooldown:
		s["decline_until_day"] = day + DECLINE_COOLDOWN_DAYS
	_add_history(s, day, "'%s' 제안이 정중히 보류됨" % STAGE_KO[kind])
	return {"accepted": false, "reason": reason}


## 캐릭터의 먼저 한 제안을 플레이어가 받아들임(상호 동의 성립)
static func accept_initiative(s: Dictionary, kind: String, day: int) -> bool:
	var need := "trusted" if kind == "lover" else "lover"
	if s["stage"] != need or not s.get("romance_open", true):
		return false
	s["stage"] = kind
	if kind == "lover":
		s["lover_since_day"] = day
	_add_history(s, day, "캐릭터의 제안을 받아들여 '%s' 관계가 됨" % STAGE_KO[kind])
	return true


## 플레이어가 캐릭터의 제안을 미룸. 불이익 없음, 캐릭터는 한동안 다시 묻지 않는다.
static func decline_initiative(s: Dictionary, day: int, days: int = 7) -> void:
	s["initiative_until_day"] = day + days
	_add_history(s, day, "캐릭터의 제안에 '지금은 아니다'라고 답함")


## 플레이어가 연애/결혼 관계를 되돌림(깊은 신뢰로 복귀). 수치는 유지.
static func step_back(s: Dictionary, day: int) -> bool:
	if stage_index(s["stage"]) <= stage_index("trusted"):
		return false
	s["stage"] = "trusted"
	s["lover_since_day"] = -1
	_add_history(s, day, "관계를 '깊은 신뢰'로 되돌림")
	return true


## 플레이어가 이 캐릭터와의 연애 루트를 원하지 않음을 표시(제안 버튼 숨김)
static func set_romance_open(s: Dictionary, open: bool) -> void:
	s["romance_open"] = open


static func is_deep_trust(s: Dictionary) -> bool:
	return float(s["trust"]) >= DEEP_TRUST and stage_index(s["stage"]) >= stage_index("trusted")


static func describe(s: Dictionary) -> String:
	var tag := " · 잠정 초기관계" if s.get("provisional", false) else ""
	return "%s (호감 %d / 신뢰 %d)%s" % [STAGE_KO.get(s["stage"], s["stage"]), int(s["affinity"]), int(s["trust"]), tag]

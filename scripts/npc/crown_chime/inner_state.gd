class_name InnerState
extends RefCounted
## 캐릭터 내면 상태(7·8차 선행 기반, 규칙 기반·결정적). 게임 사건으로만 바뀌고, 모델 출력은 이 상태를 바꾸지 못한다.
## 실제 감정이나 의식을 주장하지 않는다 — 대사 생성과 행동 선택에 쓰는 '게임 내부 수치'다.
## - 감정(emo): 기쁨·슬픔·걱정·짜증(0~1). 시간이 지나면 캐릭터별 기준값으로 반감기에 따라 돌아온다.
## - 욕구(needs): 휴식·교류·일(0~1). 시간에 따라 쌓이고 사건으로 채워진다.
## - 목표(goal): 욕구·상황·가치로 고른다(쉬기·일하기·이야기하기·즐기기).
## - 판단 근거(log): 사건마다 무엇 때문에 어떻게 바뀌었는지 짧게 남긴다(최근 8개).
## 저장: 회차 파일의 run["minds"][캐릭터]에만 둔다(캐릭터·회차별 독립, 계정에는 없음). 형식 버전은 올리지 않고 빠진 키만 채운다.
## 수치·취향·가치는 data/persona/*.json의 "inner"(게임 창작)에서 읽는다.

const EMOTIONS := ["joy", "sadness", "worry", "irritation"]
const NEEDS := ["rest", "social", "duty"]
const EMO_KO := {"joy": "기쁨", "sadness": "서운함", "worry": "걱정", "irritation": "언짢음"}
const GOAL_KO := {"rest": "쉬고 싶다", "work": "맡은 일을 마치고 싶다", "talk": "누군가와 이야기하고 싶다", "enjoy": "좋아하는 것을 즐기고 싶다"}
const LOG_MAX := 8
## 확장(캐릭터 간 마음·장기 목표): 아래 키는 필요할 때만 만든다(bonds·long_goal·days). defaults/ensure에는 넣지 않아서
## 이 기능을 쓰지 않는 호스트(NpcTalk 저장 블록 등)의 직렬화 결과는 그대로다.
const BOND_DEFAULT := {"affinity": 0.5, "worry": 0.0}
const BOND_WORRY_SHOW := 0.3  # 이 이상이면 '마음에 걸리는 사람'으로 본다
const LONG_GOAL_KO := {"rest_well": "푹 쉬는 날을 만들고 싶다", "connect": "누군가와 더 가까워지고 싶다",
	"duty": "맡은 일을 제대로 해내고 싶다", "enjoy": "좋아하는 것을 더 즐기고 싶다"}
const GOAL_TO_LONG := {"rest": "rest_well", "talk": "connect", "work": "duty", "enjoy": "enjoy"}
const GOAL_ORDER := ["rest", "work", "talk", "enjoy"]  # 동점일 때 고르는 순서(결정적)
const DAYS_KEEP := 3
const LONG_GOAL_EXPIRE_DAYS := 5
const MIN_PER_DAY := 1440
const NEG_MARKERS := ["필요 없", "필요없", "귀찮", "싫", "별로", "쓸데없", "재미없", "지루", "대충", "쉬엄쉬엄", "그만두"]
const POS_MARKERS := ["좋아", "좋다", "최고", "재밌", "예쁘", "멋지", "필요해"]


static func defaults(inner: Dictionary) -> Dictionary:
	var emo := {}
	for e in EMOTIONS:
		emo[e] = float(inner.get("baseline", {}).get(e, 0.0))
	return {"mood": 0.0, "emo": emo, "needs": {"rest": 0.2, "social": 0.3, "duty": 0.3}, "goal": "", "goal_why": "",
		"last_min": -1, "log": []}


## 예전 회차(minds = {"mood": 0.0})도 그대로 읽히도록 빠진 키만 채운다. 기존 값은 건드리지 않는다.
static func ensure(state: Dictionary, inner: Dictionary) -> Dictionary:
	var d := defaults(inner)
	for k in d:
		if not state.has(k):
			state[k] = d[k]
	for e in EMOTIONS:
		if not state["emo"].has(e):
			state["emo"][e] = d["emo"][e]
	for n in NEEDS:
		if not state["needs"].has(n):
			state["needs"][n] = d["needs"][n]
	return state


static func _log(state: Dictionary, t: int, kind: String, why: String) -> void:
	var lg: Array = state["log"]
	lg.append({"t": t, "type": kind, "why": why})
	while lg.size() > LOG_MAX:
		lg.pop_front()


## 시간 경과: 감정은 기준값으로 반감기에 따라 돌아오고, 욕구는 쌓인다. now = GameClock.total_minutes()
## situation: {"on_duty": bool, "period": String, "activity": String}
static func tick(state: Dictionary, inner: Dictionary, now: int, situation: Dictionary) -> void:
	var last := int(state.get("last_min", -1))
	state["last_min"] = now
	if last < 0 or now <= last:
		_choose_goal(state, inner, situation)
		return
	var dt := float(mini(now - last, 1440))
	for e in EMOTIONS:
		var b := float(inner.get("baseline", {}).get(e, 0.0))
		var hl := maxf(1.0, float(inner.get("half_life_min", {}).get(e, 240)))
		var v := float(state["emo"][e])
		state["emo"][e] = b + (v - b) * pow(0.5, dt / hl)
	# 다른 캐릭터에 대한 걱정도 자기 '걱정' 반감기로 가라앉는다(호감은 사건으로만 바뀌고 저절로 줄지 않는다)
	if state.get("bonds", null) is Dictionary:
		var whl := maxf(1.0, float(inner.get("half_life_min", {}).get("worry", 240)))
		for o in state["bonds"]:
			if state["bonds"][o] is Dictionary:
				state["bonds"][o]["worry"] = float(state["bonds"][o].get("worry", 0.0)) * pow(0.5, dt / whl)
	var rates: Dictionary = inner.get("needs_rate_per_hour", {})
	var h := dt / 60.0
	var n: Dictionary = state["needs"]
	var resting := str(situation.get("activity", "")).contains("휴식") or str(situation.get("activity", "")).contains("낮잠")
	if resting or situation.get("period", "") == "night" and not situation.get("on_duty", false):
		n["rest"] = maxf(0.0, float(n["rest"]) - 0.15 * h)
	else:
		n["rest"] = minf(1.0, float(n["rest"]) + float(rates.get("rest", 0.05)) * h * (1.5 if situation.get("on_duty", false) else 1.0))
	n["social"] = minf(1.0, float(n["social"]) + float(rates.get("social", 0.05)) * h)
	if situation.get("on_duty", false):
		n["duty"] = maxf(0.0, float(n["duty"]) - 0.1 * h)  # 일하는 중이면 '일 욕구'가 채워진다
	else:
		n["duty"] = minf(1.0, float(n["duty"]) + float(rates.get("duty", 0.03)) * h)
	_choose_goal(state, inner, situation)
	if resting:
		_long_progress(state, inner, "rest_well", 0.1 * h, now)
	_track_day(state, inner, now, int(dt))


static func _choose_goal(state: Dictionary, inner: Dictionary, situation: Dictionary) -> void:
	var n: Dictionary = state["needs"]
	var duty_v := float(inner.get("values", {}).get("duty", 0.5))
	# 장기 목표가 있으면 그 쪽 바람의 문턱을 조금 낮춘다(여러 날에 걸친 목표가 하루 행동에 스며듦)
	var lg := _active_long(state)
	var bias := func(kind: String) -> float: return 0.05 if lg == kind else 0.0
	var rest_v := float(n["rest"])
	var duty_p := float(n["duty"]) * duty_v
	var on_duty: bool = situation.get("on_duty", false)
	var g := "enjoy"
	var why := "특별히 급한 일이 없음"
	if rest_v >= 0.6 and duty_p >= 0.45 - bias.call("duty") and not on_duty:
		# 가치 충돌: 피곤하지만 할 일도 마음에 걸림 → 책임감이 강하면(0.7 이상) 일을 고르되, 녹초(0.9 이상)면 쉰다
		var pick_work := duty_v >= 0.7 and rest_v < 0.9
		g = "work" if pick_work else "rest"
		why = "갈등: 피곤함(휴식 %.2f)과 할 일(일 %.2f × 책임감 %.2f) 사이 → %s" % [rest_v, float(n["duty"]), duty_v,
			"책임감이 커서 일을 고름" if pick_work else "쉬는 쪽을 고름"]
	elif rest_v >= 0.75 - bias.call("rest_well"):
		g = "rest"
		why = "많이 피곤함(휴식 %.2f)" % rest_v
	elif duty_p >= 0.45 - bias.call("duty") and not on_duty:
		g = "work"
		why = "할 일이 마음에 걸림(일 %.2f × 책임감 %.2f)" % [float(n["duty"]), duty_v]
	elif float(n["social"]) * float(inner.get("social_seek", 0.5)) >= 0.35 - bias.call("connect") and float(state["emo"]["irritation"]) < 0.4:
		g = "talk"
		why = "누군가와 이야기하고 싶음(교류 %.2f)" % float(n["social"])
	if lg != "" and GOAL_TO_LONG.get(g, "") == lg:
		why += " · 요즘 목표와 같은 방향"
	state["goal"] = g
	state["goal_why"] = why


# ---------------------------------------------------------------- 장기 목표(여러 날, 규칙·결정적)
## 진행 중인 장기 목표 id. 없거나 이미 이뤘으면 "".
static func _active_long(state: Dictionary) -> String:
	var lg = state.get("long_goal", null)
	if not (lg is Dictionary) or lg.is_empty() or lg.get("done_day", -1) != -1:
		return ""
	return str(lg.get("id", ""))


## 하루 동안 어떤 바람이 얼마나 오래 이어졌는지(게임 분) 기록하고, 날이 바뀌면 장기 목표를 정한다.
static func _track_day(state: Dictionary, inner: Dictionary, now: int, dt: int) -> void:
	var day := now / MIN_PER_DAY
	if not (state.get("days", null) is Array):
		state["days"] = []
	var days: Array = state["days"]
	if days.is_empty() or int(days.back().get("day", -1)) != day:
		var changed := not days.is_empty()
		days.append({"day": day, "rest": 0, "work": 0, "talk": 0, "enjoy": 0})
		while days.size() > DAYS_KEEP + 1:  # 지난 3일 + 오늘
			days.pop_front()
		if changed:
			_review_long_goal(state, inner, now)
	var g := str(state.get("goal", ""))
	if g in GOAL_ORDER and dt > 0:
		days.back()[g] = int(days.back().get(g, 0)) + dt


## 지난 날들(오늘 제외)에서 가장 오래 이어진 바람을 여러 날에 걸친 목표로 삼는다. 이미 목표가 있으면 기한만 확인한다.
static func _review_long_goal(state: Dictionary, inner: Dictionary, now: int) -> void:
	var day := now / MIN_PER_DAY
	var lg = state.get("long_goal", {})
	if lg is Dictionary and not lg.is_empty():
		if lg.get("done_day", -1) == -1 and day - int(lg.get("since_day", day)) < LONG_GOAL_EXPIRE_DAYS:
			return  # 아직 진행 중
		if lg.get("done_day", -1) == -1:
			_log(state, now, "long_goal", "'%s'은(는) 이루지 못한 채 접음(%d일 경과)" % [LONG_GOAL_KO.get(lg.get("id", ""), ""), day - int(lg.get("since_day", day))])
	var totals := {}
	var past: Array = (state["days"] as Array).slice(0, -1)
	for g in GOAL_ORDER:
		totals[g] = 0
		for d in past:
			totals[g] += int(d.get(g, 0))
	var best := ""
	var best_v := 0
	for g in GOAL_ORDER:
		if int(totals[g]) > best_v:
			best_v = int(totals[g])
			best = g
	if best == "":
		state["long_goal"] = {}
		return
	var id: String = GOAL_TO_LONG[best]
	state["long_goal"] = {"id": id, "since_day": day, "progress": 0.0, "done_day": -1,
		"why": "최근 %d일 동안 '%s' 바람이 가장 오래 이어짐(%d분)" % [past.size(), GOAL_KO[best], best_v]}
	_log(state, now, "long_goal", "새 목표: %s — %s" % [LONG_GOAL_KO[id], state["long_goal"]["why"]])


## 장기 목표 진행. 다 차면 이룬 것으로 기록하고 기쁨이 조금 오른다(다음 날 새 목표를 고른다).
static func _long_progress(state: Dictionary, _inner: Dictionary, id: String, amount: float, now: int) -> void:
	if _active_long(state) != id or amount <= 0.0:
		return
	var lg: Dictionary = state["long_goal"]
	lg["progress"] = snappedf(minf(1.0, float(lg.get("progress", 0.0)) + amount), 0.001)
	if float(lg["progress"]) >= 1.0:
		lg["done_day"] = now / MIN_PER_DAY
		_bump(state, "joy", 0.2)
		_log(state, now, "long_goal", "목표를 이룸: %s" % LONG_GOAL_KO.get(id, id))


## 표시·프롬프트용 장기 목표 요약. 없으면 "".
static func long_goal_text(state: Dictionary) -> String:
	var lg = state.get("long_goal", {})
	if not (lg is Dictionary) or lg.is_empty():
		return ""
	var name := str(LONG_GOAL_KO.get(lg.get("id", ""), ""))
	if lg.get("done_day", -1) != -1:
		return "%s (이룸)" % name
	return "%s (%d%%)" % [name, int(round(float(lg.get("progress", 0.0)) * 100.0))]


# ---------------------------------------------------------------- 캐릭터 간 마음(호감·걱정, 규칙·결정적)
## 다른 캐릭터에 대한 마음. 없으면 만든다(쓰기용).
static func bond(state: Dictionary, other: String) -> Dictionary:
	if not (state.get("bonds", null) is Dictionary):
		state["bonds"] = {}
	var b: Dictionary = state["bonds"]
	if not (b.get(other, null) is Dictionary):
		b[other] = BOND_DEFAULT.duplicate()
	for k in BOND_DEFAULT:
		if not b[other].has(k):
			b[other][k] = BOND_DEFAULT[k]
	return b[other]


## 읽기 전용: 상태를 바꾸지 않고 마음 값을 돌려준다.
static func bond_of(state: Dictionary, other: String) -> Dictionary:
	var b = state.get("bonds", {})
	if b is Dictionary and b.get(other, null) is Dictionary:
		return BOND_DEFAULT.merged(b[other], true)
	return BOND_DEFAULT.duplicate()


## 상대를 얼마나 챙기는지(가치에서 계산): protect_<상대>, care, people_wellbeing, friends 중 큰 값. 모두 없으면 0.5.
static func care_for(inner: Dictionary, other: String) -> float:
	var v: Dictionary = inner.get("values", {})
	var best := -1.0
	for k in ["protect_" + other, "care", "people_wellbeing", "friends"]:
		if v.has(k):
			best = maxf(best, float(v[k]))
	return clampf(best if best >= 0.0 else 0.5, 0.0, 1.0)


## 가장 마음에 걸리는 상대 id(걱정이 BOND_WORRY_SHOW 이상인 것 중 가장 큰 것, 같으면 id 순). 없으면 "".
static func worried_about(state: Dictionary) -> String:
	var b = state.get("bonds", {})
	if not (b is Dictionary):
		return ""
	var best := ""
	var best_w := BOND_WORRY_SHOW - 0.0001
	var ids: Array = b.keys()
	ids.sort()
	for o in ids:
		var w := float(bond_of(state, o)["worry"])
		if w > best_w:
			best_w = w
			best = o
	return best


## 캐릭터 간 대화 화제(규칙·결정적, 모델 호출 없음). 우선순위: 걱정되는 상대의 안부 > 언짢은 상대 달래기 >
## 기분 좋은 상대와 밝은 이야기 > 둘 다 좋아하는 것. recent(최근 화제 key·대상)에 있는 것은 건너뛴다.
## 반환 {"key", "hint", "why"}. key가 ""이면 근거가 없으니 기존 방식(관심사 후보)을 쓴다.
## 힌트는 '무슨 일인지'를 지어내지 않도록 상태만 말한다.
static func pick_topic(a: Dictionary, b: Dictionary, recent: Array = []) -> Dictionary:
	# a/b: {"id", "name", "state", "cfg"}
	var cands := []
	var worries := []
	for p in [[a, b], [b, a]]:
		var w := float(bond_of(p[0]["state"], p[1]["id"])["worry"])
		if w >= BOND_WORRY_SHOW:
			worries.append([w, p])
	worries.sort_custom(func(x, y): return x[0] > y[0])
	for wp in worries:
		var s: Dictionary = wp[1][0]
		var o: Dictionary = wp[1][1]
		cands.append({"key": "check_on:" + str(s["id"]), "hint": "%s은(는) %s이(가) 마음에 걸려 넌지시 안부를 묻는다. 무슨 일이 있었는지는 단정하지 않는다." % [s["name"], o["name"]],
			"why": "%s → %s 걱정 %.2f" % [s["name"], o["name"], wp[0]]})
	for p in [[a, b], [b, a]]:
		var dom := dominant(p[1]["state"], p[1]["cfg"])
		if dom["emotion"] == "irritation":
			cands.append({"key": "soothe:" + str(p[1]["id"]), "hint": "%s이(가) 조금 언짢아 보인다. %s은(는) 짧고 부드럽게 말을 건넨다." % [p[1]["name"], p[0]["name"]],
				"why": "%s 언짢음 두드러짐" % p[1]["name"]})
	for p in [[a, b], [b, a]]:
		var dom2 := dominant(p[1]["state"], p[1]["cfg"])
		if dom2["emotion"] == "joy":
			cands.append({"key": "bright:" + str(p[1]["id"]), "hint": "%s의 기분이 좋아 보인다. 밝은 분위기로 가볍게 이야기한다." % p[1]["name"],
				"why": "%s 기쁨 두드러짐" % p[1]["name"]})
	for like in a["cfg"].get("likes", []):
		if str(like) in b["cfg"].get("likes", []):
			cands.append({"key": "like:" + str(like), "hint": "둘 다 좋아하는 '%s' 이야기를 나눈다." % like, "why": "공통 취향 '%s'" % like})
	for c in cands:
		if not (c["key"] in recent):
			return c
	return {"key": "", "hint": "", "why": "근거 없음"}


static func _bump(state: Dictionary, e: String, d: float) -> void:
	state["emo"][e] = clampf(float(state["emo"][e]) + d, 0.0, 1.0)


## 사건 평가. event: {"type": String, "actor": String, "text": String, "item": String, "with": String}
## 반환: {"intensity": float, "why": String}. 세기는 중요 기억 판정에 쓴다(0.3 이상 중요, 0.5 이상 매우 중요).
static func appraise(state: Dictionary, inner: Dictionary, event: Dictionary, now: int) -> Dictionary:
	var t := str(event.get("type", ""))
	var likes: Array = inner.get("likes", [])
	var dislikes: Array = inner.get("dislikes", [])
	var intensity := 0.0
	var why := ""
	match t:
		"gift":
			var item := str(event.get("item", ""))
			var liked := likes.any(func(x): return item.contains(str(x)) or str(x).contains(item))
			_bump(state, "joy", 0.25 + (0.15 if liked else 0.0))
			state["needs"]["social"] = maxf(0.0, float(state["needs"]["social"]) - 0.3)
			intensity = 0.4 + (0.15 if liked else 0.0)
			why = "선물을 받음" + (" — 좋아하는 %s" % item if liked else "")
		"help":
			var dv := float(inner.get("values", {}).get("duty", 0.5))
			_bump(state, "joy", 0.2 + 0.1 * dv)
			_bump(state, "worry", -0.1)
			state["needs"]["duty"] = maxf(0.0, float(state["needs"]["duty"]) - 0.2)
			intensity = 0.3 + 0.1 * dv
			why = "일을 도와줌(책임감 %.2f)" % dv
		"talk":
			state["needs"]["social"] = maxf(0.0, float(state["needs"]["social"]) - 0.15)
			var st := stance(inner, str(event.get("text", "")))
			if st["stance"] == "disagree":
				_bump(state, "irritation", 0.08)
				intensity = 0.15
			elif st["stance"] == "agree":
				_bump(state, "joy", 0.05)
				intensity = 0.1
			else:
				intensity = 0.05
			why = "대화" + ((" — " + str(st["why"])) if st["why"] != "" else "")
		"declined", "later":
			_bump(state, "sadness", 0.25)
			intensity = 0.5
			why = "마음을 전했지만 이번에는 이어지지 않음"
		"accepted":
			_bump(state, "joy", 0.4)
			_bump(state, "sadness", -0.2)
			intensity = 0.6
			why = "마음이 통함"
		"npc_chat":
			state["needs"]["social"] = maxf(0.0, float(state["needs"]["social"]) - 0.2)
			_bump(state, "joy", 0.05)
			intensity = 0.1
			why = "%s와(과) 이야기를 나눔" % str(event.get("with", ""))
			# 캐릭터 간 마음: with_id가 있을 때만(예전 호출은 그대로). other_emotion은 호스트가 상대의 '두드러진 감정'을
			# 게임 상태에서 읽어 넘긴다(모델 출력이 아님).
			var oid := str(event.get("with_id", ""))
			if oid != "":
				var bd := bond(state, oid)
				bd["affinity"] = snappedf(clampf(float(bd["affinity"]) + 0.03 + 0.02 * float(inner.get("social_seek", 0.5)), 0.0, 1.0), 0.001)
				var oe := str(event.get("other_emotion", ""))
				if oe in ["sadness", "worry", "irritation"]:
					var care := care_for(inner, oid)
					bd["worry"] = snappedf(clampf(float(bd["worry"]) + 0.3 * care, 0.0, 1.0), 0.001)
					why += " — %s의 %s이(가) 마음에 걸림(챙김 %.2f)" % [str(event.get("with", oid)), EMO_KO[oe], care]
				elif oe == "joy" and float(bd["worry"]) > 0.0:
					bd["worry"] = snappedf(maxf(0.0, float(bd["worry"]) - 0.2), 0.001)
					why += " — 즐거워 보여 안심함"
		_:
			return {"intensity": 0.0, "why": ""}
	# 장기 목표 진행(확정된 게임 사건만)
	match t:
		"talk", "npc_chat":
			_long_progress(state, inner, "connect", 0.15 if t == "npc_chat" else 0.1, now)
			if t == "talk" and intensity >= 0.1:
				_long_progress(state, inner, "enjoy", 0.1, now)
		"gift":
			_long_progress(state, inner, "connect", 0.15, now)
			if intensity > 0.4:
				_long_progress(state, inner, "enjoy", 0.25, now)
		"help":
			_long_progress(state, inner, "duty", 0.25, now)
	_log(state, now, t, why)
	return {"intensity": snappedf(intensity, 0.01), "why": why}


## 상대의 말에 대한 자기 입장(자동 동조하지 않음). 좋아하는 것을 깎아내리거나 싫어하는 것을 치켜세우면 반대,
## 가치(책임감 등)에 어긋나는 제안도 반대. 근거가 없으면 '중립' — 이때는 대사 생성에 입장을 강요하지 않는다.
static func stance(inner: Dictionary, text: String) -> Dictionary:
	var t := text.strip_edges()
	if t == "":
		return {"stance": "neutral", "why": ""}
	var neg := NEG_MARKERS.any(func(m): return t.contains(m))
	var pos := POS_MARKERS.any(func(m): return t.contains(m))
	for like in inner.get("likes", []):
		var k := str(like).split(" ")[-1]
		if t.contains(k):
			if neg:
				return {"stance": "disagree", "why": "좋아하는 '%s'을(를) 낮게 봄" % like}
			if pos:
				return {"stance": "agree", "why": "좋아하는 '%s' 이야기" % like}
	for dis in inner.get("dislikes", []):
		var k2 := str(dis).split(" ")[0]
		if t.contains(k2):
			if pos:
				return {"stance": "disagree", "why": "싫어하는 '%s'을(를) 좋게 봄" % dis}
			if neg:
				return {"stance": "agree", "why": "싫어하는 '%s' 이야기" % dis}
	var duty := float(inner.get("values", {}).get("duty", 0.0))
	if duty >= 0.7 and (t.contains("쉬엄쉬엄") or t.contains("대충") or t.contains("그만두")):
		return {"stance": "disagree", "why": "맡은 일을 소홀히 하자는 말(책임감 %.2f)" % duty}
	return {"stance": "neutral", "why": ""}


static func dominant(state: Dictionary, inner: Dictionary) -> Dictionary:
	var best := ""
	var best_d := 0.12
	for e in EMOTIONS:
		var d := float(state["emo"][e]) - float(inner.get("baseline", {}).get(e, 0.0))
		if d > best_d:
			best_d = d
			best = e
	return {"emotion": best, "delta": best_d}


## 대사 생성용 한 줄(게임 내부 상태 요약). 입장(stance)이 있으면 함께 준다.
## names: {캐릭터 id: 표시 이름} — 있으면 '마음에 걸리는 사람'을 이름으로 쓴다(없으면 그 줄을 생략).
static func describe(state: Dictionary, inner: Dictionary, st: Dictionary = {}, names: Dictionary = {}) -> String:
	var dom := dominant(state, inner)
	var parts := PackedStringArray()
	parts.append(("두드러진 감정: %s" % EMO_KO[dom["emotion"]]) if dom["emotion"] != "" else "감정: 평온")
	if str(state.get("goal", "")) != "":
		parts.append("지금 바람: %s" % GOAL_KO.get(state["goal"], state["goal"]))
	var lgid := _active_long(state)
	if lgid != "":
		parts.append("요즘 목표: %s" % LONG_GOAL_KO.get(lgid, lgid))
	var wa := worried_about(state)
	if wa != "" and names.has(wa):
		parts.append("마음에 걸리는 사람: %s(이유는 단정하지 말 것)" % names[wa])
	var line := "[지금 마음 — 게임 내부 상태, 말투에 은은하게만] " + " / ".join(parts)
	if st.get("stance", "neutral") == "disagree":
		line += "\n[이 말에 대한 너의 입장] 동의하지 않는다(%s). 상대를 존중하되, 억지로 맞장구치지 않는다." % st["why"]
	elif st.get("stance", "neutral") == "agree":
		line += "\n[이 말에 대한 너의 입장] 공감한다(%s)." % st["why"]
	return line


## 먼저 말을 걸지(규칙 기반, 모델 호출 없음). ctx: {"player_near": bool, "player_busy": bool, "on_duty": bool,
## "now": int, "cooldown_until": int, "today_count": int, "daily_max": int}
static func want_to_approach(state: Dictionary, ctx: Dictionary) -> Dictionary:
	if not ctx.get("player_near", false):
		return {"ok": false, "why": "far"}
	if ctx.get("player_busy", false):
		return {"ok": false, "why": "player_busy"}  # 플레이어 입력·대화 우선
	if ctx.get("on_duty", false):
		return {"ok": false, "why": "on_duty"}
	if int(ctx.get("now", 0)) < int(ctx.get("cooldown_until", 0)):
		return {"ok": false, "why": "cooldown"}
	if int(ctx.get("today_count", 0)) >= int(ctx.get("daily_max", 3)):
		return {"ok": false, "why": "daily_max"}
	if str(state.get("goal", "")) != "talk":
		return {"ok": false, "why": "goal_" + str(state.get("goal", ""))}
	if float(state["emo"]["irritation"]) >= 0.4:
		return {"ok": false, "why": "irritated"}
	return {"ok": true, "why": str(state.get("goal_why", ""))}

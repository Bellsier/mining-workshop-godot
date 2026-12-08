class_name Persona
extends RefCounted
## 캐릭터 인격·말투 프로필(6차 기반). res://data/persona/<id>.json 을 읽기 전용으로 읽는다.
## - 원작 설정(data/canon)과 분리: 원작 설정을 바꾸지 않으며, 충돌하면 원작 설정이 우선한다.
## - 모든 항목은 status로 출처를 구분한다: confirmed(근거 확인, source_ref 필수) / provisional(잠정) / creative(게임 창작).
## - 프롬프트에는 확정이 아닌 항목에 표시를 붙여 넣고, 글자 예산 안에서만 넣는다.
## - 예시 문장은 '분위기 참고'로만 주입한다(그대로 따라 말하게 하지 않음).

const STATUSES := ["confirmed", "provisional", "creative"]
const MAX_EXAMPLE_CHARS := 90
const DEFAULT_BUDGET := 520


static func load_profile(char_id: String) -> Dictionary:
	var path := "res://data/persona/%s.json" % char_id
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary):
		return {}
	_read_only(d)
	return d


static func _read_only(v: Variant) -> void:
	if v is Dictionary:
		for k in v:
			_read_only(v[k])
		v.make_read_only()
	elif v is Array:
		for x in v:
			_read_only(x)
		v.make_read_only()


static func _items(p: Dictionary) -> Array:
	var out: Array = []
	for k in p.get("voice", {}):
		out.append(["voice." + str(k), p["voice"][k]])
	for k in p.get("registers", {}):
		out.append(["registers." + str(k), p["registers"][k]])
	for i in p.get("guides", []).size():
		out.append(["guides[%d]" % i, p["guides"][i]])
	for i in p.get("examples", []).size():
		out.append(["examples[%d]" % i, p["examples"][i]])
	for i in p.get("interests", []).size():
		out.append(["interests[%d]" % i, p["interests"][i]])
	return out


## 검증: 반환은 문제 목록(비면 통과). canon을 주면 원작 설정과의 충돌도 본다.
static func validate(p: Dictionary, canon: Dictionary = {}, other_names: Array = []) -> Array:
	var issues: Array = []
	if p.is_empty():
		return ["프로필 없음"]
	for pair in _items(p):
		var where: String = pair[0]
		var it = pair[1]
		if not (it is Dictionary):
			issues.append("%s: 형식 오류" % where)
			continue
		var st := str(it.get("status", ""))
		if not (st in STATUSES):
			issues.append("%s: 알 수 없는 status '%s'" % [where, st])
		if st == "confirmed" and str(it.get("source_ref", "")).strip_edges() == "":
			issues.append("%s: confirmed인데 source_ref 없음" % where)
	for i in p.get("examples", []).size():
		var line := str(p["examples"][i].get("line", ""))
		if line.length() > MAX_EXAMPLE_CHARS:
			issues.append("examples[%d]: %d자 초과" % [i, MAX_EXAMPLE_CHARS])
		for on in other_names:
			if line.begins_with(str(on) + ":"):
				issues.append("examples[%d]: 다른 인물 대사 형식" % i)
	for k in p.get("registers", {}):
		if not (str(p["registers"][k].get("expect", "")) in ["polite", "plain"]):
			issues.append("registers.%s: expect는 polite 또는 plain" % k)
	var cs: Dictionary = p.get("conversation_style", {})
	for k in ["ask_back", "opinion", "recall", "topic_shift", "disagree"]:
		var v := float(cs.get(k, 0.0))
		if v < 0.0 or v > 1.0:
			issues.append("conversation_style.%s: 0~1 범위 밖" % k)
	# 원작 설정과 충돌: 프로필이 원작 말투 항목을 다른 값으로 덮어쓰려 하면 충돌(원작 우선)
	var ov: Dictionary = p.get("speech_override", {})
	var sp: Dictionary = canon.get("speech", {})
	for k in ov:
		if sp.has(k) and str(sp[k].get("value", "")) != str(ov[k]):
			issues.append("speech_override.%s: 원작 설정('%s')과 충돌 — 원작 우선" % [k, sp[k].get("value", "")])
	return issues


static func tag(it: Dictionary) -> String:
	match str(it.get("status", "")):
		"confirmed":
			return ""
		"creative":
			return " (게임 창작)"
	return " (잠정)"


## ctx 조건(when)에 맞는가: partner, stage_min/stage_max, mood, weather
static func matches(when: Dictionary, ctx: Dictionary) -> bool:
	if when.has("partner") and str(when["partner"]) != str(ctx.get("partner", "player")):
		return false
	if when.has("mood") and str(when["mood"]) != str(ctx.get("mood_id", "")):
		return false
	if when.has("weather") and str(when["weather"]) != str(ctx.get("weather_id", "")):
		return false
	var si := Relationship.stage_index(str(ctx.get("stage", "stranger")))
	if when.has("stage_min") and si < Relationship.stage_index(str(when["stage_min"])):
		return false
	if when.has("stage_max") and si > Relationship.stage_index(str(when["stage_max"])):
		return false
	return true


## 바뀌지 않는 부분(말투 요약): 프롬프트 앞쪽(캐시 구역)에 둔다.
static func static_section(p: Dictionary) -> String:
	if p.is_empty():
		return ""
	var out := PackedStringArray()
	for k in ["summary", "endings", "avoid"]:
		var it: Dictionary = p.get("voice", {}).get(k, {})
		if not it.is_empty():
			out.append("- %s%s" % [it.get("text", ""), tag(it)])
	var regs: Dictionary = p.get("registers", {})
	for k in regs:
		out.append("- 상대가 %s일 때: %s%s" % [PARTNER_KO.get(k, k), regs[k].get("text", ""), tag(regs[k])])
	return "[말투 프로필]\n" + "\n".join(out)


## 상황별 부분(지침·예시): 예산 안에서 고른다. seed로 예시를 돌려 써서 같은 예시만 반복되지 않게 한다.
static func situational_section(p: Dictionary, ctx: Dictionary, seed: int, budget: int = DEFAULT_BUDGET,
		with_examples: bool = true) -> String:
	if p.is_empty():
		return ""
	var lines := PackedStringArray()
	var used := 0
	for g in p.get("guides", []):
		if matches(g.get("when", {}), ctx):
			var l := "- %s%s" % [g.get("text", ""), tag(g)]
			if used + l.length() > budget / 2:
				break
			lines.append(l)
			used += l.length()
			if lines.size() >= 2:
				break
	var ex: Array = p.get("examples", []).filter(func(e): return matches(e.get("when", {}), ctx)) if with_examples else []
	var ex_lines := PackedStringArray()
	if not ex.is_empty():
		var start := absi(seed) % ex.size()
		for j in mini(2, ex.size()):
			var e: Dictionary = ex[(start + j) % ex.size()]
			var l := "- \"%s\"%s" % [e.get("line", ""), tag(e)]
			if used + l.length() > budget:
				break
			ex_lines.append(l)
			used += l.length()
	var out := ""
	if not lines.is_empty():
		out += "[지금 상황의 말투 지침]\n" + "\n".join(lines)
	if not ex_lines.is_empty():
		out += ("\n\n" if out != "" else "") + "[말투 분위기 참고 — 그대로 옮기지 말고 매번 새로 말할 것]\n" + "\n".join(ex_lines)
	return out


const PARTNER_KO := {"player": "손님(플레이어)", "crown": "크라운", "chime": "차임", "ui": "우이"}


## 상대별로 기대하는 말씨: "polite"(존댓말) | "plain"(반말·하라체) | ""(정보 없음)
static func expected_register(p: Dictionary, partner: String) -> String:
	return str(p.get("registers", {}).get(partner, {}).get("expect", ""))


const POLITE_END := ["요", "니다", "니까", "죠", "시오", "지요", "옵니다"]
const PLAIN_END := ["느냐", "거라", "니라", "구나", "하마", "으마", "는다", "냐", "라", "야", "어", "지", "자", "군", "다", "마", "아", "네"]


## 문장 끝 어미로 말씨 신호를 센다(약한 신호). 반환 {"polite": n, "plain": n, "total": n}
static func register_signals(text: String) -> Dictionary:
	var t := text.replace("\n", ".").replace("!", ".").replace("?", ".").replace("…", ".")
	var pol := 0
	var pla := 0
	var tot := 0
	for raw in t.split(".", false):
		var sen := raw.strip_edges().trim_suffix("\"").trim_suffix("」").strip_edges()
		if sen.length() < 2:
			continue
		tot += 1
		var hit := false
		for e in POLITE_END:
			if sen.ends_with(e):
				pol += 1
				hit = true
				break
		if hit:
			continue
		for e in PLAIN_END:
			if sen.ends_with(e):
				pla += 1
				break
	return {"polite": pol, "plain": pla, "total": tot}


## 기대 말씨와 '뚜렷하게' 다를 때만 true: 2문장 이상, 기대 쪽 신호 0개, 반대 신호 2개 이상.
## 정상 존댓말·섞인 말씨·짧은 감탄은 오류로 보지 않는다(디렉터 지시: 약한 신호 기반, 말투 강요 금지).
static func register_mismatch(text: String, expect: String) -> bool:
	if expect == "":
		return false
	var s := register_signals(text)
	if int(s["total"]) < 2:
		return false
	if expect == "polite":
		return int(s["polite"]) == 0 and int(s["plain"]) >= 2
	return int(s["plain"]) == 0 and int(s["polite"]) >= 2

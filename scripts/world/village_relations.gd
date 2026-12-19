extends RefCounted
## LIFE AND RELATIONS (candidate, data/relations.json): an optional path with one village resident, by mutual
## consent between adults - friends, dating, engaged, married and living together - plus optional dates, shared
## hobbies, trips and anniversaries. Pure functions of the save's "relations" block, the bond days
## (state.residents) and the game day; no model call, no random number, no clock.
##
## Never: a bond that falls, a daily task, a cost for staying single, a cost for a "not yet" or for stepping
## back. A "not yet" only waits a day; stepping back keeps every bond day and memory.
##
## Save block (optional key, saveVersion 1 unchanged; a save without it has no relationship):
##   relations = {"partner": "<resident id>" or "", "stage": "" | "dating" | "engaged" | "married",
##                "since": day the stage began, "married_day": day or -1, "dates": whole, "last_date": day or -1,
##                "hobbies": {hobby id: whole}, "waits": {resident id: first day to ask again},
##                "memories": [{"day": d, "kind": event key, "with": id}] (the last 30)}
## There is one partner at most: the shape itself rules out two marriages.

const Residents := preload("res://scripts/world/village_residents.gd")
const DATA_PATH := "res://data/relations.json"
const STAGES := ["", "dating", "engaged", "married"]
const STAGE_NAMES := {"": "친구", "dating": "연인", "engaged": "약혼", "married": "배우자"}
const MEMORY_CAP := 30

static var _data: Dictionary = {}

static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return _data

static func empty() -> Dictionary:
	return {"partner": "", "stage": "", "since": -1, "married_day": -1, "dates": 0, "last_date": -1, "hobbies": {},
		"waits": {}, "memories": []}

static func _rule(key: String) -> int:
	return int(data().rules[key])

## Whether the relationship path is offered with this resident at all (adult and open in the candidate data).
static func eligible(id: String) -> bool:
	return data().adults.get(id, false) == true and data().open.get(id, false) == true and not Residents.find(id).is_empty()

static func stage_with(rel: Dictionary, id: String) -> String:
	return str(rel.stage) if str(rel.partner) == id else ""

static func spouse(rel: Dictionary) -> String:
	return str(rel.partner) if rel.stage == "married" else ""

## Anniversary of the wedding today (every anniversary_every_days days after it).
static func anniversary(rel: Dictionary, day: int) -> bool:
	var since := int(rel.married_day)
	return rel.stage == "married" and since >= 0 and day > since and (day - since) % _rule("anniversary_every_days") == 0

## What can be chosen with a resident now: [{action, label, ok, why}]. facts: {garden: bool, night: bool,
## stops: Array of visited stop zones}. "talk" is always first and always ok.
static func options(rel: Dictionary, id: String, bond_days: int, day: int, facts: Dictionary) -> Array:
	var out: Array = [{"action": "talk", "label": "이야기하기", "ok": true, "why": ""}]
	if not eligible(id):
		return out
	var stage := stage_with(rel, id)
	var other := str(rel.partner) != "" and str(rel.partner) != id
	match stage:
		"":
			var why := ""
			if other:
				why = "이미 함께하는 사람이 있어요"
			elif bond_days < _rule("confess_bond_days"):
				why = "조금 더 친해지면 (대화한 날 %d/%d)" % [bond_days, _rule("confess_bond_days")]
			elif day < int(rel.waits.get(id, 0)):
				why = "내일 다시 이야기해 봐요"
			out.append({"action": "confess", "label": "마음 전하기", "ok": why.is_empty(), "why": why})
		"dating", "engaged", "married":
			for d: Dictionary in data().dates:
				var need := _date_need(d, facts)
				out.append({"action": "date:" + str(d.id), "label": str(d.name), "ok": need.is_empty(), "why": need})
			for h: Dictionary in data().hobbies:
				out.append({"action": "hobby:" + str(h.id), "label": str(h.name), "ok": true, "why": ""})
			if stage == "dating":
				var days := day - int(rel.since)
				var why := ""
				if days < _rule("propose_after_days") or int(rel.dates) < _rule("propose_after_dates"):
					why = "함께한 날 %d/%d · 데이트 %d/%d" % [days, _rule("propose_after_days"), int(rel.dates), _rule("propose_after_dates")]
				out.append({"action": "propose", "label": "청혼하기", "ok": why.is_empty(), "why": why})
			elif stage == "engaged":
				var ready := day - int(rel.since) >= _rule("wedding_after_days")
				out.append({"action": "wedding", "label": "결혼식 올리기", "ok": ready, "why": "" if ready else "내일 광장에서"})
			if anniversary(rel, day):
				out.append({"action": "anniversary", "label": "기념일 보내기", "ok": true, "why": ""})
			out.append({"action": "step_back", "label": "친구로 돌아가기" if stage != "married" else "따로 지내기", "ok": true, "why": ""})
	return out

static func _date_need(d: Dictionary, facts: Dictionary) -> String:
	match str(d.needs):
		"garden": return "" if facts.get("garden", false) else "정원이 생기면"
		"night": return "" if facts.get("night", false) else "밤에"
		"stop": return "" if not (facts.get("stops", []) as Array).is_empty() else "외곽 거점을 다녀오면"
	return ""

## Does one choice. Returns {ok, rel (a new block), line, event ("" or an event key), why}. The input is not
## changed; a refused choice returns the block as it was.
static func act(rel: Dictionary, id: String, action: String, bond_days: int, day: int, facts: Dictionary) -> Dictionary:
	var next := rel.duplicate(true)
	var found: Dictionary = {}
	for o: Dictionary in options(rel, id, bond_days, day, facts):
		if o.action == action:
			found = o
	if found.is_empty() or not found.ok:
		return {"ok": false, "rel": next, "line": "", "event": "", "why": str(found.get("why", "지금은 할 수 없어요"))}
	var lines: Dictionary = data().lines
	var event := ""
	var line := ""
	match action.get_slice(":", 0):
		"talk":
			return {"ok": true, "rel": next, "line": "", "event": "", "why": ""}
		"confess":
			# Consent is the resident's: open, adult, a close friend, nobody else. Below that the option is not
			# offered at all, so the answer here is yes; a "not yet" comes from the rule below only.
			if Residents.bond_stage(bond_days) < 2:
				next.waits[id] = day + _rule("retry_after_days")
				return {"ok": true, "rel": next, "line": str(lines.confess_not_yet), "event": "", "why": ""}
			next.partner = id
			next.stage = "dating"
			next.since = day
			next.dates = 0
			next.last_date = -1
			next.hobbies = {}
			next.waits.erase(id)
			event = "confess"
			line = str(lines.confess_yes)
		"date":
			var first := int(next.dates) == 0
			if int(next.last_date) != day:
				next.dates = int(next.dates) + 1
				next.last_date = day
			event = "first_date" if first else ("trip" if action == "date:trip" else "")
			line = str(lines.date)
		"hobby":
			var hid := action.get_slice(":", 1)
			next.hobbies[hid] = int(next.hobbies.get(hid, 0)) + 1
			line = str(lines.hobby)
		"propose":
			next.stage = "engaged"
			next.since = day
			event = "propose"
			line = str(lines.propose_yes)
		"wedding":
			next.stage = "married"
			next.since = day
			next.married_day = day
			event = "wedding"
			line = str(lines.wedding)
		"anniversary":
			event = "anniversary"
			line = str(lines.anniversary)
		"step_back":
			var keep: Dictionary = next.duplicate(true)
			next = empty()
			next.memories = keep.memories
			next.waits = keep.waits
			line = str(lines.step_back)
	if not event.is_empty():
		var memories: Array = next.memories
		memories.append({"day": day, "kind": event, "with": id})
		while memories.size() > MEMORY_CAP:
			memories.pop_front()
	return {"ok": true, "rel": next, "line": line, "event": event, "why": ""}

## The event's illustration (a picture file in art/lab/relations/, not registered yet) or its fallback card.
static func event_card(event: String, id: String) -> Dictionary:
	var title := str(data().events.get(event, event))
	var r := Residents.find(id)
	var path := "res://art/lab/relations/event-%s.png" % event
	return {"title": title, "with": str(r.get("name", id)), "picture": path if ResourceLoader.exists(path) else ""}

## Cleans a saved block. Anything unknown or out of range is dropped; an impossible combination (a partner
## nobody knows, a stage without a partner) becomes no relationship, keeping the memories that are valid.
static func clean(raw: Variant) -> Dictionary:
	var out := empty()
	if not raw is Dictionary:
		return out
	var memories: Array = []
	if raw.get("memories") is Array:
		for m: Variant in raw.memories:
			if m is Dictionary and _day(m.get("day")) >= 0 and data().events.has(str(m.get("kind"))) and m.get("kind") != "note" \
					and not Residents.find(str(m.get("with"))).is_empty():
				memories.append({"day": _day(m.day), "kind": str(m.kind), "with": str(m.with)})
	while memories.size() > MEMORY_CAP:
		memories.pop_front()
	out.memories = memories
	if raw.get("waits") is Dictionary:
		for id: Variant in raw.waits:
			if id is String and not Residents.find(id).is_empty() and _day(raw.waits[id]) >= 0:
				out.waits[id] = _day(raw.waits[id])
	var partner: Variant = raw.get("partner", "")
	var stage: Variant = raw.get("stage", "")
	if not partner is String or not stage is String or stage not in STAGES or partner == "" or stage == "" or not eligible(partner):
		return out
	var since := _day(raw.get("since"))
	if since < 0:
		return out
	out.partner = partner
	out.stage = stage
	out.since = since
	out.married_day = _day(raw.get("married_day")) if stage == "married" and _day(raw.get("married_day")) >= 0 else (since if stage == "married" else -1)
	out.dates = maxi(0, _day(raw.get("dates")))
	out.last_date = _day(raw.get("last_date"))
	if raw.get("hobbies") is Dictionary:
		for h: Dictionary in data().hobbies:
			var n := _day(raw.hobbies.get(h.id))
			if n > 0:
				out.hobbies[str(h.id)] = n
	return out

## A whole day number >= 0, or -1.
static func _day(v: Variant) -> int:
	if (v is int or v is float) and is_finite(float(v)) and float(v) == floorf(float(v)) and float(v) >= 0.0 and float(v) < 1e12:
		return int(v)
	return -1

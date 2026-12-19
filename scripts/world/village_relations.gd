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
##                "trips": whole (trips with this partner), "memories": [{"day": d, "kind": event key, "with": id}]}
## There is one partner at most: the shape itself rules out two marriages.
##
## Memories: an event is written once (the same kind, day and resident never twice). The milestones (confess,
## first_date, propose, wedding, the first trip) are kept; past MEMORY_CAP the oldest repeatable ones
## (anniversaries) go first, so a long marriage never pushes out how it began.

const Residents := preload("res://scripts/world/village_residents.gd")
const DATA_PATH := "res://data/relations.json"
const STAGES := ["", "dating", "engaged", "married"]
const STAGE_NAMES := {"": "친구", "dating": "연인", "engaged": "약혼", "married": "배우자"}
const MEMORY_CAP := 30
## Events written once per relationship; they are never pushed out by repeatable ones.
const MILESTONES := ["confess", "first_date", "propose", "wedding", "trip"]

static var _data: Dictionary = {}

static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return _data

static func empty() -> Dictionary:
	return {"partner": "", "stage": "", "since": -1, "married_day": -1, "dates": 0, "last_date": -1, "hobbies": {},
		"waits": {}, "trips": 0, "memories": []}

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
			if anniversary(rel, day) and not _remembered(rel, "anniversary", day, id):
				out.append({"action": "anniversary", "label": "기념일 보내기", "ok": true, "why": ""})
			out.append({"action": "step_back", "label": "친구로 돌아가기" if stage != "married" else "따로 지내기", "ok": true, "why": ""})
	return out

static func _date_need(d: Dictionary, facts: Dictionary) -> String:
	match str(d.needs):
		"garden": return "" if facts.get("garden", false) else "정원이 생기면"
		"night": return "" if facts.get("night", false) else "밤에"
		"stop": return "" if not (facts.get("stops", []) as Array).is_empty() else "외곽 거점을 다녀오면"
	return ""

static func _remembered(rel: Dictionary, kind: String, day: int, id: String) -> bool:
	for m: Dictionary in rel.memories:
		if m.kind == kind and int(m.day) == day and m.with == id:
			return true
	return false

## Does one choice. Returns {ok, rel (a new block), line, event ("" or the first event key), events (every event
## key in order: a first date that is also the first trip is both), why}. The input is not changed; a refused
## choice returns the block as it was.
static func act(rel: Dictionary, id: String, action: String, bond_days: int, day: int, facts: Dictionary) -> Dictionary:
	var next := rel.duplicate(true)
	var found: Dictionary = {}
	for o: Dictionary in options(rel, id, bond_days, day, facts):
		if o.action == action:
			found = o
	if found.is_empty() or not found.ok:
		return {"ok": false, "rel": next, "line": "", "event": "", "events": [], "why": str(found.get("why", "지금은 할 수 없어요"))}
	var lines: Dictionary = data().lines
	var events: Array = []
	var line := ""
	match action.get_slice(":", 0):
		"talk":
			return {"ok": true, "rel": next, "line": "", "event": "", "events": [], "why": ""}
		"confess":
			# Consent is the resident's: open, adult, a close friend, nobody else. Below that the option is not
			# offered at all, so the answer here is yes; a "not yet" comes from the rule below only.
			if Residents.bond_stage(bond_days) < 2:
				next.waits[id] = day + _rule("retry_after_days")
				return {"ok": true, "rel": next, "line": str(lines.confess_not_yet), "event": "", "events": [], "why": ""}
			next.partner = id
			next.stage = "dating"
			next.since = day
			next.dates = 0
			next.last_date = -1
			next.hobbies = {}
			next.trips = 0
			next.waits.erase(id)
			events.append("confess")
			line = str(lines.confess_yes)
		"date":
			if int(next.dates) == 0:
				events.append("first_date")
			if int(next.last_date) != day:
				next.dates = int(next.dates) + 1
				next.last_date = day
			if action == "date:trip":
				if int(next.get("trips", 0)) == 0:
					events.append("trip")
				next.trips = int(next.get("trips", 0)) + 1
			line = str(lines.date)
		"hobby":
			var hid := action.get_slice(":", 1)
			next.hobbies[hid] = int(next.hobbies.get(hid, 0)) + 1
			line = str(lines.hobby)
		"propose":
			next.stage = "engaged"
			next.since = day
			events.append("propose")
			line = str(lines.propose_yes)
		"wedding":
			next.stage = "married"
			next.since = day
			next.married_day = day
			events.append("wedding")
			line = str(lines.wedding)
		"anniversary":
			events.append("anniversary")
			line = str(lines.anniversary)
		"step_back":
			var keep: Dictionary = next.duplicate(true)
			next = empty()
			next.memories = keep.memories
			next.waits = keep.waits
			line = str(lines.step_back)
	for event: String in events:
		if not _remembered(next, event, day, id):
			(next.memories as Array).append({"day": day, "kind": event, "with": id})
	next.memories = _trim(next.memories)
	return {"ok": true, "rel": next, "line": line, "event": str(events[0]) if not events.is_empty() else "", "events": events, "why": ""}

## At most MEMORY_CAP memories, in the order given: the oldest repeatable ones go first, milestones only when
## nothing else is left to drop.
static func _trim(memories: Array) -> Array:
	var out := memories.duplicate(true)
	while out.size() > MEMORY_CAP:
		var drop := 0
		for i in out.size():
			if str(out[i].kind) not in MILESTONES:
				drop = i
				break
		out.remove_at(drop)
	return out

## The event's illustration or its fallback. The picture is looked up for this resident first
## (art/lab/relations/event-<event>-<resident>.png), then the shared one (event-<event>.png); with neither the card
## is the title and the line (picture ""). "source" says which: "resident", "shared" or "fallback".
## exists (tests) replaces the file check: a Callable taking the path, returning bool.
static func event_card(event: String, id: String, exists := Callable()) -> Dictionary:
	var title := str(data().events.get(event, event))
	var r := Residents.find(id)
	var card := {"event": event, "title": title, "with": str(r.get("name", id)), "picture": "", "source": "fallback"}
	for pair: Array in [[picture_path(event, id), "resident"], [picture_path(event, ""), "shared"]]:
		if (exists.call(str(pair[0])) if exists.is_valid() else ResourceLoader.exists(str(pair[0]))):
			card.picture = str(pair[0])
			card.source = str(pair[1])
			break
	return card

## Where an event picture goes: for one resident (id) or shared by all (id "").
static func picture_path(event: String, id: String) -> String:
	return "res://art/lab/relations/event-%s%s.png" % [event, ("-" + id) if not id.is_empty() else ""]

## Cleans a saved block. Anything unknown or out of range is dropped; an impossible combination (a partner
## nobody knows, a stage without a partner) becomes no relationship, keeping the memories that are valid.
## today (the game day, or -1 when unknown) also drops what lies ahead of it: a stage that began after today is
## no relationship, later memories and a later last date go, a wedding day after the stage began becomes that
## day, a wait longer than the retry rule is shortened. Memories come back in day order, without repeats.
static func clean(raw: Variant, today := -1) -> Dictionary:
	var out := empty()
	if not raw is Dictionary:
		return out
	var memories: Array = []
	if raw.get("memories") is Array:
		for m: Variant in raw.memories:
			if m is Dictionary and _day(m.get("day")) >= 0 and data().events.has(str(m.get("kind"))) and m.get("kind") != "note" \
					and not Residents.find(str(m.get("with"))).is_empty() and (today < 0 or _day(m.get("day")) <= today):
				var entry := {"day": _day(m.day), "kind": str(m.kind), "with": str(m.with)}
				if not memories.has(entry):
					memories.append(entry)
	memories.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.day) < int(b.day))
	out.memories = _trim(memories)
	if raw.get("waits") is Dictionary:
		for id: Variant in raw.waits:
			if id is String and not Residents.find(id).is_empty() and _day(raw.waits[id]) >= 0:
				var wait := _day(raw.waits[id])
				out.waits[id] = wait if today < 0 else mini(wait, today + _rule("retry_after_days"))
	var partner: Variant = raw.get("partner", "")
	var stage: Variant = raw.get("stage", "")
	if not partner is String or not stage is String or stage not in STAGES or partner == "" or stage == "" or not eligible(partner):
		return out
	var since := _day(raw.get("since"))
	if since < 0 or (today >= 0 and since > today):
		return out
	out.partner = partner
	out.stage = stage
	out.since = since
	if stage == "married":
		# The wedding began the married stage: it cannot come after it.
		var wed := _day(raw.get("married_day"))
		out.married_day = wed if wed >= 0 and wed <= since else since
	out.dates = maxi(0, _day(raw.get("dates")))
	out.trips = mini(maxi(0, _day(raw.get("trips"))), out.dates)
	var last := _day(raw.get("last_date"))
	out.last_date = last if last >= 0 and (today < 0 or last <= today) else -1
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

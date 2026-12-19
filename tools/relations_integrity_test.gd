extends SceneTree
## LIFE AND RELATIONS (candidate): events, memories, pictures and dates stay consistent over a long game.
## 1. events are written once: an anniversary once on its day, the first trip once per relationship (also when
##    the first date is the trip: both events), later trips none; a new relationship has a first trip again;
## 2. ten years of anniversaries never push out the milestones (confess, first date, first trip, proposal,
##    wedding); memories stay at most MEMORY_CAP, in day order;
## 3. event pictures: the resident's own picture first, then the shared one, then the title card;
## 4. dates in a save: nothing after today survives loading (stage, memories, last date), a wedding day after
##    the stage began becomes that day, a long wait is shortened, repeats go, trips never exceed dates;
## 5. the workshop: a first date that is the first trip shows both cards; the relationship survives a save
##    round trip byte for byte; an anniversary once a day through the game.
##   godot --headless --path . --script res://tools/relations_integrity_test.gd
## Prints "RELATIONS INTEGRITY PASS (<checks> checks)" and exits 0, or lists failures and exits 1.

const Workshop = preload("res://scripts/workshop.gd")
const Relations = preload("res://scripts/world/village_relations.gd")

var _failures := 0
var _checks := 0
var game: Node


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("RELATIONS INTEGRITY FAIL ", what)


func _fresh(source: Dictionary = {}) -> void:
	if is_instance_valid(game):
		game.queue_free()
	game = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game._restore(source)


func _kinds(rel: Dictionary, kind: String) -> int:
	return rel.memories.filter(func(m: Dictionary) -> bool: return m.kind == kind).size()


func _has_action(rel: Dictionary, id: String, day: int, action: String, facts: Dictionary) -> bool:
	for o: Dictionary in Relations.options(rel, id, 9, day, facts):
		if o.action == action and o.ok:
			return true
	return false


func _married(id: String, facts: Dictionary) -> Dictionary:
	var rel: Dictionary = Relations.act(Relations.empty(), id, "confess", 9, 10, facts).rel
	for day in [10, 11, 12]:
		rel = Relations.act(rel, id, "date:walk", 9, day, facts).rel
	rel = Relations.act(rel, id, "propose", 9, 13, facts).rel
	return Relations.act(rel, id, "wedding", 9, 14, facts).rel


func _run() -> void:
	var facts := {"garden": true, "night": true, "stops": ["frost"]}

	# 1. events written once
	var rel: Dictionary = Relations.act(Relations.empty(), "smith", "confess", 9, 10, facts).rel
	var first := Relations.act(rel, "smith", "date:trip", 9, 10, facts)
	_check(first.ok and first.events == ["first_date", "trip"] and first.event == "first_date", "a first date that is a trip is both events")
	rel = first.rel
	_check(_kinds(rel, "first_date") == 1 and _kinds(rel, "trip") == 1, "both are remembered")
	var again := Relations.act(rel, "smith", "date:trip", 9, 11, facts)
	_check(again.ok and again.events.is_empty() and _kinds(again.rel, "trip") == 1, "a later trip is no new event")
	_check(int(again.rel.trips) == 2, "trips are counted")
	var walk_first: Dictionary = Relations.act(Relations.act(Relations.empty(), "gardener", "confess", 9, 3, facts).rel, "gardener", "date:walk", 9, 3, facts).rel
	var later_trip := Relations.act(walk_first, "gardener", "date:trip", 9, 5, facts)
	_check(later_trip.events == ["trip"], "the first trip after other dates is its own event (its picture is not lost)")
	var back: Dictionary = Relations.act(again.rel, "smith", "step_back", 9, 12, facts).rel
	var renew: Dictionary = Relations.act(back, "smith", "confess", 9, 13, facts).rel
	_check(int(renew.trips) == 0, "a new relationship starts with no trips")
	_check(Relations.act(renew, "smith", "date:trip", 9, 14, facts).events == ["first_date", "trip"], "and has its own first trip")

	var married := _married("merchant", facts)
	_check(married.stage == "married" and int(married.married_day) == 14, "married on day 14")
	var anniv_day := 14 + 28
	_check(_has_action(married, "merchant", anniv_day, "anniversary", facts), "the anniversary is offered on its day")
	var once := Relations.act(married, "merchant", "anniversary", 9, anniv_day, facts)
	_check(once.ok and once.events == ["anniversary"], "the anniversary is kept")
	_check(not _has_action(once.rel, "merchant", anniv_day, "anniversary", facts), "not offered twice the same day")
	_check(not Relations.act(once.rel, "merchant", "anniversary", 9, anniv_day, facts).ok, "and refused when asked twice")
	_check(_kinds(once.rel, "anniversary") == 1, "remembered once")

	# 2. ten years of anniversaries and trips keep the beginning
	rel = Relations.act(married, "merchant", "date:trip", 9, 20, facts).rel
	for year in 130:
		var day := 14 + 28 * (year + 1)
		rel = Relations.act(rel, "merchant", "anniversary", 9, day, facts).rel
		rel = Relations.act(rel, "merchant", "date:trip", 9, day, facts).rel
	_check(rel.memories.size() == Relations.MEMORY_CAP, "memories stay at the cap")
	for kind: String in ["confess", "first_date", "propose", "wedding", "trip"]:
		_check(_kinds(rel, kind) == 1, "the %s is still remembered after ten years" % kind)
	_check(_kinds(rel, "anniversary") == Relations.MEMORY_CAP - 5, "the newest anniversaries fill the rest")
	var days: Array = rel.memories.map(func(m: Dictionary) -> int: return int(m.day))
	var sorted := days.duplicate()
	sorted.sort()
	_check(days == sorted, "memories stay in day order")
	_check(int(rel.memories[-1].day) == 14 + 28 * 130, "the last one is the newest anniversary")

	# 3. pictures: the resident's own, the shared one, the title card
	var own := func(path: String) -> bool: return path.ends_with("event-wedding-merchant.png") or path.ends_with("event-wedding.png")
	var shared := func(path: String) -> bool: return path.ends_with("event-wedding.png")
	var none := func(_path: String) -> bool: return false
	var c1 := Relations.event_card("wedding", "merchant", own)
	_check(c1.source == "resident" and str(c1.picture).ends_with("event-wedding-merchant.png"), "the resident's own picture first")
	var c2 := Relations.event_card("wedding", "smith", own)
	_check(c2.source == "shared" and str(c2.picture).ends_with("event-wedding.png"), "another resident gets the shared picture")
	var c3 := Relations.event_card("wedding", "smith", shared)
	_check(c3.source == "shared", "the shared picture when no own one exists")
	var c4 := Relations.event_card("wedding", "smith", none)
	_check(c4.source == "fallback" and c4.picture == "" and c4.title == "결혼식" and c4.with != "", "no picture: the title card")
	_check(Relations.event_card("trip", "gardener").source == "fallback", "no event picture is in the build yet: the fallback")
	_check(Relations.picture_path("trip", "gardener") == "res://art/lab/relations/event-trip-gardener.png", "per resident path")
	_check(Relations.picture_path("trip", "") == "res://art/lab/relations/event-trip.png", "shared path")

	# 4. dates in a save
	var future := {"partner": "smith", "stage": "dating", "since": 50, "memories": [{"day": 50, "kind": "confess", "with": "smith"}]}
	var cleaned := Relations.clean(future, 20)
	_check(cleaned.partner == "" and cleaned.memories.is_empty(), "a stage and memories after today are dropped")
	_check(Relations.clean(future).partner == "smith", "with the day unknown nothing is dropped for its date")
	var odd := {"partner": "smith", "stage": "married", "since": 8, "married_day": 12, "last_date": 30, "dates": 2, "trips": 9,
		"waits": {"gardener": 500}, "memories": [
			{"day": 9, "kind": "wedding", "with": "smith"}, {"day": 2, "kind": "confess", "with": "smith"},
			{"day": 2, "kind": "confess", "with": "smith"}, {"day": 25, "kind": "anniversary", "with": "smith"}]}
	cleaned = Relations.clean(odd, 20)
	_check(cleaned.stage == "married" and int(cleaned.married_day) == 8, "a wedding day after the stage began becomes that day")
	_check(int(cleaned.last_date) == -1, "a last date after today is dropped")
	_check(int(cleaned.trips) == 2, "trips never exceed dates")
	_check(int(cleaned.waits.gardener) == 20 + 1, "a long wait is shortened to the retry rule")
	_check(cleaned.memories.map(func(m: Dictionary) -> int: return int(m.day)) == [2, 9], "repeats and future memories go, day order")
	_check(Relations.clean(Relations.clean(odd, 20), 20) == Relations.clean(odd, 20), "cleaning twice changes nothing")

	# 5. the workshop
	_fresh()
	game.state.active_seconds = 900 * 6 + 116
	game.state["residents"] = {"gardener": {"days": 5, "last_day": 5}}
	var here: Array = game.relation_options("gardener")
	if not here.is_empty():
		_check(game.relation_act("gardener", "confess").ok, "confess in the game")
		game.state["village_life"] = {"stops": {"frost": true}}
		var done: Dictionary = game.relation_act("gardener", "date:trip")
		_check(done.ok and done.cards.size() == 2 and done.cards[1].title == "함께한 여행", "the game shows both cards")
		_check(done.cards[0].source == "fallback" and done.card == done.cards[0], "fallback cards; card is the first")
		var saved: String = game.export_save()
		_fresh(JSON.parse_string(saved).state)
		_check(JSON.stringify(game.relations()) == JSON.stringify(Relations.clean(JSON.parse_string(saved).state.relations, 6)), "the block survives a round trip")
		_check(int(game.relations().trips) == 1 and _kinds(game.relations(), "trip") == 1, "the first trip survives")
	else:
		_check(false, "the gardener is in the village at 9:06 on day 6")
	var wed_state: Dictionary = JSON.parse_string(game.export_save()).state
	wed_state["relations"] = married
	wed_state["active_seconds"] = 900 * anniv_day + 300
	_fresh(wed_state)
	var present: Array = game.relation_options("merchant")
	if present.is_empty():
		# the merchant keeps their own routine: find an hour they are here on the anniversary
		for hour in range(0, 900, 30):
			game.state.active_seconds = 900 * anniv_day + hour
			if not game.relation_options("merchant").is_empty():
				break
	var a1: Dictionary = game.relation_act("merchant", "anniversary")
	var a2: Dictionary = game.relation_act("merchant", "anniversary")
	_check(a1.ok and not a2.ok, "an anniversary once a day in the game")
	_check(_kinds(game.relations(), "anniversary") == 1, "and once in the save")

	if _failures == 0:
		print("RELATIONS INTEGRITY PASS (%d checks)" % _checks)
	quit(0 if _failures == 0 else 1)

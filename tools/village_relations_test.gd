extends SceneTree
## LIFE AND RELATIONS (candidate): the relationship path with a resident, isolated, no save written.
## 1. rules: closed or not-yet-close residents offer only talk; consent; dating -> engaged -> married in order,
##    each after its days and dates; one partner at most (no second marriage, no second partner); stepping back
##    from any stage keeps memories and bond days; nothing falls by itself, however many days pass;
## 2. dates, hobbies, trips and anniversaries are optional and never required;
## 3. saves: a game that never chose anything saves no new key (saveVersion 1 bytes unchanged); a relationship
##    survives a save round trip; impossible or broken blocks load as no relationship, keeping valid memories;
## 4. the workshop: only a resident who is here can be chosen; the event card falls back to a title card.
##   godot --headless --path . --script res://tools/village_relations_test.gd
## Prints "VILLAGE RELATIONS PASS (<checks> checks)" and exits 0, or lists failures and exits 1.

const Workshop = preload("res://scripts/workshop.gd")
const Relations = preload("res://scripts/world/village_relations.gd")
const Residents = preload("res://scripts/world/village_residents.gd")

var _failures := 0
var _checks := 0
var game: Node


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("VILLAGE RELATIONS FAIL ", what)


func _fresh(source: Dictionary = {}) -> void:
	if is_instance_valid(game):
		game.queue_free()
	game = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game._restore(source)


func _actions(opts: Array) -> Dictionary:
	var out := {}
	for o: Dictionary in opts:
		out[o.action] = o
	return out


func _run() -> void:
	var facts := {"garden": true, "night": false, "stops": []}
	var rel := Relations.empty()

	# 1. rules
	_check(_actions(Relations.options(rel, "scientist", 20, 10, facts)).keys() == ["talk"], "a closed resident offers only talk")
	_check(_actions(Relations.options(rel, "nobody", 20, 10, facts)).keys() == ["talk"], "an unknown id offers only talk")
	var early := _actions(Relations.options(rel, "merchant", 2, 10, facts))
	_check(early.has("confess") and not early.confess.ok and str(early.confess.why).contains("2/5"), "not close yet: the reason is shown")
	_check(not Relations.act(rel, "merchant", "confess", 2, 10, facts).ok, "not close yet: refused, nothing changes")
	_check(not Relations.act(rel, "merchant", "propose", 9, 10, facts).ok, "no proposal before dating")
	var r := Relations.act(rel, "merchant", "confess", 5, 10, facts)
	_check(r.ok and r.rel.partner == "merchant" and r.rel.stage == "dating" and r.event == "confess", "a close friend says yes")
	_check(rel.partner == "" and rel.stage == "", "act never changes its input")
	rel = r.rel
	var other := _actions(Relations.options(rel, "gardener", 9, 10, facts))
	_check(not other.confess.ok and not Relations.act(rel, "gardener", "confess", 9, 10, facts).ok, "no second partner")
	var not_yet := _actions(Relations.options(rel, "merchant", 5, 10, facts))
	_check(not not_yet.propose.ok, "no proposal on the first day")
	for day in [10, 10, 11]:
		rel = Relations.act(rel, "merchant", "date:walk", 5, day, facts).rel
	_check(int(rel.dates) == 2, "a date counts once a day")
	_check(rel.memories.filter(func(m: Dictionary) -> bool: return m.kind == "first_date").size() == 1, "the first date is remembered once")
	rel = Relations.act(rel, "merchant", "date:picnic", 5, 12, facts).rel
	_check(not Relations.act(rel, "merchant", "date:stars", 5, 12, facts).ok, "stargazing waits for the night")
	_check(not Relations.act(rel, "merchant", "date:trip", 5, 12, facts).ok, "a trip waits for a visited stop")
	var trip := Relations.act(rel, "merchant", "date:trip", 5, 12, {"garden": true, "night": true, "stops": ["frost"]})
	_check(trip.ok and trip.event == "trip", "a trip once a stop is visited")
	rel = Relations.act(rel, "merchant", "hobby:garden", 5, 12, facts).rel
	_check(int(rel.hobbies.garden) == 1, "a shared hobby is counted")
	r = Relations.act(rel, "merchant", "propose", 5, 13, facts)
	_check(r.ok and r.rel.stage == "engaged", "proposal after three days and three dates")
	rel = r.rel
	_check(not Relations.act(rel, "merchant", "wedding", 5, 13, facts).ok, "the wedding is another day")
	r = Relations.act(rel, "merchant", "wedding", 5, 14, facts)
	_check(r.ok and r.rel.stage == "married" and int(r.rel.married_day) == 14 and Relations.spouse(r.rel) == "merchant", "married")
	rel = r.rel
	_check(not Relations.act(rel, "smith", "confess", 9, 15, facts).ok, "no second marriage or partner")
	_check(not Relations.act(rel, "merchant", "wedding", 5, 15, facts).ok, "no second wedding")
	_check(not _actions(Relations.options(rel, "merchant", 5, 15, facts)).has("anniversary"), "no anniversary the next day")
	_check(_actions(Relations.options(rel, "merchant", 5, 14 + 28, facts)).has("anniversary"), "an anniversary after 28 days")
	var idle := _actions(Relations.options(rel, "merchant", 5, 14 + 1000 + 3, facts))
	_check(idle.has("step_back") and Relations.spouse(rel) == "merchant", "nothing falls after a thousand idle days")
	var memories: int = rel.memories.size()
	r = Relations.act(rel, "merchant", "step_back", 5, 16, facts)
	_check(r.ok and r.rel.partner == "" and r.rel.stage == "" and r.rel.memories.size() == memories, "stepping back keeps the memories")
	var again := _actions(Relations.options(r.rel, "merchant", 5, 16, facts))
	_check(again.confess.ok, "and leaves the door open, with no wait")
	for stage: String in ["dating", "engaged"]:
		var block := Relations.empty()
		block.partner = "smith"
		block.stage = stage
		block.since = 3
		_check(Relations.act(block, "smith", "step_back", 5, 9, facts).rel.stage == "", "step back from " + stage)

	# every resident keeps a spot of their own around every place (the merchant and moss_crafter shared one)
	var spot := func(id: String) -> Vector2: return Residents._anchor("plaza", {"plaza": Vector2.ZERO}, Residents.find(id))
	var people: Array = Residents.roster()
	for i in people.size():
		for j in range(i + 1, people.size()):
			_check(spot.call(people[i].id).distance_to(spot.call(people[j].id)) > 0.25, "%s does not stand on %s" % [people[i].id, people[j].id])

	# 3. saves
	_fresh()
	var plain: Dictionary = JSON.parse_string(game.export_save())
	_check(not plain.state.has("relations"), "a game that chose nothing saves no relations key")
	_check(int(plain.get("saveVersion", plain.get("version", 1))) == 1 or not plain.has("saveVersion"), "saveVersion stays 1")
	var before: String = game.export_save()
	_fresh(plain.state)
	var after: String = game.export_save()
	_check(JSON.parse_string(before).state == JSON.parse_string(after).state, "an old save loads unchanged")
	game.state.active_seconds = 900 * 2 + 300
	for d in 5:
		game.state.active_seconds = 900 * (2 + d) + 300
		game.talk_resident("gardener")
	var opts := _actions(game.relation_options("gardener"))
	_check(opts.has("confess") and opts.confess.ok, "five talking days open the choice in the game")
	var done: Dictionary = game.relation_act("gardener", "confess")
	_check(done.ok and str(done.line).begins_with("솔") and done.event == "confess", "the game answers with the resident's line")
	_check(done.card.title == "고백" and done.card.picture == "", "no picture yet: the title card stands in")
	_check(game.relation_act("gardener", "talk").ok, "talk still works")
	var saved: Dictionary = JSON.parse_string(game.export_save())
	_fresh(saved.state)
	_check(game.relations().partner == "gardener" and game.relations().stage == "dating", "a relationship survives a save round trip")
	_check(game.relation_options("scientist").is_empty(), "a resident not here cannot be chosen")
	for broken: Variant in ["x", 3, [], {"partner": "nobody", "stage": "married", "since": 1},
			{"partner": "scientist", "stage": "dating", "since": 1}, {"partner": "smith", "stage": "wed", "since": 1},
			{"partner": "smith", "stage": "dating", "since": -4}, {"partner": "", "stage": "married", "since": 2}]:
		var bad: Dictionary = saved.state.duplicate(true)
		bad["relations"] = broken
		_fresh(bad)
		_check(game.relations().partner == "" and game.relations().stage == "", "broken block loads as none: " + JSON.stringify(broken))
	var mixed: Dictionary = saved.state.duplicate(true)
	var many: Array = []
	for i in 40:
		many.append({"day": i, "kind": "first_date", "with": "smith"})
	many.append({"day": 1, "kind": "unknown", "with": "smith"})
	many.append({"day": -1, "kind": "confess", "with": "smith"})
	mixed["relations"] = {"partner": "smith", "stage": "married", "since": 4, "married_day": 4, "memories": many, "waits": {"smith": 2, "x": 1}}
	mixed["active_seconds"] = 900 * 60
	_fresh(mixed)
	var clean: Dictionary = game.relations()
	_check(clean.stage == "married" and clean.memories.size() == Relations.MEMORY_CAP and clean.waits.keys() == ["smith"], "bad entries dropped, the rest kept")
	_check(game.house_partner() == "smith", "the spouse lives in the house")

	if _failures == 0:
		print("VILLAGE RELATIONS PASS (%d checks)" % _checks)
	quit(0 if _failures == 0 else 1)

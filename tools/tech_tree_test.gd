extends SceneTree
## The technology tree trial (data/tech_tree.json, scripts/tech_tree.gd):
## 1. the data is sound: known fields, stages, regions, conditions and items; no loops; every study unlocks one
##    variant and no variant is given twice; existing research keeps its own requirements;
## 2. every field can be finished in the normal world, without the large-world preview;
## 3. a new game: existing research shows as before, large-world nodes and later nodes are not found yet;
## 4. learning by doing stays learned after the stock is sold, and loading again changes nothing;
## 5. a study: hidden, then blocked, then bought once (a refused buy takes nothing), and its variant crafts;
## 6. existing research costs and rules are unchanged, and a save without any tree memory loads as before;
## 7. the 연구 tab never shows the name of a node not found yet, at 960x540 and 568x320.
##   godot --headless --path . --script res://tools/tech_tree_test.gd
## Prints "TECH TREE PASS (<checks> checks)" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const TechTree = preload("res://scripts/tech_tree.gd")
const Hud = preload("res://scripts/workshop_hud.gd")
const World = preload("res://scripts/world/world_state.gd")

var _failures := 0
var _checks := 0
var game: Node


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("TECH TREE FAIL ", what)


func _status(id: String) -> int:
	for entry: Dictionary in game.tech_rows():
		if entry.id == id:
			return entry.status
	return -1


func _run() -> void:
	game = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game._restore({})

	# 1. The data.
	var problems := TechTree.problems(game._tables.recipes, game._tables.research, game.PREVIEW_STUDIES, game._tables.resources)
	_check(problems.is_empty(), "the data is sound: %s" % [problems])

	# 2. Every field ends in the normal world: with every normal-world fact true, each field's last stage is learned.
	var everything := {"items": {}, "research": {}, "sites": {}, "story": {}, "expedition": {}, "village": {},
		"stops": {}, "lodge": false, "tunnel": true, "vein": true, "large": false,
		"life": {"herbs": true, "fish": true, "meal": true, "vigor": true}}
	for row: Dictionary in game.data.recipes + game.data.resources:
		everything.items[row.key] = true
	for row: Dictionary in TechTree.tree().nodes:
		if row.kind != "practice":
			everything.research[row.id] = not game.PREVIEW_STUDIES.has(row.id)
	for key: String in game._tables.sites:
		everything.sites[key] = true
	for key: String in World.Story.NOTES:
		everything.story[key] = true
	for key: String in World.Expeditions.NOTES:
		everything.expedition[key] = true
	for key: String in game.data.village.FACILITIES:
		everything.village[key] = true
	var rows := TechTree.evaluate(everything, {})
	for field: String in TechTree.tree().fields:
		_check(rows.any(func(e: Dictionary) -> bool: return e.row.field == field and e.status == TechTree.LEARNED and not e.row.get("discover", []).has("large")),
			"%s has nodes learned in the normal world" % field)
	for entry: Dictionary in rows:
		var large_only: bool = entry.row.get("discover", []).has("large") or str(entry.row.get("learn", [])).contains("stop:") \
			or str(entry.row.get("learn", [])).contains("lodge")
		if not large_only:
			_check(entry.status == TechTree.LEARNED, "%s is reachable in the normal world" % entry.id)

	# 3. A new game.
	_check(_status("workshopBuild") == TechTree.OPEN and _status("tunnelWork") == TechTree.OPEN, "existing research is shown and open")
	_check(_status("geologicalSurvey") == TechTree.BLOCKED, "a research needing another is blocked, as before")
	_check(_status("previewDynamo") == TechTree.HIDDEN and _status("canyonFreight") == TechTree.HIDDEN, "large-world nodes are not found")
	_check(_status("manaFuel") == TechTree.HIDDEN and _status("veinClaim") == TechTree.OPEN, "later nodes are hidden, first ones known")

	# 4. Learning by doing.
	game.state.gold = 1000000.0
	game.state.first_ticket = true
	game.secure_vein("mine_start_iron")
	_check(_status("veinClaim") == TechTree.LEARNED, "securing a vein teaches 광맥 확보")
	game.state.inventory["iron"] = 50.0
	game.state.inventory["coal"] = 50.0
	game.craft("steel")
	_check(_status("steelSmelting") == TechTree.LEARNED, "the first steel teaches 강철 제련")
	game.sell("steel")
	_check(float(game.state.inventory.get("steel", 0)) == 0.0 and _status("steelSmelting") == TechTree.LEARNED, "selling all steel keeps it learned")
	var text: String = game.export_save()
	for i in 3:
		_check(game.import_save(game.export_save()), "loads again")
	_check(game.export_save() == text, "loading again changes nothing")
	_check(_status("steelSmelting") == TechTree.LEARNED, "still learned after loading")

	# 5. A study.
	_check(not game.unlock("manaFuel"), "a study not found yet cannot be bought")
	game._add("mana", 100.0)
	game._record_tech()
	_check(_status("manaFuel") == TechTree.OPEN, "holding mana finds 마정 연탄: %d" % _status("manaFuel"))
	_check(_status("manaFluxSmelting") == TechTree.HIDDEN, "마정 제련 needs an alloy first")
	var before := JSON.stringify([game.state.gold, game.state.inventory])
	_check(not game.unlock("manaFuel") and JSON.stringify([game.state.gold, game.state.inventory]) == before, "a buy without the bricks takes nothing")
	game._add("coalBrick", 2.0)
	var gold: float = game.state.gold
	_check(game.unlock("manaFuel"), "마정 연탄 is bought")
	_check(game.state.gold == gold - 1500.0 and float(game.state.inventory.coalBrick) == 0.0, "its cost is paid once")
	_check(not game.unlock("manaFuel") and game.state.gold == gold - 1500.0, "not twice")
	var bricks := float(game.state.inventory.get("coalBrick", 0))
	var mana := float(game.state.inventory.mana)
	_check(game.craft_variant("manaBrick"), "the variant crafts")
	_check(float(game.state.inventory.coalBrick) == bricks + 1.0 and float(game.state.inventory.mana) == mana - 3.0, "3 마정석 → 1 석탄 벽돌")
	_check(not game.craft_variant("manaFluxSteel"), "a variant not learned does not craft")
	game._add("alloy", 1.0)
	_check(game.unlock("manaFluxSmelting") == false, "마정 제련 is blocked until an alloy has been made (it is held, not made)")
	game._add("steel", 4.0)
	game.craft("alloy")
	game._record_tech()
	_check(_status("alloyWork") == TechTree.LEARNED, "making an alloy teaches 마법 합금")

	# 6. Existing research and an old save.
	var cost: Dictionary = game._research_cost(game._tables.research.workshopBuild)
	_check(int(cost.gold) == 1000 and cost.products == {"steel": 5.0}, "제작소 건설 still costs 1000 G and 5 강철")
	var old: Dictionary = JSON.parse_string(game.export_save())
	old.state.erase("tech_seen")
	old.state.erase("tech_items")
	old.state.completed_research = {"workshopBuild": true, "tunnelWork": true}
	_check(game.import_save(JSON.stringify(old)), "a save without tree memory loads")
	_check(_status("workshopBuild") == TechTree.LEARNED and _status("geologicalSurvey") == TechTree.OPEN, "its research is learned and what follows is open")
	_check(game.state.completed_research.size() == 2, "nothing is added to its research")
	_check(not JSON.parse_string(game.export_save()).state.has("tech_items"), "loading it adds no tree memory to the save")
	game._tick()
	_check(not JSON.parse_string(game.export_save()).state.has("tech_items"), "nor does time passing while nothing runs out")

	# 7. The 연구 tab.
	game._restore({})
	var hud: CanvasLayer = Hud.new()
	root.add_child(hud)
	hud.setup(game)
	for size: Vector2i in [Vector2i(960, 540), Vector2i(568, 320)]:
		root.size = size
		hud.open_tab("research")
		hud._refresh(true)
		await process_frame
		var texts := _texts(hud._rows)
		_check(texts.any(func(t: String) -> bool: return t.contains("제작소 건설")), "%s: research is listed" % size)
		_check(texts.any(func(t: String) -> bool: return t.begins_with("미발견 ")), "%s: nodes not found are counted, not named" % size)
		for row: Dictionary in TechTree.tree().nodes:
			if _status(row.id) == TechTree.HIDDEN and row.has("name"):
				_check(not texts.any(func(t: String) -> bool: return t.ends_with("단계 · " + row.name) or (t.begins_with("습득: ") and t.contains(row.name))), "%s: %s stays hidden" % [size, row.name])
	print("TECH TREE PASS (%d checks)" % _checks if _failures == 0 else "TECH TREE FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)



func _texts(node: Node) -> Array:
	var out: Array = []
	if node is Label or node is Button:
		out.append(node.text)
	for child in node.get_children():
		out.append_array(_texts(child))
	return out

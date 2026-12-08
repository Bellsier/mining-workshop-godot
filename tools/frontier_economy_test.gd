extends SceneTree
## New frontier ores in the large-world preview: approved prices, mining into the shared stock, sale.
##   godot --headless --path . --script res://tools/frontier_economy_test.gd -- --world-1024
## 1. The 29 values in frontier_ores.gd equal the approved table in BLUEPRINT_V3 B.2.1, and the four
##    names shared with existing resources map to resource IDs the catalogue has.
## 2. A vein is secured once; a second secure does nothing.
## 3. A secured new-ore vein fills the shared stock on the game tick, and the stock survives export/import.
## 4. sell_ore sells whole units at the base value, keeps fractions, never goes negative and refuses
##    the existing resources and an empty stock.
## Prints "FRONTIER ECONOMY PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const Ores = preload("res://scripts/world/frontier_ores.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_values_match_blueprint()
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	if game.world.seeded.get("size") != 1024:
		printerr("Start with -- --world-1024")
		quit(1)
		return
	_existing_ids(game)
	_secure_and_produce(game)
	_sale(game)
	game.queue_free()
	if _failures.is_empty():
		print("FRONTIER ECONOMY PASS")
		quit(0)
	else:
		print("FRONTIER ECONOMY FAIL %d" % _failures.size())
		quit(1)


func _values_match_blueprint() -> void:
	var text := FileAccess.get_file_as_string("res://docs/BLUEPRINT_V3.md")
	var start := text.find("#### B.2.1")
	_check(start >= 0, "BLUEPRINT_V3 has the B.2.1 table")
	if start < 0:
		return
	var table := {}
	for line: String in text.substr(start).split("\n").slice(1):
		if line.begins_with("#"):
			break
		var cells := line.strip_edges().split("|", false)
		if cells.size() == 2 and cells[1].strip_edges().is_valid_int():
			table[cells[0].strip_edges()] = int(cells[1].strip_edges())
	_check(table.size() == 29, "the approved table lists 29 ores (got %d)" % table.size())
	_check(table == Ores.VALUES, "frontier_ores.gd VALUES equal the approved B.2.1 prices")


func _existing_ids(game: Node) -> void:
	for ore: String in Ores.EXISTING:
		_check(game._tables.resources.has(Ores.EXISTING[ore]), "%s maps to an existing resource" % ore)
		_check(game.ore_sale_value(ore) == 0, "%s keeps its existing sale route" % ore)


func _new_ore_vein(game: Node) -> Dictionary:
	game.world.ensure_area(Rect2(68, 66, 16, 16))
	for vein: Dictionary in game.world.mines:
		if Ores.is_new_ore(str(vein.resource)) and vein.get("developmentState") == "unsecured":
			return vein
	return {}


func _secure_and_produce(game: Node) -> void:
	var vein := _new_ore_vein(game)
	_check(not vein.is_empty(), "the preview world has an unsecured new-ore vein")
	if vein.is_empty():
		return
	game.world.discover(str(vein.id))
	var id := str(vein.resource)
	var gold_before: float = game.state.gold
	_check(game.secure_vein(str(vein.id)), "a found new-ore vein can be secured")
	_check(not game.secure_vein(str(vein.id)), "securing the same vein again does nothing")
	_check(game.state.gold == gold_before, "securing charges nothing twice")
	var before := float(game.state.inventory.get(id, 0))
	for i in 10:
		game._tick()
	var after := float(game.state.inventory.get(id, 0))
	_check(after > before, "the secured vein fills the shared stock (%s -> %s)" % [before, after])
	var copy: Node = Workshop.new()
	copy.persistence_enabled = false
	root.add_child(copy)
	copy.set_process(false)
	_check(copy.import_save(game.export_save()), "the preview save imports")
	_check(is_equal_approx(float(copy.state.inventory.get(id, 0)), after), "the new ore stock survives export/import")
	copy.queue_free()


func _sale(game: Node) -> void:
	var ore := "은"
	var id := Ores.inventory_id(ore)
	_check(game.ore_sale_value(ore) == 45, "silver sells at its approved 45 G")
	game.state.inventory[id] = 0.0
	_check(not game.sell_ore(ore), "an empty stock sells nothing")
	game.state.inventory[id] = 2.5
	var gold: float = game.state.gold
	_check(game.sell_ore(ore), "two and a half silver sells")
	_check(is_equal_approx(float(game.state.gold), gold + 90.0), "two whole units pay 90 G (got %s)" % (game.state.gold - gold))
	_check(is_equal_approx(float(game.state.inventory[id]), 0.5), "the half unit stays in stock")
	_check(not game.sell_ore(ore) and float(game.state.inventory[id]) >= 0.0, "a fraction alone sells nothing and stays non-negative")
	_check(not game.sell_ore("철"), "iron keeps its existing route")
	_check(not game.sell_ore("없는 광석"), "an unknown name sells nothing")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("FRONTIER ECONOMY FAIL ", what)

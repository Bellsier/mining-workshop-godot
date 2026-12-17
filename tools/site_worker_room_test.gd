extends SceneTree
## Room for workers from opened areas (director decision 2026-12-17, plan C): an area opened with "탐사" gives
## the same +CAP_PER_BASE_LEVEL as one opened with "확장"; the base level and everything else stay as they were.
## Room is worked out from the areas open, never stored, so old saves get exactly what they lacked, nothing is
## paid twice, and loading, saving and importing again changes nothing.
##   godot --headless --path . --script res://tools/site_worker_room_test.gd
## Prints "SITE WORKER ROOM PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")

var _failures := 0
var game: Node
var base := 0
var step := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("SITE WORKER ROOM FAIL ", what)


func _rich() -> Dictionary:
	var inventory := {}
	for row: Dictionary in game.data.resources + game.data.recipes:
		inventory[row.key] = 1000.0
	return {"gold": 10000000.0, "inventory": inventory, "first_ticket": true}


## Opens the areas in order, each with "확장" (true) or "탐사" (false).
func _open(ways: Array) -> void:
	for expand: bool in ways:
		var site: Dictionary = game.next_expansion_site()
		_check(game.expand_base() if expand else game.open_site(str(site.key)), "%s opens %s" % ["확장" if expand else "탐사", site.key])


func _run() -> void:
	game = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	base = int(game.data.balance.worker.CAP_BASE)
	step = int(game.data.balance.worker.CAP_PER_BASE_LEVEL)
	for ways: Array in [[], [true], [false], [true, false], [false, true], [false, false, false], [true, true, true], [true, false, true]]:
		game._restore(_rich())
		_open(ways)
		var name := str(ways)
		var level := 1 + ways.count(true)
		_check(game.world.base_level == level, name + ": the base level counts only 확장")
		_check(game.worker_cap() == base + step * ways.size(), name + ": room %d" % game.worker_cap())
		# The same save, loaded, saved and imported again and again.
		var gold: float = game.state.gold
		var text: String = game.export_save()
		for i in 3:
			_check(game.import_save(game.export_save()), name + ": loads again")
		_check(game.export_save() == text, name + ": loading again changes nothing in the save")
		_check(game.worker_cap() == base + step * ways.size() and game.state.gold == gold, name + ": nothing given twice")

	# An old save that opened two areas with 탐사 only: the room it lacked comes back, its workers stay.
	game._restore(_rich())
	_open([false, false])
	while game.state.characters.size() < game.worker_cap():
		if not game.hire("gold"):
			break
	var old: Dictionary = JSON.parse_string(game.export_save())
	_check(old.state.characters.size() == base + 2 * step, "the old save holds a full crew")
	_check(game.import_save(JSON.stringify(old)), "the old save loads")
	_check(game.state.characters.size() == base + 2 * step and game.worker_cap() == base + 2 * step, "workers kept and room for them")

	# A save whose base level is higher than its areas (an odd or older one) never loses room.
	old.state.world.base.level = 4
	_check(game.import_save(JSON.stringify(old)), "a higher level loads")
	_check(game.worker_cap() == base + 3 * step, "a higher level still counts: %d" % game.worker_cap())

	# A refused 탐사 gives nothing.
	game._restore({"first_ticket": true})
	var before: int = game.worker_cap()
	_check(not game.open_site("manaVein") and game.worker_cap() == before, "a 탐사 that cannot be paid adds no room")
	_check(not game.open_site("abandonedMine") and game.worker_cap() == before, "the first area is not counted again")

	# Names that are not areas never count.
	var odd: Dictionary = JSON.parse_string(game.export_save())
	odd.state["unlocked_sites"] = {"abandonedMine": true, "someday": true, "manaVein": false}
	_check(game.import_save(JSON.stringify(odd)) and game.worker_cap() == base, "unknown or closed areas add nothing: %d" % game.worker_cap())
	print("SITE WORKER ROOM PASS" if _failures == 0 else "SITE WORKER ROOM FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)

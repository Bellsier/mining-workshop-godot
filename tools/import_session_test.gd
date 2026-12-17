extends SceneTree
## What belongs to the running session, not to the save, around an import:
## - an import whose write fails leaves the residents' memory as it was, so the next reply does not write the
##   other save's memory into this one;
## - a decoration carried in the garden is put down by a load: the new save has nothing in hand.
##   MINING_QA_ISOLATED=1 XDG_DATA_HOME=<empty temp dir> godot --headless --path . --script res://tools/import_session_test.gd
## Prints "IMPORT SESSION PASS" and exits 0, or lists the failures and exits 1.

const Workshop = preload("res://scripts/workshop.gd")

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("IMPORT SESSION FAIL ", what)


func _talk(game: Node, id: String) -> void:
	var replies: Array = []
	game.npc_talk.request(game.npc_request("ui", id, "greet", "호숫가"), func(r: Dictionary) -> void: replies.append(r))
	_check(replies.size() == 1, id + " is answered")


func _run() -> void:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game._restore({})
	var mine := {"v": 1, "npcs": {"someone": {"note": "mine"}}}
	var other := {"v": 1, "npcs": {"someone": {"note": "other"}}}
	game.state["crown_chime"] = mine.duplicate(true)
	game.npc_provider.import_state(game.state.crown_chime)
	var kept: Variant = game.npc_provider.export_state()
	_check(JSON.stringify(kept).contains("mine"), "the memory block is read")
	var foreign: Dictionary = JSON.parse_string(game.export_save()).state
	foreign["crown_chime"] = other
	var candidate: Dictionary = game._prepare_replacement(foreign)
	# The write of the candidate failed: the old game goes on.
	_check(not candidate.is_empty() and game.state.crown_chime == mine, "the running save keeps its own block")
	_check(game.npc_provider.export_state() == kept, "the residents still remember this save, not the refused one: %s" % JSON.stringify(game.npc_provider.export_state()).left(200))

	# A reply that arrived but was not written to the save yet is kept through the refused import too.
	game.npc_provider.import_state({"v": 1, "npcs": {"someone": {"note": "newer"}}})
	game.npc_talk.needs_export = true
	game._prepare_replacement(foreign)
	game._record_npc()
	_check(JSON.stringify(game.state.crown_chime).contains("newer"), "a reply waiting to be saved survives a refused import")

	game.garden_ui.carry = 3
	_check(game.import_save(game.export_save()), "a save loads")
	_check(int(game.garden_ui.carry) == -1, "nothing is in hand after a load")
	game.garden_ui.carry = 3
	game._prepare_replacement(foreign)
	_check(int(game.garden_ui.carry) == 3, "a refused import leaves what is in hand")
	print("IMPORT SESSION PASS" if _failures == 0 else "IMPORT SESSION FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)

extends SceneTree
## A save conflict (another tab saved first) keeps both copies: the stored save is never overwritten, and
## "load latest" stays disabled until this tab's progress has been exported.
##   godot --headless --path . --script res://tools/save_conflict_test.gd
## Prints "SAVE CONFLICT PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game.state.gold = 1234.0

	game._enter_choice("conflict")
	var notice: Dictionary = game.save_notice()
	_check(notice.status == "conflict" and notice.modal, "conflict is a modal choice")
	_check(_enabled(notice, "export_current"), "exporting this tab is offered at once")
	_check(not _enabled(notice, "retry"), "loading the latest save is locked before export")

	var text := str(game.save_action("export_current"))
	_check(text.contains("1234"), "the export holds this tab's progress")
	notice = game.save_notice()
	_check(_enabled(notice, "retry"), "loading the latest save unlocks after export")

	# A second conflict in the same choice keeps the export; a fresh conflict asks again.
	game._enter_choice("conflict")
	_check(_enabled(game.save_notice(), "retry"), "a repeated conflict keeps the export")
	game._set_save_status("saved")
	game._enter_choice("conflict")
	_check(not _enabled(game.save_notice(), "retry"), "a new conflict needs a new export")

	game.queue_free()
	if _failures.is_empty():
		print("SAVE CONFLICT PASS")
		quit(0)
	else:
		print("SAVE CONFLICT FAIL %d" % _failures.size())
		quit(1)


func _enabled(notice: Dictionary, id: String) -> bool:
	for action: Dictionary in notice.actions:
		if action.id == id:
			return bool(action.enabled)
	return false


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("SAVE CONFLICT FAIL ", what)

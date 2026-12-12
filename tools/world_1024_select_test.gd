extends SceneTree
## The development 1024 world opens from the game into its own save, in a throwaway user folder:
##   MINING_QA_ISOLATED=1 XDG_DATA_HOME=<empty temp dir> godot --headless --path . --script res://tools/world_1024_select_test.gd
## Checks that the default start stays the main world, that opening the 1024 world never changes the main
## save's bytes (and the way back never changes the 1024 save), that each world continues where it was
## left, and that nothing switches while the save is blocked or still being written (a finished "basic"
## save switches).
## Prints "WORLD 1024 SELECT PASS" and exits 0, or lists the failures and exits 1.

const Workshop = preload("res://scripts/workshop.gd")
const Save = preload("res://scripts/workshop_save.gd")

var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("WORLD 1024 SELECT FAIL ", what)

func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""

func _run() -> void:
	var isolated := OS.get_environment("XDG_DATA_HOME")
	if OS.get_environment("MINING_QA_ISOLATED") != "1" or isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		printerr("Requires a dedicated XDG_DATA_HOME and MINING_QA_ISOLATED=1; no files touched")
		quit(1)
		return
	if not DirAccess.get_files_at("user://").is_empty():
		printerr("Refusing to run in a user folder that already has files")
		quit(1)
		return
	var preview_path := "user://workshop_preview_1.json"
	Save.choose_world("")
	_check(not Save.is_preview_1024() and Save.active_path() == Save.SAVE_PATH, "the default start is the main world")

	var game: Node = Workshop.new()
	game.persistence_enabled = true
	root.add_child(game)
	game.set_process(false)
	var body := CharacterBody2D.new()
	root.add_child(body)
	game.player = body
	_check(game.world.seeded.get("size") != 1024, "a new game without a choice is the regular world")
	game.state.gold = 777.0
	game._mark_dirty()
	game.flush(true)
	var main_text := _text(Save.SAVE_PATH)
	_check(Save.parse_game(main_text).get("gold") == 777.0, "the main save holds this world's progress")

	# Blocked saves never switch.
	game._save_blocked = true
	_check(not game.open_world(true), "a blocked save does not switch")
	_check(not Save.is_preview_1024() and not FileAccess.file_exists(preview_path), "nothing changed while blocked")
	game._save_blocked = false

	_check(game.open_world(true), "the 1024 world opens")
	game.player = body
	_check(Save.is_preview_1024() and Save.active_path() == preview_path, "the 1024 world uses its own save file")
	_check(game.world.seeded.get("size") == 1024, "the opened world is 1024 cells")
	_check(float(game.state.gold) == 0.0, "the 1024 world starts fresh")
	_check(_text(Save.SAVE_PATH) == main_text, "opening it left the main save byte for byte")
	game.state.gold = 55.0
	game._mark_dirty()
	game.flush(true)
	var preview_text := _text(preview_path)
	_check(Save.parse_game(preview_text).get("gold") == 55.0, "the 1024 save holds its own progress")
	_check(_text(Save.SAVE_PATH) == main_text, "saving the 1024 world left the main save")

	_check(not game.open_world(true), "opening the world already open does nothing")
	# A save still being written blocks the switch; a finished "basic" save does not.
	game._set_save_status("saving")
	_check(not game.open_world(false) and Save.is_preview_1024(), "a save in progress does not switch")
	game._set_save_status("saved_basic")
	_check(game.open_world(false), "the way back opens the main world")
	game.player = body
	_check(not Save.is_preview_1024() and game.world.seeded.get("size") != 1024, "back in the regular world")
	_check(float(game.state.gold) == 777.0, "the main world continues where it was")
	_check(_text(preview_path) == preview_text, "going back left the 1024 save byte for byte")

	_check(game.open_world(true), "the 1024 world opens again")
	_check(float(game.state.gold) == 55.0 and game.world.seeded.get("size") == 1024, "the 1024 world continues where it was")

	game.queue_free()
	body.queue_free()
	Save.choose_world("")
	for name in DirAccess.get_files_at("user://"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://" + name))
	if _failures.is_empty():
		print("WORLD 1024 SELECT PASS")
		quit(0)
	else:
		print("WORLD 1024 SELECT FAIL %d" % _failures.size())
		quit(1)

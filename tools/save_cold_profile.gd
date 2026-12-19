extends SceneTree
## COLD SAVE PROFILE (measurement only, no budget): where the first autosave after loading a large save spends its
## time, next to the autosaves after it. Same large web save as save_performance_test.gd (chunk edits, 8 huts).
## Each save is split into the steps Save.save_game takes: the imported original's check (legacy_original), the
## comparison of the kept copy with it, the copy without it, the JSON value check, the exact JSON text and the
## file write. Run in a throwaway user folder:
##   MINING_QA_ISOLATED=1 XDG_DATA_HOME=<empty temp dir> godot --headless --path . --script res://tools/save_cold_profile.gd
## Prints one line per save and step in ms, then "SAVE COLD PROFILE DONE".

const Workshop = preload("res://scripts/workshop.gd")
const Save = preload("res://scripts/workshop_save.gd")
const ExactJson = preload("res://scripts/exact_json.gd")
const JS_SAVE := "res://tests/fixtures/js_save_v1_full_world.json"


func _initialize() -> void:
	call_deferred("_run")


func _ms(since: int) -> float:
	return (Time.get_ticks_usec() - since) / 1000.0


## The large web save of save_performance_test.gd: `edits` chunk edits and 8 huts mid-craft.
func _large_web_save(edits: int) -> PackedByteArray:
	var payload: Dictionary = ExactJson.parse(FileAccess.get_file_as_string(JS_SAVE)).value
	var chunk_edits := {}
	for i in edits:
		chunk_edits["%d,%d" % [i % 97, i / 97]] = {"mines": {"gen:v2:%d" % i: {"discovered": true, "developmentState": "secured"}}}
	payload.run.world["chunkEdits"] = chunk_edits
	var huts: Array = []
	var recipes := ["steel", "specialAlloy", "precisionPart", "relicPart", "quantumCore", "plasmaCore", "steelGear", "manaEngine"]
	for i in 8:
		huts.append({"id": "workshop_big%d" % i, "x": -6 + i, "y": 5, "level": 1 + i, "recipeKey": recipes[i],
			"auto": i % 2 == 0, "progress": 0.1 * (i + 1) + 1e-13 * i})
	payload.run.world.workshops = huts
	payload.run.research.workshopExpansion = true
	return ExactJson.stringify(payload, false).to_utf8_buffer()


func _run() -> void:
	var isolated := OS.get_environment("XDG_DATA_HOME")
	if OS.get_environment("MINING_QA_ISOLATED") != "1" or isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		printerr("Requires a dedicated XDG_DATA_HOME and MINING_QA_ISOLATED=1; no files touched")
		quit(1)
		return
	for edits in [5000, 20000]:
		var bytes: PackedByteArray = _large_web_save(edits)
		var game: Node = Workshop.new()
		root.add_child(game)
		game.set_process(false)
		var started := Time.get_ticks_usec()
		game.import_save_bytes(bytes)
		print("edits %d (%.2f MB): import %.0f ms" % [edits, bytes.size() / 1048576.0, _ms(started)])
		for i in 4:
			game.state.gold = float(game.state.gold) + 1.0
			var steps := {}
			var t := Time.get_ticks_usec()
			var original: Dictionary = Save.legacy_original(game.state)
			steps.original_check = _ms(t)
			t = Time.get_ticks_usec()
			var same: bool = original.status == "ok" and game.state.get("legacy_web_save") == original.payload
			steps.compare_copy = _ms(t)
			t = Time.get_ticks_usec()
			var stored: Dictionary = game.state
			if same:
				stored = game.state.duplicate()
				stored.erase("legacy_web_save")
			steps.copy = _ms(t)
			t = Time.get_ticks_usec()
			var valid: bool = Save._is_json_value(stored)
			steps.value_check = _ms(t)
			t = Time.get_ticks_usec()
			var text: String = ExactJson.stringify({"version": Save.SAVE_VERSION, "state": stored})
			steps.json_text = _ms(t)
			t = Time.get_ticks_usec()
			var written: Error = Save._write_game(text, Save.active_path())
			steps.write = _ms(t)
			var total := 0.0
			for k: String in steps:
				total += float(steps[k])
			var parts: Array = steps.keys().map(func(k: String) -> String: return "%s %.1f" % [k, steps[k]])
			print("  save %d%s: total %.1f ms | %s | %.2f MB, valid %s, write %s" % [i + 1, " (cold)" if i == 0 else "",
				total, " · ".join(parts), text.length() / 1048576.0, valid, error_string(written)])
		game.free()
		for file in DirAccess.get_files_at("user://"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://" + file))
	print("SAVE COLD PROFILE DONE")
	quit(0)

extends SceneTree
## Abnormal exit: the process is killed while it keeps saving, then the next start must load a good save.
## Only in an empty isolated data folder (MINING_QA_ISOLATED=1, XDG_DATA_HOME=<temp>). Driven by a shell:
##   godot --headless --path . --script res://tools/abnormal_exit_check.gd -- --phase=write   (killed with -9)
##   godot --headless --path . --script res://tools/abnormal_exit_check.gd -- --phase=read
## write: a new game mines iron and saves after every mine, printing "WROTE <iron>" after each save, forever.
## read: starts as the game does, loads the save, and prints "ABNORMAL EXIT READ OK <iron> <status>" when
## the save loads as a normal save (not set aside, not damaged), or "ABNORMAL EXIT READ FAIL ..." otherwise.
## The driver also checks that <iron> equals the last "WROTE" line: nothing saved before the kill is lost.

const Workshop := preload("res://scripts/workshop.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var isolated := OS.get_environment("XDG_DATA_HOME")
	if OS.get_environment("MINING_QA_ISOLATED") != "1" or isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		printerr("Requires an isolated data directory")
		quit(1)
		return
	var phase := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="):
			phase = arg.trim_prefix("--phase=")
	var game: Node = Workshop.new()
	game.persistence_enabled = true
	root.add_child(game)
	game.set_process(false)
	if phase == "write":
		while true:
			game.mine("iron")
			game.flush(true)
			print("WROTE %d" % int(game.state.inventory.get("iron", 0)))
			await process_frame
	elif phase == "read":
		var iron := int(game.state.inventory.get("iron", 0))
		# "pending" is normal right after a start (the world is recorded again); a damaged or set-aside save
		# would freeze input behind a choice instead.
		var ok: bool = game.save_status in ["saved", "saved_basic", "pending"] and iron > 0 and not game.input_frozen() and not game._choice_pending
		print("ABNORMAL EXIT READ %s %d %s" % ["OK" if ok else "FAIL", iron, game.save_status])
		quit(0 if ok else 1)
	else:
		printerr("Pass --phase=write or --phase=read")
		quit(1)

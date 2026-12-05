extends SceneTree

const Workshop := preload("res://scripts/workshop.gd")
const World := preload("res://scripts/world/world_state.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var isolated := OS.get_environment("XDG_DATA_HOME")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/") or not DirAccess.get_files_at("user://").is_empty():
		printerr("Requires an empty isolated data directory")
		quit(1)
		return
	var workshop := Workshop.new()
	workshop.persistence_enabled = true
	root.add_child(workshop)
	workshop.set_process(false)
	if workshop.world.seeded.get("size") != 1024:
		printerr("Start with -- --world-1024")
		quit(1)
		return
	var seed_value: int = workshop.world.seeded.seed
	workshop.world.workshops = [{"id": "outer", "x": -127, "y": 119, "level": 1}]
	workshop.world.torches = [{"x": 126.5, "y": -126.75}]
	workshop.state.position = {"scene": "res://scenes/world/world_map.tscn", "x": -7990.25, "y": 7640.5}
	workshop.flush(true)
	workshop.free()
	workshop = Workshop.new()
	workshop.persistence_enabled = true
	root.add_child(workshop)
	workshop.set_process(false)
	var ok: bool = workshop.world.seeded.get("size") == 1024 and workshop.world.seeded.get("seed") == seed_value
	ok = ok and workshop.world.workshops.size() == 1 and workshop.world.workshops[0].x == -127
	ok = ok and workshop.world.torches.size() == 1 and workshop.world.torches[0].y == -126.75
	ok = ok and workshop.state.position.get("x") == -7990.25 and workshop.state.position.get("y") == 7640.5
	print("LARGE WORLD DISK ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

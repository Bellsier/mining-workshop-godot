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
	var primary := FileAccess.open(Workshop.Save.SAVE_PATH, FileAccess.WRITE)
	primary.store_string("protected test sentinel")
	primary.close()
	var other_path := "user://workshop_preview_2.json" if Workshop.Save.active_path().ends_with("_1.json") else "user://workshop_preview_1.json"
	var other_slot := FileAccess.open(other_path, FileAccess.WRITE)
	other_slot.store_string("other preview slot test sentinel")
	other_slot.close()
	var workshop := Workshop.new()
	workshop.persistence_enabled = true
	root.add_child(workshop)
	workshop.set_process(false)
	if workshop.world.seeded.get("size") != 1024:
		printerr("Start with -- --world-1024")
		quit(1)
		return
	for zone: String in World.FRONTIER_CENTERS:
		if World.frontier_zone(World.FRONTIER_CENTERS[zone]) != zone:
			printerr("Missing frontier region ", zone)
			quit(1)
			return
	workshop.state.completed_research["workshopBuild"] = true
	workshop.state.gold = 100000.0
	var starting_gold: float = workshop.state.gold
	if not workshop.plan_hut() or workshop.state.gold != starting_gold or not workshop.build_hut("plan"):
		printerr("Planned workshop could not be commissioned")
		quit(1)
		return
	var after_build: float = workshop.state.gold
	if after_build >= starting_gold or workshop.build_hut("plan") or workshop.state.gold != after_build:
		printerr("A used blueprint charged twice")
		quit(1)
		return
	var untouched: String = workshop.export_save()
	var response: Dictionary = workshop.guide_reply(workshop.guide_request("test-greet", "greet", "마을 광장"))
	if response.source != "fallback" or response.request_id != "test-greet" or response.state_dirty or response.event_applied or workshop.export_save() != untouched:
		printerr("Guide dialogue mutated the save")
		quit(1)
		return
	workshop.set_guide_company("join")
	workshop.change_travel("horse")
	workshop.set_compass_goal("frost")
	workshop.visit_frontier("frost")
	workshop.visit_frontier("frost")
	workshop.visit_frontier("mist")
	workshop.visit_frontier("moss")
	workshop.observe_wildlife("moss")
	workshop.observe_wildlife("moss")
	workshop.visit_frontier("canyon")
	if not workshop.village_activity("cook") or not workshop.village_activity("freight"):
		quit(1)
		return
	workshop.visit_frontier("canyon")
	workshop.visit_frontier("canyon")
	if workshop.state.village_life.get("meal") != 1 or workshop.state.village_life.get("freight") != 0:
		printerr("Freight claim duplicated supplies")
		quit(1)
		return
	var event: String = workshop.state.historic_event
	if workshop.unlock("previewHeatCooker") or not workshop.unlock("previewDynamo") or not workshop.unlock("previewHeatCooker") or not workshop.unlock("previewArchiveLens"):
		printerr("Fusion prerequisites failed")
		quit(1)
		return
	if not workshop.village_activity("plant") or not workshop.village_activity("generate") or workshop.village_activity("heat_cook"):
		quit(1)
		return
	workshop._process(900)
	if not workshop.village_activity("harvest") or not workshop.village_activity("heat_cook") or workshop.village_activity("heat_cook"):
		printerr("Heat cooker did not consume the stored energy and herbs exactly once")
		quit(1)
		return
	if not workshop._historic_notes().is_empty():
		printerr("History revealed before temple discovery")
		quit(1)
		return
	var seed_value: int = workshop.world.seeded.seed
	workshop.world.ensure_area(Rect2(68, 66, 16, 16))
	var outer_id := ""
	var outer_resource := ""
	for vein: Dictionary in workshop.world.mines:
		if World.Ores.is_new_ore(vein.resource):
			outer_id = vein.id
			outer_resource = vein.resource
			break
	if outer_id.is_empty() or not workshop.world.discover(outer_id) or not workshop.secure_vein(outer_id) or not workshop.mine_vein(outer_id):
		printerr("Outer vein could not be discovered, secured and mined")
		quit(1)
		return
	var ore_name := outer_resource.trim_prefix("ore:")
	var quantity: float = workshop.state.inventory[outer_resource]
	if not workshop.record_ore_sample(ore_name) or workshop.record_ore_sample(ore_name) or workshop.state.inventory[outer_resource] != quantity:
		printerr("Ore sample recording changed inventory or allowed duplication")
		quit(1)
		return
	workshop.world.workshops[0]["x"] = -127
	workshop.world.workshops[0]["y"] = 119
	workshop.world.torches = [{"x": 126.5, "y": -126.75}]
	workshop.state.position = {"scene": "res://scenes/world/world_map.tscn", "x": -7990.25, "y": 7640.5}
	workshop.state["health_percent"] = 20
	if not workshop.begin_rest("1"):
		printerr("Could not begin rest before a disk restart")
		quit(1)
		return
	workshop._process(0.5)
	var sleep_seconds: float = workshop.state.rest.remaining
	var sleep_stock: float = workshop.state.inventory[outer_resource]
	var sleep_clock: int = workshop.state.active_seconds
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
	ok = ok and workshop.state.get("historic_event") == event and workshop.state.village_life.get("tea") == 1
	ok = ok and not workshop.unlock("previewHeatCooker")
	workshop.world.expedition["mirror"] = true
	var notes: Array = workshop._historic_notes()
	workshop.world.expedition["pillar"] = true
	ok = ok and notes.size() == 1 and notes == workshop._historic_notes()
	ok = ok and workshop.state.get("wildlife_notes", {}).size() == 1
	ok = ok and workshop.state.get("frontier_samples", {}).get(ore_name) == true
	ok = ok and workshop.state.get("guide_company") == true and workshop.state.get("travel_mode") == "horse"
	ok = ok and workshop.state.get("compass_goal") == "frost" and workshop.state.village_life.get("lodge_open") == true
	var invalid: Dictionary = Workshop.Save.parse_game(workshop.export_save())
	invalid.world["chunkEditsVersion"] = 2
	ok = ok and not workshop._valid_save_state(invalid)
	invalid.world["chunkEditsVersion"] = 1
	invalid.world.chunkEdits["1,1"] = {"mines": {"invalid": 1}}
	ok = ok and not workshop._valid_save_state(invalid)
	ok = ok and workshop.state.get("active_seconds") == sleep_clock and workshop.state.get("health_percent") == 20
	ok = ok and workshop.state.get("rest", {}).get("remaining") == sleep_seconds and workshop.state.inventory.get(outer_resource) == sleep_stock
	for frame in 12:
		workshop._process(0.5)
	ok = ok and not workshop.state.has("rest") and workshop.state.health_percent == 30
	var before: float = workshop.state.inventory.get(outer_resource, 0)
	workshop._tick()
	ok = ok and before > 0 and workshop.state.inventory.get(outer_resource, 0) > before
	ok = ok and FileAccess.get_file_as_string(other_path) == "other preview slot test sentinel"
	ok = ok and FileAccess.get_file_as_string(Workshop.Save.SAVE_PATH) == "protected test sentinel"
	print("LARGE WORLD DISK ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

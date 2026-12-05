extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var workshop = root.get_node("Game").workshop
	workshop._restore({})
	workshop.set_process(false)
	for sample in [[0, "1년 봄 1일"], [68, "1년 여름 1일"], [135, "1년 가을 1일"], [203, "1년 겨울 1일"], [270, "2년 봄 1일"]]:
		workshop._restore({"active_seconds": sample[0] * 900})
		if workshop.calendar_caption() != sample[1]:
			printerr("Calendar boundary failed: ", sample)
			quit(1)
			return
	workshop._restore({"active_seconds": 899})
	workshop._process(1.0)
	var saved: Dictionary = preload("res://scripts/workshop_save.gd").parse_game(workshop.export_save())
	if saved.get("active_seconds") != 900 or workshop.calendar_caption() != "1년 봄 2일":
		printerr("Active day rollover/export failed")
		quit(1)
		return
	workshop._restore({})
	if workshop.calendar_caption() != "1년 봄 1일":
		quit(1)
		return
	workshop._restore(saved)
	if workshop.calendar_caption() != "1년 봄 2일":
		quit(1)
		return
	print("ACTIVE CALENDAR PASS")
	quit()

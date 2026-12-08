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
	if workshop.village_activity("cook") or not workshop.village_activity("fish") or not workshop.village_activity("cook"):
		printerr("Village recipe input failed")
		quit(1)
		return
	saved = preload("res://scripts/workshop_save.gd").parse_game(workshop.export_save())
	workshop._restore(saved)
	if workshop.state.village_life.get("fish") != 0 or workshop.state.village_life.get("meal") != 1 or workshop.village_activity("cook"):
		printerr("Village activity stock did not survive reload")
		quit(1)
		return
	if not workshop.village_activity("plant") or workshop.village_activity("plant") or workshop.village_activity("harvest"):
		printerr("Garden accepted an occupied plot or an early harvest")
		quit(1)
		return
	saved = preload("res://scripts/workshop_save.gd").parse_game(workshop.export_save())
	workshop._restore(saved)
	workshop._process(900)
	if not workshop.village_activity("harvest") or workshop.village_activity("harvest") or workshop.state.village_life.herbs != 1:
		printerr("Garden harvest failed across reload")
		quit(1)
		return
	for sample in [["0.5", 0], ["1", 10], ["3", 25], ["6", 60]]:
		workshop._restore({"health_percent": 20})
		if not workshop.begin_rest(sample[0]) or workshop.begin_rest(sample[0]):
			quit(1)
			return
		workshop._process(0.5)
		saved = preload("res://scripts/workshop_save.gd").parse_game(workshop.export_save())
		workshop._restore(saved)
		for step in 60:
			if not workshop.state.has("rest"):
				break
			workshop._process(0.5)
		if workshop.state.has("rest") or workshop.state.health_percent != 20 + sample[1]:
			printerr("Sleep recovery failed ", sample)
			quit(1)
			return
	if workshop.vigor_level() != 2:
		quit(1)
		return
	workshop._process(450)
	if workshop.vigor_level() != 1:
		quit(1)
		return
	workshop._process(450)
	if workshop.vigor_level() != 0:
		quit(1)
		return
	workshop._restore({"gold": 10000, "inventory": {"alloy": 5}, "completed_research": {"tunnelWork": true}})
	workshop.clock_override_ms = 100000.0
	if not workshop.order_tunnel() or not workshop.begin_rest("6"):
		printerr("Could not start a tunnel job and rest independently")
		quit(1)
		return
	var balance: float = workshop.state.gold
	for i in 60:
		workshop._process(0.5)
	# 30 real seconds of rest count as 30 s of tunnel work, not the rest's accelerated time.
	if workshop.world.tunnel_unlocked or not is_equal_approx(workshop.tunnel_remaining_sec(), 570.0):
		printerr("Rest skipped tunnel work (left %s)" % workshop.tunnel_remaining_sec())
		quit(1)
		return
	workshop.clock_override_ms += 6000000.0
	workshop._process(0.5)
	if workshop.world.tunnel_unlocked:
		printerr("Wall time alone advanced the tunnel")
		quit(1)
		return
	workshop.advance_tunnel_work(569.5)
	if not workshop.world.tunnel_unlocked or workshop.state.gold != balance:
		printerr("Tunnel completion either failed or charged again")
		quit(1)
		return
	workshop._restore({})
	workshop._tick()
	workshop._dirty = false
	workshop._dirty_gameplay = false
	workshop._process(1.0)
	if workshop.state.active_seconds != 1 or not workshop._dirty or workshop._dirty_gameplay:
		printerr("An idle second should be saved on the slower background cadence")
		quit(1)
		return
	workshop._restore({"active_seconds": 899})
	workshop._tick()
	workshop._dirty_gameplay = false
	workshop._process(1.0)
	if not workshop._dirty_gameplay or workshop.calendar_caption() != "1년 봄 2일":
		printerr("A calendar day transition should be saved with gameplay changes")
		quit(1)
		return
	print("ACTIVE CALENDAR PASS")
	quit()

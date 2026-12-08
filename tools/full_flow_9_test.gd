extends "res://tools/frontier_story_play_test.gd"
## The whole game in one run (1,024 preview), through the real scene interactions of the story play test:
## start -> mining -> crafting -> selling -> research -> tunnel -> rest -> NPC talk -> exploration ->
## both endings -> return and the post-ending visit. Between steps it checks the economy (no negative or
## non-finite gold or stock, refused actions take nothing, no second payout) and reloads the save at
## each milestone, so every step also survives a restart.
##   godot --headless --path . --fixed-fps 60 --script res://tools/full_flow_9_test.gd
## Prints "FULL FLOW PASS (<n> checks)" and exits 0, or the first failure and exits 1. Writes no files.

var _checks := 0


func _run() -> void:
	game = root.get_node("Game")
	workshop = game.workshop
	workshop.persistence_enabled = false
	var world := World.new_game(42, true, 12345)
	world.seeded["size"] = 1024
	workshop._restore({"world": world.to_dict(), "historic_event": "mirror"})
	change_scene_to_file(game.SURFACE)
	await _settle()
	if not _economy_ok("start") or not _refusals_take_nothing():
		return

	# Start: the workshop opens from the map.
	if not await _surface_action(Vector2(workshop.world.base) + Vector2(0, 0.6), "workshop"):
		return
	game._hud.close_workshop()

	# Mining, crafting, selling and research, through the same calls the buttons use.
	if not _earn_tunnel_contract():
		_fail("could not earn and order the tunnel"); return
	if not _economy_ok("after mining, crafting, selling and research") or not _reload_same("tunnel ordered"):
		return
	var gold_after_order: float = workshop.state.gold
	if workshop.order_tunnel():
		_fail("the tunnel was ordered twice"); return

	# Half the tunnel, a restart, then a six-hour rest: the work counts real seconds, never rest speed.
	workshop.advance_tunnel_work(300.0)
	if not _reload_same("tunnel half done") or not is_equal_approx(workshop.tunnel_remaining_sec(), 300.0):
		_fail("half the tunnel did not survive a restart (left %s)" % workshop.tunnel_remaining_sec()); return
	if not workshop.begin_rest("6"):
		_fail("rest did not start"); return
	var guard := 0
	while workshop.state.has("rest") and guard < 2000:
		workshop._process(0.5)
		guard += 1
	_count(not workshop.state.has("rest") and workshop.vigor_level() == 2, "a six-hour rest ends with full vigor")
	var left: float = workshop.tunnel_remaining_sec()
	_count(left < 300.0 and left > 300.0 - guard * 0.5 - 0.01, "the tunnel moved by real seconds only during rest (left %s)" % left)
	workshop.advance_tunnel_work(left)
	workshop._tick()
	_count(workshop.world.tunnel_unlocked and workshop.state.gold >= gold_after_order, "the tunnel opens without a second charge")
	if not _economy_ok("tunnel open") or not _reload_same("tunnel open"):
		return

	# NPC talk: the guide answers with the host's line and Ui with NpcTalk's own; neither changes the save.
	var before: String = workshop.export_save()
	var replies: Array = []
	workshop.npc_talk.request(workshop.guide_request("flow-guide", "greet", "광장"), func(r: Dictionary) -> void: replies.append(r))
	workshop.npc_talk.request({"request_id": "flow-ui", "npc_id": "ui", "event": "greet", "player_text": "",
		"scene": {"place": "호숫가", "time": workshop.calendar_caption(), "weather": ""}, "day": 1}, func(r: Dictionary) -> void: replies.append(r))
	await _settle()
	_count(replies.size() == 2 and replies.all(func(r: Dictionary) -> bool: return not str(r.text).is_empty()), "both NPCs answer with a line")
	_count(workshop.export_save() == before, "talking changes nothing in the save")

	# Exploration and both endings, as in the story play test.
	await _settle()
	for clue: String in ["tracks", "ledger", "leaf", "wave", "leaf", "last", "pump", "coil", "incident", "pump", "archive"]:
		if not await _surface_action(World.Story.SITES[clue].at, "story:" + clue):
			return
	if not _economy_ok("story clues") or not await _reload_scene("story clues"):
		return
	await _settle()
	if not await _room("forest", ["marks", "moss", "root", "moss", "forest_path"]):
		return
	if not await _room("swamp", ["diagram", "ground", "return", "supply", "swamp_path"]):
		return
	if not await _room("crystal", ["signal", "east", "east", "west", "shutter", "shutter"]):
		return
	if not await _room("village", ["drainage", "observatory", "table", "lab", "lab"]):
		return
	if not await _portal("temple") or not _temple_walk([Temple.CIRCUIT_A, Temple.CIRCUIT_B, Temple.PILLAR]):
		return
	if not workshop.world.expedition.get("pillar", false):
		_fail("first ending missing"); return
	await _return_to_surface()
	if not await _reload_scene("first ending"):
		return
	await _settle()
	if not await _portal("temple") or not _temple_walk([Temple.MIRROR]):
		return
	if not workshop.world.expedition.get("mirror", false) or not workshop.world.expedition.get("pillar", false):
		_fail("second ending missing or the first was lost"); return
	await _return_to_surface()

	# Return and epilogue: the follow-up pays once, the history stays, the frontier visit is recorded.
	if workshop.complete_historic_followup() or not workshop.unlock("previewDynamo") or not workshop.unlock("previewArchiveLens"):
		_fail("historic follow-up prerequisites"); return
	var gold_before_followup: float = workshop.state.gold
	if not workshop.complete_historic_followup() or workshop.complete_historic_followup():
		_fail("historic follow-up completion or duplicate"); return
	_count(workshop.state.gold >= gold_before_followup, "the follow-up does not take gold")
	if not workshop.expedition_goals().is_empty() or workshop.state.historic_event != "mirror":
		_fail("the ending changed the historic branch or left a goal"); return
	if not await _surface_action(World.frontier_stop("frost"), "frontier:frost"):
		return
	_count(workshop.state.get("village_life", {}).get("stops", {}).get("frost", false), "the post-ending frontier visit is recorded")
	if not _economy_ok("epilogue") or not _reload_same("epilogue"):
		return
	_count(workshop.world.expedition.get("mirror", false) and workshop.world.expedition.get("pillar", false) and workshop.world.tunnel_unlocked,
		"both endings and the tunnel survive the last restart")
	print("FULL FLOW PASS (%d checks)" % _checks)
	quit()


func _count(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fail(what)


## Gold and every stock are finite and not negative.
func _economy_ok(where: String) -> bool:
	_checks += 1
	var gold := float(workshop.state.gold)
	if not is_finite(gold) or gold < 0.0:
		return _fail("%s: gold %s" % [where, gold])
	for id: String in workshop.state.inventory:
		var qty := float(workshop.state.inventory[id])
		if not is_finite(qty) or qty < 0.0:
			return _fail("%s: %s stock %s" % [where, id, qty])
	return true


## Selling nothing, crafting without materials and buying without gold take nothing and pay nothing.
func _refusals_take_nothing() -> bool:
	var before: String = JSON.stringify([workshop.state.gold, workshop.state.inventory, workshop.state.completed_research])
	var refused: bool = not workshop.sell("steel") and not workshop.craft("alloy") and not workshop.unlock("tunnelWork")
	_checks += 1
	if not refused or JSON.stringify([workshop.state.gold, workshop.state.inventory, workshop.state.completed_research]) != before:
		return _fail("a refused sell, craft or purchase changed the economy")
	return true


## Export, then load the export into the same game, and compare: the save says what the game holds.
func _reload_same(where: String) -> bool:
	_checks += 1
	var text: String = workshop.export_save()
	if not workshop.import_save(text):
		return _fail("%s: the save does not load back" % where)
	var a: Dictionary = JSON.parse_string(text).state
	var b: Dictionary = JSON.parse_string(workshop.export_save()).state
	# The ticket interval restarts at every load on purpose (as in the web original); it is not progress.
	a.erase("ticket_elapsed")
	b.erase("ticket_elapsed")
	if a != b:
		var keys := []
		for k: String in a.keys() + b.keys():
			if a.get(k) != b.get(k) and not k in keys:
				keys.append(k)
		var detail := ""
		for k: String in keys.slice(0, 3):
			detail += " %s: %s -> %s;" % [k, JSON.stringify(a.get(k)).left(300), JSON.stringify(b.get(k)).left(300)]
		return _fail("%s: the reloaded save differs in %s%s" % [where, keys, detail])
	return true


## The same with the surface scene rebuilt afterwards, as after quitting and starting again.
func _reload_scene(where: String) -> bool:
	if not _reload_same(where):
		return false
	# The game may already rebuild the map after a load; change scenes only once, a frame later.
	await _settle()
	if current_scene == null or current_scene.scene_file_path != game.SURFACE:
		change_scene_to_file(game.SURFACE)
	else:
		current_scene.get_tree().reload_current_scene()
	await _settle()
	return true


func _fail(message: String) -> bool:
	printerr("FULL FLOW FAIL ", message)
	quit(1)
	return false

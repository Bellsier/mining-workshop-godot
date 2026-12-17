extends SceneTree
## Drive the real scene interactions and walk all expedition rooms to both endings.
## Surface positioning uses test waypoints. The separate unified world route test drives the tunnel.
const World := preload("res://scripts/world/world_state.gd")
const Regions := preload("res://scripts/expedition/regions.gd")
const Temple := preload("res://scripts/expedition/temple.gd")
const MOVEMENT := {"right": Vector2i.RIGHT, "down": Vector2i.DOWN, "left": Vector2i.LEFT, "up": Vector2i.UP}

var game: Node
var workshop: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	game = root.get_node("Game")
	workshop = game.workshop
	workshop.persistence_enabled = false
	var world := World.new_game(42, true, 12345)
	world.seeded["size"] = 1024
	workshop._restore({"world": world.to_dict(), "historic_event": "mirror"})
	change_scene_to_file(game.SURFACE)
	await _settle()
	if not await _surface_action(Vector2(workshop.world.base) + Vector2(0, 0.6), "workshop"):
		return
	game._hud.close_workshop()
	if not _earn_tunnel_contract():
		_fail("could not commission existing tunnel"); return
	workshop.advance_tunnel_work(600.0)
	workshop._tick()
	await _settle()
	for clue: String in ["tracks", "ledger", "leaf", "wave", "leaf", "last", "pump", "coil", "incident", "pump", "archive"]:
		if not await _surface_action(World.Story.SITES[clue].at, "story:" + clue):
			return
	if not await _room("forest", ["marks", "moss", "root", "moss", "forest_path"]):
		return
	if not await _room("swamp", ["diagram", "ground", "return", "supply", "swamp_path"]):
		return
	workshop.state.completed_research["crystalSeparator"] = true # 결정 분리 장치 frees the scientist
	if not await _room("crystal", ["signal", "east", "east", "west", "shutter", "shutter"]):
		return
	if not await _room("village", ["drainage", "observatory", "table", "lab", "lab"]):
		return
	if not await _portal("temple") or not _temple_walk([Temple.CIRCUIT_A, Temple.CIRCUIT_B, Temple.PILLAR]):
		return
	if not workshop.world.expedition.get("pillar", false):
		_fail("first ending missing"); return
	await _return_to_surface()
	var saved: Dictionary = workshop.Save.parse_game(workshop.export_save())
	workshop._restore(saved)
	change_scene_to_file(game.SURFACE)
	await _settle()
	if not await _portal("temple") or not _temple_walk([Temple.MIRROR]):
		return
	if not workshop.world.expedition.get("mirror", false):
		_fail("second ending missing"); return
	await _return_to_surface()
	if workshop.complete_historic_followup() or not workshop.unlock("previewDynamo") or not workshop.unlock("previewArchiveLens"):
		_fail("historic followup prerequisites"); return
	if not workshop.complete_historic_followup() or workshop.complete_historic_followup():
		_fail("historic followup completion or duplicate"); return
	if not workshop.expedition_goals().is_empty() or workshop.state.historic_event != "mirror":
		_fail("ending changed historical branch or left a repeated goal"); return
	if not await _surface_action(World.frontier_stop("frost"), "frontier:frost"):
		return
	if not workshop.state.get("village_life", {}).get("stops", {}).get("frost", false):
		_fail("post-ending frontier visit missing"); return
	print("FRONTIER STORY PLAY PASS")
	quit()


# Batch the same mine, craft and sell routes the workshop buttons use.
# The test never supplies currency or products directly.
func _earn_tunnel_contract() -> bool:
	var steel_for_sale := 1800
	var steel_for_mana := 5
	var steel_for_alloy := 10
	var steel_count := steel_for_sale + steel_for_mana + steel_for_alloy
	for i in steel_count:
		if not workshop.mine("iron") or not workshop.mine("iron") or not workshop.mine("coal"):
			return false
	for i in steel_for_sale:
		if not workshop.craft("steel"):
			return false
	if not workshop.sell("steel"):
		return false
	for i in steel_for_mana + steel_for_alloy:
		if not workshop.craft("steel"):
			return false
	if not workshop.open_site("manaVein"):
		return false
	for i in 5:
		if not workshop.mine("mana") or not workshop.craft("alloy"):
			return false
	return workshop.unlock("tunnelWork") and workshop.order_tunnel()

func _settle() -> void:
	for frame in 4:
		await process_frame


func _surface_action(at: Vector2, expected: String) -> bool:
	var map = current_scene.get_node("World")
	var player: Node2D = map.player
	player.position = map.to_px(at)
	await physics_frame
	var action: String = map.context_at(player.position)
	if action != expected:
		return _fail("surface target %s at %s resolved as %s" % [expected, at, action])
	game._context = action
	game._interact()
	return true


func _portal(region: String) -> bool:
	if not await _surface_action(Regions.PORTALS[region][0], "expedition:" + region):
		return false
	await _settle()
	return current_scene.get("region") == region or _fail("portal did not enter " + region)


func _return_to_surface() -> void:
	current_scene._command("exit")
	await _settle()


func _room(region: String, interactions: Array) -> bool:
	if not await _portal(region):
		return false
	var scene := current_scene
	for site: String in interactions:
		var at: Vector2i = Regions.ROOMS[region].sites[site][0]
		var route := _route(scene.room.pos, at, func(cell: Vector2i) -> bool:
			return Regions.can_walk(region, cell, workshop.world.expedition))
		for command: String in route:
			scene._command(command)
		if scene.room.pos != at or scene.action.disabled:
			return _fail("could not reach %s/%s" % [region, site])
		scene._command("use")
	await _return_to_surface()
	return true


func _temple_walk(stops: Array) -> bool:
	var scene := current_scene
	var model: RefCounted = scene.temple
	for at: Vector2i in stops:
		var route := _route(model.pos, at, Temple.is_floor)
		for command: String in route:
			if model.fear >= 52 and model.doses > 0:
				scene._command("dose")
			var before: Vector2i = model.pos
			var target_heading := Temple.DIR.find(MOVEMENT[command])
			if model.fear >= 60.0 and model.moves % 4 == 3:
				target_heading = posmod(target_heading - 1, Temple.DIR.size())
			while model.facing != target_heading:
				scene._command("right")
			scene._command("up")
			if model.pos != before + MOVEMENT[command]:
				return _fail("temple movement interrupted on approach to %s at %s" % [at, model.pos])
		if model.pos != at:
			return _fail("could not reach temple marker %s" % at)
		scene._command("use")
	return true


func _route(start: Vector2i, goal: Vector2i, walkable: Callable) -> Array[String]:
	var commands: Array[String] = []
	var previous := {start: ""}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size() and not previous.has(goal):
		var cell := queue[head]
		head += 1
		for command: String in MOVEMENT:
			var next: Vector2i = cell + MOVEMENT[command]
			if not previous.has(next) and walkable.call(next):
				previous[next] = command
				queue.append(next)
	if not previous.has(goal):
		return commands
	while goal != start:
		var command: String = previous[goal]
		commands.push_front(command)
		goal -= MOVEMENT[command]
	return commands


func _fail(message: String) -> bool:
	printerr("FRONTIER STORY PLAY FAIL ", message)
	quit(1)
	return false

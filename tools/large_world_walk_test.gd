extends SceneTree
## Move the real character controller across the old boundary and into the frontier.
const World := preload("res://scripts/world/world_state.gd")
const INPUTS := {Vector2i.RIGHT: "move_right", Vector2i.LEFT: "move_left",
	Vector2i.DOWN: "move_down", Vector2i.UP: "move_up"}

var map: Node
var game: Node

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	game = root.get_node("Game")
	game.workshop.persistence_enabled = false
	var world := World.new_game(42, true, 12345)
	world.seeded["size"] = 1024
	game.workshop._restore({"world": world.to_dict()})
	change_scene_to_file(game.SURFACE)
	for frame in 4:
		await process_frame
	map = current_scene.get_node("World")
	var stop := World.frontier_stop("mist")
	var waypoints: Array[Vector2] = [
		Vector2(2, 1), Vector2(9, 1), Vector2(9, 0.125), Vector2(16, 0.125),
		Vector2(16, 4.125), Vector2(20.125, 4.125), Vector2(20.125, stop.y + 0.125),
		Vector2(stop.x + 0.125, stop.y + 0.125),
	]
	for point: Vector2 in waypoints:
		if not await _walk(point):
			return
	var context: String = map.context_at(map.player.position)
	if context != "frontier:mist":
		_fail("waterfront action missing: " + context)
		return
	game._context = context
	game._interact()
	if game.workshop.state.get("village_life", {}).get("fish", 0) != 1:
		_fail("shore interaction did not catch a fish")
		return
	waypoints.reverse()
	for point: Vector2 in waypoints:
		if not await _walk(point):
			return
	if map.context_at(map.player.position) != "workshop":
		_fail("returned to the village without the workshop action")
		return
	print("LARGE WORLD WALK PASS")
	quit()

func _walk(to: Vector2) -> bool:
	var target := to * 64.0
	var difference: Vector2 = target - map.player.position
	if difference.length() <= 3.8:
		return true
	var dir := Vector2i(signf(difference.x), 0) if absf(difference.x) > absf(difference.y) else Vector2i(0, signf(difference.y))
	var action: String = INPUTS[dir]
	Input.action_press(action)
	var limit := ceili(difference.length() / 3.2) + 90
	for frame in limit:
		await physics_frame
		var left: Vector2 = target - map.player.position
		if left.dot(Vector2(dir)) <= 1.6:
			Input.action_release(action)
			return true
	Input.action_release(action)
	return _fail("could not walk to %s from %s" % [to, map.player.position / 64.0])

func _fail(message: String) -> bool:
	printerr("LARGE WORLD WALK FAIL ", message)
	quit(1)
	return false

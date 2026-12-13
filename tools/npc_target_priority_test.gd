extends SceneTree
## Ui and a vein side by side (1024 world): which one E / the action button acts on.
##   godot --headless --path . --script res://tools/npc_target_priority_test.gd
## For several seeds a discovered vein is put just beside Ui, a little nearer to the player than she is:
## 1. Facing Ui, the target is Ui and E (keyboard) opens her dialog: the vein no longer takes it away.
## 2. Facing the vein (Ui behind or to the side), the target is the vein: nearest still wins without facing,
##    so plain mining is unchanged; standing on a vein facing it always picks the vein.
## 3. Out of reach of both, nothing is picked (reach unchanged).
## Click and touch use the same target (Game._context), so they follow the same rule.
## Prints "NPC TARGET PRIORITY PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const World := preload("res://scripts/world/world_state.gd")
const SEEDS := [42, 7, 2024, 99]

var _failures: Array[String] = []
var _ui := Vector2.ZERO


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := root.get_node("Game")
	var economy: Node = game.workshop
	economy.persistence_enabled = false
	economy.model_setting_path = "user://__never_written_npc_model.cfg"
	for s: int in SEEDS:
		await _one_seed(game, economy, s)
	if _failures.is_empty():
		print("NPC TARGET PRIORITY PASS")
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL: " + f)
		quit(1)


func _one_seed(game: Node, economy: Node, s: int) -> void:
	var world := World.new_game(s, true, 12345 + s)
	world.seeded["size"] = 1024
	economy._restore({"world": world.to_dict()})
	change_scene_to_file(game.SURFACE)
	for frame in 4:
		await process_frame
	var map: Node = current_scene.get_node("World")
	var ui: Vector2 = map._resident_position(economy, "ui")
	# Walk there first so the chunks around Ui are streamed in, then set the scene: no other vein within
	# 2 units of her, and one discovered vein (copied, so it has every field) just to her right.
	map.player.position = map.to_px(ui + Vector2(0.4, 0.45))
	for frame in 240:
		await process_frame
		if map._stream_complete:
			break
	var vein: Dictionary = (map.state.mines[0] as Dictionary).duplicate(true)
	_ui = ui
	_clear_near_ui(map)
	vein.id = "test-vein-beside-ui"
	vein.x = ui.x + 0.7
	vein.y = ui.y
	map.state.mines.append(vein)
	map.state.hidden_ids.erase(vein.id)
	var tag := "seed %d" % s
	var mine_id := "mine:" + str(vein.id)

	# Player below, between both; the vein is nearer (0.54) than Ui (0.60).
	var spot := ui + Vector2(0.4, 0.45)
	_check(spot.distance_to(Vector2(vein.x, vein.y)) < spot.distance_to(ui), tag + ": the vein is the nearer one")
	for facing: String in ["left", "up"]:
		var ctx := await _context_at(game, map, spot, facing)
		_check(ctx == "resident:ui", "%s: facing %s toward Ui picks Ui (got %s)" % [tag, facing, ctx])
	var ctx_right := await _context_at(game, map, spot, "right")
	_check(ctx_right == mine_id, "%s: facing the vein picks the vein (got %s)" % [tag, ctx_right])
	var ctx_down := await _context_at(game, map, spot, "down")
	_check(ctx_down == mine_id, "%s: facing away from both, the nearest (vein) is picked (got %s)" % [tag, ctx_down])
	var ctx_on := await _context_at(game, map, Vector2(vein.x, vein.y + 0.3), "up")
	_check(ctx_on == mine_id, "%s: standing at the vein facing it picks the vein (got %s)" % [tag, ctx_on])
	var ctx_far := await _context_at(game, map, ui + Vector2(0.35, 2.4), "up")
	_check(ctx_far.is_empty() or not (ctx_far in ["resident:ui", mine_id]), "%s: out of reach picks neither (got %s)" % [tag, ctx_far])

	# Keyboard E while facing Ui opens her dialog; the vein is untouched.
	var before: Dictionary = map.state.mine_by_id(str(vein.id)).duplicate(true)
	await _context_at(game, map, spot, "left")
	var e := InputEventKey.new()
	e.physical_keycode = KEY_E
	e.pressed = true
	game._unhandled_key_input(e)
	for frame in 3:
		await process_frame
	_check(map.dialog.is_open(), tag + ": E facing Ui opens her dialog")
	var after: Dictionary = map.state.mine_by_id(str(vein.id))
	_check(not after.is_empty() and after == before, tag + ": the vein beside her is not mined or secured by that E")
	map.dialog.close()
	for frame in 3:
		await process_frame


## Streaming may add a chunk's veins back at any frame: keep only the test vein near Ui.
func _clear_near_ui(map: Node) -> void:
	map.state.mines = map.state.mines.filter(func(m: Dictionary) -> bool:
		return m.id == "test-vein-beside-ui" or Vector2(m.x, m.y).distance_to(_ui) > 2.0)


func _context_at(game: Node, map: Node, at: Vector2, facing: String) -> String:
	map.player.position = map.to_px(at)
	map.player.facing = facing
	for frame in 2:
		_clear_near_ui(map)
		await process_frame
	_clear_near_ui(map)
	await process_frame
	return str(game._context)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)

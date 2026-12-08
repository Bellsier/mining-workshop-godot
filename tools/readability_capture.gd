extends SceneTree
## Screenshots for the readability review (docs/qa/readability-8.md). Needs a window (not --headless):
##   godot --path . --rendering-driver opengl3 [--touch] --script res://tools/readability_capture.gd -- --out=<folder outside the repo>
## Run it with APPDATA/XDG_DATA_HOME pointed at a temporary folder (as the QA runner does); --touch shows the phone layout.
## For each landscape size (568x320, 740x360, 960x540, 1280x720) it saves: the village at start, the guide
## thinking (1,024 preview), and the workshop menu. Writes PNGs only into --out; saves are off.

const World := preload("res://scripts/world/world_state.gd")
const SIZES := [Vector2i(568, 320), Vector2i(740, 360), Vector2i(960, 540), Vector2i(1280, 720)]


class SlowClient:
	func request(_req: Dictionary, _cb: Callable) -> void:
		pass
	func cancel(_id: String) -> void:
		pass


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	if out.is_empty() or ProjectSettings.globalize_path("res://").begins_with(out):
		printerr("READABILITY CAPTURE needs --out outside the project")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out)
	var game: Node = root.get_node("Game")
	var eco: Node = game.workshop
	eco.persistence_enabled = false

	# The village at the start of a normal game.
	eco._restore({"world": World.new_game(42).to_dict()})
	eco._ensure_village()
	change_scene_to_file(game.SURFACE)
	await _frames(8)
	for size: Vector2i in SIZES:
		await _shot(out, "village", size)

	# The guide thinking in the 1,024 preview.
	var world := World.new_game(42, true, 12345)
	world.seeded["size"] = World.LARGE_SEEDED_SIZE
	eco._restore({"world": world.to_dict()})
	change_scene_to_file(game.SURFACE)
	await _frames(8)
	var map: Node = current_scene.get_node("World")
	var guide: Vector2 = map._guide_position(eco)
	map.player.position = map.to_px(guide + Vector2(0.5, 0.9))
	eco.npc_talk.client = SlowClient.new()
	var target := {"type": "resident", "id": "guide", "x": guide.x, "y": guide.y, "label": "길잡이와 대화"}
	map._target = target
	map.interact(map.context_id(target))
	for size: Vector2i in SIZES:
		await _shot(out, "guide-thinking", size)
	eco.npc_talk.cancel_all()
	eco.npc_talk.client = eco.npc_provider

	# The workshop menu.
	game._hud.open_tab("workshop")
	await _frames(4)
	for size: Vector2i in SIZES:
		await _shot(out, "workshop-menu", size)
	print("READABILITY CAPTURE DONE %s" % out)
	quit(0)


func _shot(out: String, name: String, size: Vector2i) -> void:
	root.size = size
	DisplayServer.window_set_size(size)
	await _frames(6)
	var image := root.get_texture().get_image()
	image.save_png(out.path_join("%s-%dx%d.png" % [name, size.x, size.y]))

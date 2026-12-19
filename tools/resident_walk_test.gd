extends SceneTree
## ?astra=1 resident walk sheets: the Astra catalog's "characters" section (npc:<id>, 16x24 frames, rows
## down/left/right/up). Loads the merchant's sheet without errors and without covering an earlier walk; a wrong
## sheet is refused alone; the residents layer shows a walk frame only while a resident moves, facing the way
## they go, with the standing picture's ground point and size; standing still keeps the standing picture. The
## village life props (places life:*) load at their logical size.
##   godot --headless --path . --script res://tools/resident_walk_test.gd
## Prints "RESIDENT WALK PASS (<checks> checks)" and exits 0, or lists failures and exits 1.
const Manifest := preload("res://scripts/lab/art_manifest.gd")
const Lab := preload("res://scripts/lab/gfx_lab.gd")
const WorldSprites := preload("res://scripts/world/world_sprites.gd")
const Layer := preload("res://scripts/world/residents_layer.gd")
const TEMP := "user://resident-walk-test"
var _failures := 0
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("RESIDENT WALK FAIL ", what)


func _load(astra: String) -> void:
	Manifest.load_manifest(Lab.manifest_path())
	Manifest.load_slice()
	Manifest.load_astra(astra)
	WorldSprites.clear_cache()


func _init() -> void:
	Lab.configure(Lab.slice_defaults({"slice": "1", "astra": "1"}))
	_load(Manifest.ASTRA_PATH)
	var sheet := Manifest.character("npc:merchant")
	_check(Manifest.summary().errors.is_empty(), "no load errors " + str(Manifest.summary().errors))
	_check(not sheet.is_empty(), "the merchant's walk sheet is loaded")
	if sheet.is_empty():
		quit(1)
		return
	_check(sheet.frame == Vector2i(16, 24) and int(sheet.frames) == 4 and float(sheet.fps) == 8.0, "16x24 frames, 4 across, 8 fps")
	_check(sheet.texture.get_size() == Vector2(256, 384) and int(sheet.texel_scale) == 4, "256x384 texels at 4 per pixel")
	_check(Manifest.character("npc:gardener").is_empty(), "residents without a sheet have none")
	_check(not Manifest.astra_kept().any(func(k: String) -> bool: return k.begins_with("characters.")), "no earlier walk was covered")
	# Village life props: three pictures at 2 texels per pixel, places only (no slot, no wall box).
	for prop: Array in [["life:herbLogs", Vector2(32, 26)], ["life:repairTray", Vector2(29, 17)], ["life:linenJars", Vector2(23, 22)]]:
		var place := Manifest.place(prop[0])
		_check(not place.is_empty() and place.size == prop[1], "%s is loaded at %s logical px (%s)" % [prop[0], prop[1], place.get("size")])
	var standing := WorldSprites.art("npc:merchant")
	_check(standing != null and WorldSprites.logical_size(standing) == Vector2(16, 24), "the standing picture is the same 16x24 size")

	# A wrong sheet (frames of the wrong size) is refused alone; the rest of the catalog still loads.
	DirAccess.make_dir_recursive_absolute(TEMP)
	(sheet.texture.get_image() as Image).save_png(TEMP.path_join("walk.png"))
	var bad := {"characters": {"npc:smith": {"file": "walk.png", "texel_scale": 4, "frame": [16, 32], "frames": 4, "fps": 8},
		"player": {"file": "walk.png", "texel_scale": 4, "frame": [16, 24], "frames": 4, "fps": 8}}}
	var f := FileAccess.open(TEMP.path_join("catalog.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(bad))
	f.close()
	_load(TEMP.path_join("catalog.json"))
	_check(Manifest.character("npc:smith").is_empty(), "a sheet of the wrong size is refused")
	_check(Manifest.summary().errors.any(func(e: String) -> bool: return e.begins_with("characters.npc:smith")), "and named in the errors")
	_check(not Manifest.character("player").has("texel_scale") or Manifest.character("player").get("file") != "walk.png", "the catalog cannot replace the player")
	_load(Manifest.ASTRA_PATH)

	# The layer: a frame while moving, the standing picture while still.
	var layer: Node2D = Layer.new()
	root.add_child(layer)
	layer.view = [{"id": "merchant", "at": Vector2(10, 10)}, {"id": "gardener", "at": Vector2(5, 5)}]
	layer._track_motion()
	_check(layer.walk_frame("merchant").is_empty(), "first sight: standing picture")
	for step: Array in [[Vector2(10.2, 10), "right", 2], [Vector2(10.0, 10), "left", 1], [Vector2(10.0, 10.3), "down", 0], [Vector2(10.0, 10.1), "up", 3]]:
		layer.view = [{"id": "merchant", "at": step[0]}, {"id": "gardener", "at": Vector2(5, 5)}]
		layer._track_motion()
		var frame: Dictionary = layer.walk_frame("merchant")
		_check(layer.facing.merchant == step[1] and frame.get("row", -1) == step[2], "moving %s: row %d (%s)" % [step[1], step[2], frame])
	var columns := {}
	for t in 8:
		layer._clock = t / 8.0
		columns[layer.walk_frame("merchant").column] = true
	_check(columns.size() == 4, "all four frames play in a second at 8 fps")
	_check(layer.walk_frame("gardener").is_empty(), "no sheet: no walk frame")
	layer._track_motion()
	_check(layer.walk_frame("merchant").is_empty(), "standing still again: the standing picture")
	layer.view = [{"id": "merchant", "at": Vector2(40, 40)}]
	layer._track_motion()
	_check(layer.walk_frame("merchant").is_empty(), "a jump (a new place in the day) is not a walk")
	# Ground point: the frame's bottom row and centre are the standing picture's.
	standing = WorldSprites.art("npc:merchant")
	var at := Vector2(321, 207)
	var corner := Vector2(roundf(at.x - 8.0), roundf(at.y - 24.0 + WorldSprites.ANCHOR.npc))
	_check(corner == WorldSprites.origin(standing, at, WorldSprites.ANCHOR.npc), "walk frame and standing picture share the ground point")
	layer.queue_free()

	if _failures == 0:
		print("RESIDENT WALK PASS (%d checks)" % _checks)
	quit(0 if _failures == 0 else 1)

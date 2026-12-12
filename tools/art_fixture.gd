extends SceneTree
## Temporary QA pictures for the art slots (NOT final art, never to be merged as game art).
##   godot --headless --path . --script res://tools/art_fixture.gd -- <sprites_dir> <tiles_dir>
## Writes plain stand-in pictures so a build can show that replacement slots work end to end:
##   stop__frost.png  48x40  a blocky snowy lodge (roof, wall, door, a lit window)
##   npc__ui.png      12x20  a pale block figure with a blue ribbon
##   ground__frost.png 64x96 snow ground, 6 tile rows x 4 looks; rows 3 and 5 (rock, edge) dark ice
## Each picture has a magenta pixel in its top-left corner so a fixture is easy to spot in a screenshot.
## Only writes into the two folders given; refuses to run without them. Prints "ART FIXTURE WRITTEN".

const MARK := Color("#ff00ff")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		printerr("usage: -- <sprites_dir> <tiles_dir>")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(args[0])
	DirAccess.make_dir_recursive_absolute(args[1])
	_save(_lodge(), args[0].path_join("stop__frost.png"))
	_save(_ui(), args[0].path_join("npc__ui.png"))
	_save(_snow(), args[1].path_join("ground__frost.png"))
	print("ART FIXTURE WRITTEN")
	quit(0)


func _save(image: Image, path: String) -> void:
	image.set_pixel(0, 0, MARK)
	var err := image.save_png(path)
	if err != OK:
		printerr("could not write " + path)


func _lodge() -> Image:
	var im := Image.create_empty(48, 40, false, Image.FORMAT_RGBA8)
	im.fill_rect(Rect2i(6, 18, 36, 22), Color("#7a5a44"))   # log wall
	im.fill_rect(Rect2i(2, 8, 44, 12), Color("#eef4f8"))    # snowy roof
	im.fill_rect(Rect2i(4, 18, 40, 2), Color("#c9d7e0"))    # roof edge shadow
	im.fill_rect(Rect2i(20, 26, 8, 14), Color("#4a3426"))   # door
	im.fill_rect(Rect2i(10, 24, 6, 6), Color("#ffd27a"))    # lit window
	im.fill_rect(Rect2i(32, 24, 6, 6), Color("#ffd27a"))
	im.fill_rect(Rect2i(34, 2, 4, 8), Color("#5b4a40"))     # chimney
	return im


func _ui() -> Image:
	var im := Image.create_empty(12, 20, false, Image.FORMAT_RGBA8)
	im.fill_rect(Rect2i(2, 9, 8, 10), Color("#d9d2e6"))
	im.fill_rect(Rect2i(3, 2, 6, 7), Color("#f0d6c0"))
	im.fill_rect(Rect2i(8, 1, 3, 3), Color("#8fb8d8"))
	return im


func _snow() -> Image:
	var im := Image.create_empty(64, 96, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for row in 6:
		var solid := row == 2 or row == 4
		var base := Color("#5f7280") if solid else Color("#eef3f7") if row != 5 else Color("#d8d0c0")
		for look in 4:
			var cell := Rect2i(look * 16, row * 16, 16, 16)
			im.fill_rect(cell, base)
			for i in 6 + look * 2:
				var p := cell.position + Vector2i(rng.randi_range(0, 15), rng.randi_range(0, 15))
				im.set_pixelv(p, base.darkened(0.12) if not solid else base.lightened(0.25))
	return im

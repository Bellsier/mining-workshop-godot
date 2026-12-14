extends RefCounted
## GRAPHICS LAB (branch claude/graphics-play-lab): a separate, playable comparison build of the real game,
## limited to the workshop and the forest next to it. Experimental; not final art; never merged as it is.
## Opened with "--gfx-lab" after "--" on desktop, or "?lab=1" on the web. Without it nothing here changes the
## game: density 1, camera zoom 1, no figure, no overlay, saves as before.
##
## Options (desktop "--name=value" after "--", web "?name=value"):
##   gfx=A|B|C            render resolution. A: drawn at 480x270, then enlarged (the current game).
##                        B / C: drawn at the window's own resolution ("canvas_items" stretch), the painted
##                        ground at 2 / 3 texels per logical pixel. Default B.
##   zoom=48|72|96        CAMERA: on-screen height (px) of a 24-px-tall person in a 960x540 window: camera zoom
##                        1, 1.5 or 2. The whole world gets bigger (less of it in view). Default 48.
##   size=48|64|72|96     PICTURE: the person's drawn height at camera zoom 1 in 960x540 (24 / 32 / 36 / 48
##                        logical px). Only the picture changes: same feet, same Feet box, same view. Default 48.
##                        On screen the person is size x zoom / 48 px (zoom=72 size=48 and zoom=48 size=72 are
##                        both 72 px, but the first also enlarges the world and the second does not).
##   art=on|r1|off        on: the designer's environment hand-off, round 2 (art/lab/workshop-forest-r2: ground
##                        variants, paths, the round yard, 6 tree species, rocks, understory, work props, iron and
##                        coal looks); r1: the first hand-off (art/lab/workshop-forest, as on 622e8ac); off: the
##                        current pictures. Default on.
##   char=artisan|player  the person: the temporary brown-haired artisan (a size marker only, NOT the protagonist,
##                        not approved) or the game's own 16x24 protagonist sheet, drawn at the same size option.
##                        Default artisan. Neither is changed; no new protagonist is made here.
##   base=slot|large      the workshop picture: the 128x116 slot (64x58 logical) or the 152x138 visual candidate
##                        (76x69), on the same ground point. Its wall box, door and feet line never change.
##   yard=round|square    round: the 6 workshop-specific cells (round apron, curved west approach); square: the
##                        generic yard edges and corners. Default round.
##   filter=nearest|linear  texture filter for every canvas item. Default nearest.
##   light=on|off         the world's light layer (dark, lamps, glow). Default on.
## In the lab F2 cycles zoom, F6 the picture size, F3 the filter, F4 the light, F5 hides the info panel,
## F7 the person (artisan / protagonist sheet), F8 the workshop (slot / large), F9 the yard (round / square).
##
## Never changed by any option: the world's logical size and coordinates, hitboxes, movement speed and paths,
## building proportions, sprite ground points (anchors) and the draw order by feet. A larger zoom only shows
## less of the world, bigger.
##
## The lab never saves: the workshop runs with persistence off (no save file, no browser save store, no model
## setting is read), so saveVersion 1, slot:main and slot:preview-1024 are never touched. The NPC model is off.

const GFX := {"A": 1, "B": 2, "C": 3}
const ZOOMS := [48, 72, 96]
## Picture sizes (the person's drawn height at camera zoom 1 in 960x540). With camera 72 (x1.5), 48 and 64 are
## the designer's 72 px and 96 px comparison figures on screen.
const SIZES := [48, 64, 72, 96]
## A person is 24 logical px tall; in a 960x540 window (2 screen px per logical px at zoom 1) that is 48 px.
const PERSON_HEIGHT := 24.0
const BASE_VIEW := Vector2i(480, 270)
## Walkable area around the base, in world units (64 px each): the workshop and the forest next to it.
const AREA_HALF := Vector2(16, 10)
## The lab's own world, made in memory at start and never saved: the main world with a fixed layout and the
## tunnel open, because the forest, mine props and grass beside the workshop only appear with the tunnel open
## (WorldTerrain.scenery_for). Within AREA_HALF of the base: 15 big and 4 sparse trees, rocks, grass.
const LAB_SEED := 42
## Temporary 7.5-head figure (the spike's silhouette): logical size, feet at the bottom centre.
const FIGURE := Vector2(10, 24)

static var _options := {}
static var _parsed := false
static var _cache := {}
## Settings the player changed in the lab (F2-F4); they start from the options.
static var zoom_px := 0
static var size_px := 48
static var filter := ""
static var light := true
static var char_mode := "artisan"
static var base_mode := "slot"
static var yard_mode := "round"

static func _parse() -> void:
	if _parsed:
		return
	_parsed = true
	var found := {}
	for arg in OS.get_cmdline_user_args():
		if arg == "--gfx-lab":
			found["lab"] = "1"
		elif arg.begins_with("--") and arg.contains("="):
			var pair := arg.trim_prefix("--").split("=", true, 1)
			found[pair[0]] = pair[1]
	if OS.has_feature("web"):
		var query: Variant = JavaScriptBridge.eval("location.search", true)
		for part in str(query).trim_prefix("?").split("&", false):
			var pair := part.split("=", true, 1)
			found[pair[0].uri_decode()] = pair[1].uri_decode() if pair.size() > 1 else ""
	if found.get("lab", "") != "1":
		return
	_options = found
	_read(found)

static func _read(options: Dictionary) -> void:
	zoom_px = int(options.get("zoom", "48")) if int(options.get("zoom", "48")) in ZOOMS else 48
	size_px = int(options.get("size", "48")) if int(options.get("size", "48")) in SIZES else 48
	filter = "linear" if options.get("filter", "") == "linear" else "nearest"
	light = options.get("light", "on") != "off"
	char_mode = "player" if options.get("char", "") == "player" else "artisan"
	base_mode = "large" if options.get("base", "") == "large" else "slot"
	yard_mode = "square" if options.get("yard", "") == "square" else "round"

## Tests set the options directly (an empty dictionary turns the lab off).
static func configure(options: Dictionary) -> void:
	_parsed = false
	_options = {}
	_parsed = true
	Sprites.lab_variant = Callable()
	if options.get("lab", "") != "1":
		zoom_px = 0
		return
	_options = options
	_read(options)
	_cache.clear()

static func active() -> bool:
	_parse()
	return not _options.is_empty()

## Whether the hand-off art is read (art=off: the current pictures, for comparison).
static func art_on() -> bool:
	return active() and str(_options.get("art", "on")) != "off"

## Which manifest the game reads in the lab ("" = the default chain: round 2, then round 1).
static func manifest_path() -> String:
	return ArtManifest.HANDOFF_PATH if str(_options.get("art", "on")) == "r1" else ""

static func gfx() -> String:
	if not active():
		return "-"
	var chosen := str(_options.get("gfx", "B")).to_upper()
	return chosen if GFX.has(chosen) else "B"

## Texels per logical pixel of the painted ground (1 outside the lab).
static func density() -> int:
	return int(GFX.get(gfx(), 1))

static func camera_zoom() -> float:
	return zoom_px / 48.0 if active() else 1.0

static func lab_world() -> Dictionary:
	var world: RefCounted = preload("res://scripts/world/world_state.gd").new_game(LAB_SEED)
	world.tunnel_unlocked = true
	return world.to_dict()

## Window and canvas settings, before the first scene: B / C render at the window's resolution.
static func apply(window: Window) -> void:
	if not active():
		return
	if density() > 1:
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		window.content_scale_size = BASE_VIEW
	apply_filter(window)

static func apply_filter(viewport: Viewport) -> void:
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR \
		if filter == "linear" else Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST

## The lab's walkable rectangle in world pixels.
static func area_px(base_units: Vector2, unit: float) -> Rect2:
	return Rect2((base_units - AREA_HALF) * unit, AREA_HALF * 2.0 * unit)

## Adds the lab's walls, camera zoom and info panel to the world map (only in the lab).
static func setup_world(map: Node2D, player: Node2D, base_units: Vector2, unit: float) -> void:
	if not active() or player == null:
		return
	if map.has_node("LabWalls"):
		apply_camera(player)
		return
	var area := area_px(base_units, unit)
	var walls := StaticBody2D.new()
	walls.name = "LabWalls"
	var t := 32.0
	for r: Rect2 in [Rect2(area.position.x - t, area.position.y - t, area.size.x + 2 * t, t),
			Rect2(area.position.x - t, area.end.y, area.size.x + 2 * t, t),
			Rect2(area.position.x - t, area.position.y, t, area.size.y),
			Rect2(area.end.x, area.position.y, t, area.size.y)]:
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = r.size
		shape.shape = box
		shape.position = r.get_center()
		walls.add_child(shape)
	map.add_child(walls)
	_add_art(map, area)
	apply_base(map)
	map.objects.lab_person = person_logical()
	apply_camera(player)
	var panel: CanvasLayer = load("res://scripts/lab/lab_panel.gd").new()
	panel.name = "LabPanel"
	panel.map = map
	map.add_child(panel)

## The hand-off ground, decoration and canopy layers (rebuilt when the yard option changes).
static func _add_art(map: Node2D, area: Rect2) -> void:
	var ground: Node2D = null
	if ArtManifest.has_terrain():
		ground = load("res://scripts/lab/lab_ground.gd").new()
		ground.name = "LabGround"
		ground.map = map
		ground.area = area
		ground.yard_mode = yard_mode
		var parent := map.get_parent()
		parent.add_child(ground)
		parent.move_child(ground, map.ground.get_index() + 1)
		map.objects.lab_ground = true
		map.objects.queue_redraw()
		if ArtManifest.is_env():
			# Round 2: each tree its species, each rock and grass tuft a variant; decoration stands in ground order.
			Sprites.lab_variant = LabGroundScript.variant
			map.objects.lab_standing = ground.standing_in
			map.queue_redraw()
	if (ArtManifest.is_env() or not ArtManifest.layer("tree-canopy").is_empty()) and map.get("objects") != null:
		var canopy: Node2D = load("res://scripts/lab/lab_canopy.gd").new()
		canopy.name = "LabCanopy"
		canopy.map = map
		canopy.ground = ground
		map.objects.add_child(canopy)
		map.objects.move_child(canopy, map.objects.buildings_front.get_index() + 1)

static func rebuild_art(map: Node2D) -> void:
	var parent := map.get_parent()
	for node: Node in [parent.get_node_or_null("LabGround"), map.get_node_or_null("Objects/LabCanopy")]:
		if node != null:
			node.get_parent().remove_child(node)
			node.queue_free()
	map.objects.lab_standing = Callable()
	_add_art(map, area_px(Vector2(map.state.base), map.UNIT))

## The player's picture in the lab: the manifest's "player" sheet (4 directions, same animation names, drawn at
## 24-32 logical px tall with the feet on the same spot), or "?person=figure" for the spike's static figure, or
## the current 16x24 sheet. Collision (the Feet box) is never touched.
static func dress_player(player: Node2D) -> void:
	if not active() or player == null:
		return
	var sprite := player.get_node_or_null("Sprite") as AnimatedSprite2D
	if sprite == null:
		return
	if not sprite.has_meta("lab_own"):
		# The game's own protagonist sheet, kept for char=player (F7).
		sprite.set_meta("lab_own", [sprite.sprite_frames, sprite.offset, sprite.centered, sprite.texture_filter])
	var sheet := ArtManifest.character("player")
	if sheet.get("atlas", false) and char_mode == "player":
		var own: Array = sprite.get_meta("lab_own")
		sprite.sprite_frames = own[0]
		sprite.offset = own[1]
		sprite.centered = own[2]
		sprite.texture_filter = own[3]
		sprite.set_meta("lab_art", "protagonist 16x24 sheet (game's own)")
		apply_size(player)
		sprite.play("idle_down")
		_foot_shadow(player)
	elif sheet.get("atlas", false):
		sprite.sprite_frames = ArtManifest.sprite_frames("player")
		sprite.centered = false
		sprite.offset = -(sheet.pivot as Vector2)
		# The 192-px drawing is shown 2-8x smaller: smooth it with mipmaps, whatever the world's filter.
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sprite.set_meta("lab_art", "temporary artisan (size marker, not the protagonist) %s" % sheet.file)
		apply_size(player)
		sprite.play("idle_down")
		_foot_shadow(player)
	elif not sheet.is_empty():
		var scale := int(sheet.texel_scale)
		sprite.sprite_frames = ArtManifest.sprite_frames("player")
		sprite.scale = Vector2.ONE / scale
		sprite.offset = Vector2(0, -sheet.frame.y * scale / 2.0)
		sprite.set_meta("lab_art", "manifest %s (%dx)" % [sheet.file, scale])
		sprite.play("idle_down")
	elif str(_options.get("person", "")) == "figure":
		var frames := SpriteFrames.new()
		frames.remove_animation("default")
		var tex := figure("player")
		for dir in ["down", "left", "right", "up"]:
			for anim in ["walk_" + dir, "idle_" + dir]:
				frames.add_animation(anim)
				frames.add_frame(anim, tex)
		sprite.sprite_frames = frames
		sprite.scale = Vector2.ONE / density()
		sprite.offset = Vector2(0, -FIGURE.y * density() / 2.0)
		sprite.set_meta("lab_art", "temporary figure (static)")
		sprite.play("idle_down")

static func _foot_shadow(player: Node2D) -> void:
	var foot := ArtManifest.layer("shadow-foot")
	if foot.is_empty() or player.has_node("LabShadow"):
		return
	var shadow := Sprite2D.new()
	shadow.name = "LabShadow"
	shadow.texture = foot.texture
	shadow.centered = false
	shadow.scale = foot.size / Vector2(foot.texture.get_size())
	shadow.offset = -foot.pivot / shadow.scale
	player.add_child(shadow)
	player.move_child(shadow, 0)

## The person's drawn height (size option): the artisan's 192-px drawing or the protagonist's 24-px sheet scaled
## to it. Collision and feet never change.
static func apply_size(player: Node2D) -> void:
	var sprite := player.get_node_or_null("Sprite") as AnimatedSprite2D
	var sheet := ArtManifest.character("player")
	if sprite == null or not sheet.get("atlas", false):
		return
	var painted := PERSON_HEIGHT if char_mode == "player" else float(sheet.painted)
	sprite.scale = Vector2.ONE * (person_logical() / painted)
	var map := player.get_parent().get_node_or_null("World") if player.get_parent() != null else null
	if map != null and map.get("objects") != null:
		map.objects.lab_person = person_logical()

## The person's drawn height in logical px: the size option with the hand-off art, else 24.
static func person_logical() -> float:
	return size_px / 2.0 if ArtManifest.character("player").get("atlas", false) else PERSON_HEIGHT

## The workshop picture (base option): the slot picture, or the larger visual candidate on the same ground point.
static func apply_base(map: Node2D) -> void:
	if map.get("objects") == null:
		return
	var large := ArtManifest.layer("base-visual-study") if base_mode == "large" else {}
	map.objects.lab_base = large
	map.objects._draw_key = ""
	map.objects._refresh()

static func apply_camera(player: Node2D) -> void:
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam != null:
		cam.zoom = Vector2.ONE * camera_zoom()
		cam.reset_smoothing()

## Draws a person without a picture (npc:<id>) as the temporary figure, in the lab only.
static func draw_temp_person(canvas: CanvasItem, key: String, feet: Vector2) -> bool:
	if not active() or not key.begins_with("npc:"):
		return false
	var palette := key.trim_prefix("npc:")
	canvas.draw_texture_rect(figure(palette), Rect2(feet - Vector2(FIGURE.x / 2.0, FIGURE.y), FIGURE), false)
	return true

## The temporary 7.5-head figure at the lab's density (from the graphics spike; a throwaway shape).
static func figure(palette := "player") -> Texture2D:
	var d := density()
	var key := "%s:%d" % [palette, d]
	if _cache.has(key):
		return _cache[key]
	var colors: Dictionary = {
		"player": {"hair": Color8(70, 48, 36), "skin": Color8(222, 186, 150), "coat": Color8(64, 98, 140),
			"legs": Color8(58, 54, 66), "boots": Color8(84, 58, 40), "line": Color8(26, 22, 30)},
		"guide": {"hair": Color("#7c604a"), "skin": Color("#dec1a2"), "coat": Color("#577e79"),
			"legs": Color8(70, 74, 70), "boots": Color8(90, 70, 52), "line": Color8(26, 24, 28)},
		"ui": {"hair": Color("#e8e4ef"), "skin": Color("#f0d6c0"), "coat": Color("#d9d2e6"),
			"legs": Color8(120, 136, 168), "boots": Color8(96, 84, 100), "line": Color8(40, 36, 52)},
	}.get(palette, {"hair": Color8(90, 80, 70), "skin": Color8(222, 186, 150), "coat": Color8(120, 120, 120),
		"legs": Color8(70, 70, 70), "boots": Color8(80, 60, 50), "line": Color8(30, 30, 30)})
	var w := int(FIGURE.x) * d
	var h := int(FIGURE.y) * d
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var filled := {}
	for py in h:
		for px in w:
			var x := (px + 0.5) / d - FIGURE.x / 2.0
			var y := (py + 0.5) / d
			var part := ""
			if Vector2(x / 1.25, (y - 1.75) / 1.6).length() <= 1.0:
				part = "hair" if y < 1.35 or absf(x) > 1.0 else "skin"
			elif y >= 3.2 and y < 3.9 and absf(x) <= 0.45:
				part = "skin"
			elif y >= 3.9 and y < 11.4:
				var half := lerpf(2.3, 1.6, (y - 3.9) / 7.5)
				if absf(x) <= half:
					part = "coat"
				elif absf(x) <= half + 0.85 and y < 10.6:
					part = "coat" if y < 9.8 else "skin"
			elif y >= 11.4 and y < 22.6 and absf(x) <= 1.6 and absf(x) >= 0.18:
				part = "legs"
			elif y >= 22.6 and y <= 24.0 and absf(x) <= 1.85 and absf(x) >= 0.12:
				part = "boots"
			if not part.is_empty():
				filled[Vector2i(px, py)] = part
	for at: Vector2i in filled:
		var edge := false
		for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not filled.has(at + n):
				edge = true
		img.set_pixelv(at, colors.line if edge else colors[filled[at]])
	var texture := ImageTexture.create_from_image(img)
	_cache[key] = texture
	return texture

## Numbers for the info panel and the browser QA hook.
static func report(map: Node) -> Dictionary:
	var player := map.get("player") as Node2D if map != null else null
	var cam := player.get_node_or_null("Camera2D") as Camera2D if player != null else null
	var sprite := player.get_node_or_null("Sprite") as Node2D if player != null else null
	var person := person_logical() * (cam.zoom.y if cam != null else 1.0)
	var window := map.get_window() if map != null else null
	# Screen px per logical px: the window's stretch (2 in 960x540, 1.18 in 568x320), A, B and C alike.
	var screen_per_logical := 1.0
	if window != null:
		var shown := window.get_visible_rect().size
		screen_per_logical = minf(window.get_size().x / shown.x, window.get_size().y / shown.y) if shown.x > 0 else 1.0
	return {
		"active": active(), "gfx": gfx(), "density": density(), "zoom_px": zoom_px, "size_px": size_px,
		"person_logical": person_logical(), "art": art_on(),
		"lab_ground": map.get_parent().has_node("LabGround") if map != null else false,
		"lab_canopy": map.has_node("Objects/LabCanopy") if map != null else false,
		"ground_cells": map.get_parent().get_node("LabGround").summary() if map != null and map.get_parent().has_node("LabGround") else {},
		"canopies": [map.get_node("Objects/LabCanopy").drawn, map.get_node("Objects/LabCanopy").faded] if map != null and map.has_node("Objects/LabCanopy") else [],
		"char": char_mode, "base": base_mode, "yard": yard_mode,
		"base_rect": _base_rect(map), "player_behind": map.objects.player_behind() if map != null and map.get("objects") != null else false,
		"camera_zoom": cam.zoom.x if cam != null else 0.0, "filter": filter, "light": light,
		"person_screen_px": roundf(person * screen_per_logical * 10.0) / 10.0,
		"window": [window.size.x, window.size.y] if window != null else [],
		"render": "window" if density() > 1 else "480x270",
		"fps": Engine.get_frames_per_second(),
		"static_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"texture_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"video_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"player": [player.global_position.x, player.global_position.y] if player != null else [],
		"player_art": str(sprite.get_meta("lab_art", "current 16x24 (temporary)")) if sprite != null else "",
		"manifest": ArtManifest.summary(),
		"temporary_art": ArtManifest.summary().get("temporary", true),
	}

static func _base_rect(map: Node) -> Array:
	if map == null or map.get("objects") == null or map.objects._occluders.is_empty():
		return []
	for o: Dictionary in map.objects._occluders:
		if str(o.name[1]) == "공방":
			var r: Rect2 = o.rect
			return [r.position.x, r.position.y, r.size.x, r.size.y, o.foot]
	return []

const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const Sprites := preload("res://scripts/world/world_sprites.gd")
const LabGroundScript := preload("res://scripts/lab/lab_ground.gd")



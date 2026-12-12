extends RefCounted
## GRAPHICS SCALE SPIKE ONLY (branch claude/graphics-scale-spike; never merged, not final art).
## Renders the same game at a higher internal resolution without moving anything: world coordinates,
## camera view, collision, saves and HUD layout stay in the 480x270 logical space; only the pixels drawn
## per logical pixel change.
##   A  480x270  x1  (current)   tiles 16 texels, a character 24 texels tall
##   B  960x540  x2              tiles 32 texels, a character 48 texels tall
##   C  1440x810 x3              tiles 48 texels, a character 72 texels tall
## Chosen by "--gfx=A|B|C" after "--" on desktop, or "?gfx=A|B|C" on the web. Without it nothing changes.
## With any choice the player and Ui are drawn as a plain 7.5-head-tall silhouette at that density, so the
## three can be compared on the same scene. The silhouette is a throwaway shape, not a style proposal.

const BASE := Vector2i(480, 270)
const FACTORS := {"A": 1, "B": 2, "C": 3}
## Logical size of the silhouette: as tall as the current 16x24 player frame, feet at the origin.
const FIGURE := Vector2(10, 24)

static var _mode := ""
static var _cache := {}

static func mode() -> String:
	if _mode.is_empty():
		var chosen := ""
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--gfx="):
				chosen = arg.trim_prefix("--gfx=").to_upper()
		if OS.has_feature("web"):
			var value: Variant = JavaScriptBridge.eval("new URLSearchParams(location.search).get('gfx') || ''", true)
			chosen = str(value).to_upper()
		_mode = chosen if FACTORS.has(chosen) else "-"
	return _mode

static func active() -> bool:
	return mode() != "-"

static func factor() -> int:
	return int(FACTORS.get(mode(), 1))

## Logical space unchanged (480x270, aspect "expand"). A keeps the project's "viewport" stretch: drawn at
## 480x270, then enlarged. B and C draw at the window's own resolution ("canvas_items" stretch), so art with
## 2x / 3x texels keeps its detail. Godot's "viewport" stretch cannot do this: there content_scale_factor
## divides the internal size (960x540 with factor 2 still renders 480x270). In a 960x540 window B's internal
## resolution is exactly 960x540, in a 1440x810 window C's is exactly 1440x810.
static func apply(window: Window) -> void:
	if not active() or factor() == 1:
		return
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_size = BASE

## The 7.5-head figure at the active density: hair, skin, coat, trousers, boots, with a dark outline.
static func figure(palette := "player") -> Texture2D:
	var d := factor()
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
	}[palette]
	var w := int(FIGURE.x) * d
	var h := int(FIGURE.y) * d
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var part := func(px: int, py: int) -> String:
		# Texel centre in logical units (0..10 x 0..24); head = 24 / 7.5 = 3.2 units.
		var x := (px + 0.5) / d - FIGURE.x / 2.0
		var y := (py + 0.5) / d
		var head := 3.2
		if Vector2(x / 1.25, (y - 1.75) / 1.6).length() <= 1.0:
			return "hair" if y < 1.35 or absf(x) > 1.0 else "skin"
		if y >= 3.2 and y < 3.9 and absf(x) <= 0.45:
			return "skin"
		if y >= 3.9 and y < 11.4:
			var t := (y - 3.9) / 7.5
			var half := lerpf(2.3, 1.6, t)
			if absf(x) <= half:
				return "coat"
			if absf(x) <= half + 0.85 and y < 10.6:
				return "coat" if y < 9.8 else "skin"
		if y >= 11.4 and y < 22.6 and absf(x) <= 1.6 and absf(x) >= 0.18:
			return "legs"
		if y >= 22.6 and y <= 24.0 and absf(x) <= 1.85 and absf(x) >= 0.12:
			return "boots"
		return ""
	var filled := {}
	for py in h:
		for px in w:
			var name: String = part.call(px, py)
			if not name.is_empty():
				filled[Vector2i(px, py)] = name
	for at: Vector2i in filled:
		var edge := false
		for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not filled.has(at + n):
				edge = true
		img.set_pixelv(at, colors.line if edge else colors[filled[at]])
	var texture := ImageTexture.create_from_image(img)
	_cache[key] = texture
	return texture

## Replaces the player's frames with the figure (feet stay on the same spot, collision untouched).
static func dress_player(player: Node2D) -> void:
	if not active() or player == null or player.has_node("SpikeFigure"):
		return
	var sprite := player.get_node_or_null("Sprite") as CanvasItem
	if sprite != null:
		sprite.visible = false
	var figure_sprite := Sprite2D.new()
	figure_sprite.name = "SpikeFigure"
	figure_sprite.texture = figure("player")
	figure_sprite.centered = false
	figure_sprite.scale = Vector2.ONE / factor()
	figure_sprite.position = Vector2(-FIGURE.x / 2.0, -FIGURE.y)
	player.add_child(figure_sprite)

## Draws Ui as the figure into a canvas item's _draw, feet at `feet` (logical pixels).
static func draw_figure(canvas: CanvasItem, feet: Vector2, palette := "ui") -> void:
	canvas.draw_texture_rect(figure(palette), Rect2(feet - Vector2(FIGURE.x / 2.0, FIGURE.y), FIGURE), false)

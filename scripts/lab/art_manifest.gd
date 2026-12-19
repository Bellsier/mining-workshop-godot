extends RefCounted
## GRAPHICS LAB art manifest: the list of finished pictures the lab draws instead of the painted ones.
## Read only in the lab (game.gd calls load_manifest), from res://art/lab/manifest.json, or on desktop from
## "--lab-manifest=<path>". Outside the lab nothing is read and every lookup is empty.
## The full acceptance rules are in docs/art/gfx-lab.md. In short:
##   {
##     "format": "mining-workshop-art-manifest", "version": 1,
##     "temporary": true,                 # required; the lab shows "임시 그림" while any manifest says so
##     "sprites":    {"<slot key>": {"file": "base.png", "texel_scale": 2}},
##     "characters": {"player": {"file": "player.png", "texel_scale": 2, "frame": [16, 24], "frames": 4, "fps": 8}},
##     "ground":     {"ground": {"file": "ground.png", "texel_scale": 2}}
##   }
## texel_scale = texels per logical pixel (1-4). Pictures are always drawn at their logical size (pixels /
## texel_scale), at the slot's fixed ground point, so coordinates, hitboxes, anchors and draw order never change.
## A wrong entry is left out (the painted picture stays) and listed in summary().errors; it never breaks the map.

const FORMAT := "mining-workshop-art-manifest"
const DEFAULT_PATH := "res://art/lab/manifest.json"
## The graphics owner's hand-off (schemaVersion 1, "workshop-forest-assets-spike"), copied unchanged; read when
## there is no DEFAULT_PATH manifest. See _load_handoff.
const HANDOFF_PATH := "res://art/lab/workshop-forest/manifest.json"
## The designer's environment hand-off, round 2 ("workshop-forest-environment-r2", schemaVersion 1 with terrain
## groups and per-asset layers), copied unchanged; read first when there is no DEFAULT_PATH manifest. Its
## protagonist walk was withheld, so the temporary artisan atlas still comes from HANDOFF_PATH. See _load_env.
const ENV_PATH := "res://art/lab/workshop-forest-r2/manifest.json"
## Environment assets that fill an existing slot (same ground point, same collision and interaction).
const ENV_SLOTS := {"base": "base", "iron-sample": "ore:iron:discovered", "coal-sample": "ore:coal:discovered",
	"spruce-trunk": "prop:bigTree", "birch-trunk": "prop:sparseTree", "rounded-rock": "prop:rock"}
const ENV_ANCHORS := {"base": 4, "ore": 6, "prop": 2}
## Hand-off ids that fill an existing slot (drawn through world_sprites.gd at the slot's ground point).
const HANDOFF_SLOTS := {"base": ["base"], "rock": ["prop:rock"], "tree-trunk": ["prop:bigTree", "prop:sparseTree"]}
const PATH_LINKS := "nesw"
const KEY := "^(base|house|prop:[a-zA-Z0-9_]+|ore:[a-zA-Z0-9_:]+|npc:[a-z0-9_]+|stop:[a-z0-9_]+)$"
## Logical size rules per sprite kind: exact sizes keep building proportions; others have a maximum.
const EXACT := {"base": Vector2i(64, 58), "house": Vector2i(72, 58)}
const MAX := {"stop": Vector2i(48, 48), "npc": Vector2i(32, 32), "prop": Vector2i(64, 64), "ore": Vector2i(32, 32)}
const GROUND := Vector2i(64, 96)
const DIRECTIONS := ["down", "left", "right", "up"]

static var _path := ""
static var _temporary := true
static var _sprites := {}
static var _characters := {}
static var _ground := {}
static var _errors: Array[String] = []
static var _loaded := false
## From the hand-off only: ground cells, the tree canopy, contact shadows ({texture, size, pivot} in logical px).
static var _terrain := {}
static var _layers := {}
## Environment hand-off only: terrain ids by group (grass-edge-v2, lab-15-masks, generic-apron, ...).
static var _groups := {}
static var _env := false

## Reads a manifest (or none). Returns the number of usable entries.
static func load_manifest(path := "") -> int:
	clear()
	if path.is_empty():
		path = DEFAULT_PATH
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--lab-manifest="):
				path = arg.trim_prefix("--lab-manifest=")
	if path == DEFAULT_PATH and not FileAccess.file_exists(path):
		path = ENV_PATH if FileAccess.file_exists(ENV_PATH) else HANDOFF_PATH
	_path = path
	if not FileAccess.file_exists(path):
		return 0
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		_errors.append("manifest is not a JSON object")
		return 0
	var m: Dictionary = parsed
	if int(m.get("schemaVersion", 0)) == 1 and m.get("animation") is Dictionary:
		return _load_handoff(m, path.get_base_dir())
	if int(m.get("schemaVersion", 0)) == 1 and m.get("terrain") is Array and m.get("assets") is Array:
		return _load_env(m, path.get_base_dir())
	if m.get("format") != FORMAT or int(m.get("version", 0)) != 1:
		_errors.append("format must be \"%s\", version 1" % FORMAT)
		return 0
	if not m.get("temporary") is bool:
		_errors.append("\"temporary\" (true or false) is required")
		return 0
	_loaded = true
	_temporary = m.temporary
	var dir := path.get_base_dir()
	_read_sprites(m, dir)
	_read_ground(m, dir)
	_read_characters(m, dir)
	return _sprites.size() + _ground.size() + _characters.size()

## The "characters" part of a manifest: walk sheets (frames across, rows down/left/right/up), each refused alone.
static func _read_characters(m: Dictionary, dir: String) -> void:
	for key: String in _dict(m.get("characters")):
		var spec := _dict(m.characters[key])
		var entry := _picture(dir, "characters." + key, spec)
		if entry.is_empty():
			continue
		var frame: Array = spec.get("frame", [])
		var frames := int(spec.get("frames", 0))
		var fps := float(spec.get("fps", 8))
		if key != "player" and not key.begins_with("npc:"):
			_errors.append("characters.%s: key must be player or npc:<id>" % key)
			continue
		if frame.size() != 2 or int(frame[0]) < 12 or int(frame[0]) > 32 or int(frame[1]) < 24 or int(frame[1]) > 32:
			_errors.append("characters.%s: frame must be [12-32, 24-32] logical px" % key)
			continue
		if frames < 1 or frames > 8 or fps < 1 or fps > 24:
			_errors.append("characters.%s: frames 1-8 and fps 1-24" % key)
			continue
		var want := Vector2i(int(frame[0]) * frames, int(frame[1]) * DIRECTIONS.size())
		if entry.logical != want:
			_errors.append("characters.%s: sheet must be %s logical px (frames across, rows %s), is %s" % [key, want, DIRECTIONS, entry.logical])
			continue
		entry["frame"] = Vector2i(int(frame[0]), int(frame[1]))
		entry["frames"] = frames
		entry["fps"] = fps
		_characters[key] = entry

## The "sprites" part of a manifest: slot pictures, each refused alone when its key or size is wrong.
static func _read_sprites(m: Dictionary, dir: String) -> void:
	for key: String in _dict(m.get("sprites")):
		var entry := _picture(dir, "sprites." + key, _dict(m.sprites[key]))
		if entry.is_empty():
			continue
		if not RegEx.create_from_string(KEY).search(key):
			_errors.append("sprites.%s: unknown slot key" % key)
			continue
		var kind := key.get_slice(":", 0)
		var logical: Vector2i = entry.logical
		if EXACT.has(kind) and logical != EXACT[kind]:
			_errors.append("sprites.%s: logical size must be %s (is %s)" % [key, EXACT[kind], logical])
			continue
		if MAX.has(kind) and (logical.x > MAX[kind].x or logical.y > MAX[kind].y):
			_errors.append("sprites.%s: logical size at most %s (is %s)" % [key, MAX[kind], logical])
			continue
		_sprites[key] = entry

static func _read_ground(m: Dictionary, dir: String) -> void:
	for key: String in _dict(m.get("ground")):
		var entry := _picture(dir, "ground." + key, _dict(m.ground[key]))
		if entry.is_empty():
			continue
		if not (key == "ground" or key.begins_with("ground__")):
			_errors.append("ground.%s: key must be ground or ground__<zone>" % key)
			continue
		if entry.logical != GROUND:
			_errors.append("ground.%s: logical size must be %s (is %s)" % [key, GROUND, entry.logical])
			continue
		_ground[key] = entry


static func _dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}

## One picture entry: file next to the manifest, texel_scale 1-4, size a whole number of logical pixels.
static func _picture(dir: String, name: String, spec: Dictionary) -> Dictionary:
	var file := str(spec.get("file", ""))
	var scale := int(spec.get("texel_scale", 0))
	if file.is_empty() or not file.ends_with(".png") or file.contains("..") or file.is_absolute_path():
		_errors.append("%s: file must be a .png next to the manifest" % name)
		return {}
	if scale < 1 or scale > 4 or float(spec.get("texel_scale", 0)) != scale:
		_errors.append("%s: texel_scale must be 1, 2, 3 or 4" % name)
		return {}
	var path := dir.path_join(file)
	var image: Image = null
	if ResourceLoader.exists(path):
		var texture := load(path) as Texture2D
		image = texture.get_image() if texture != null else null
	elif FileAccess.file_exists(path):
		image = Image.load_from_file(path)
	if image == null or image.is_empty():
		_errors.append("%s: %s not found or not a PNG" % [name, file])
		return {}
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	if image.get_width() % scale != 0 or image.get_height() % scale != 0:
		_errors.append("%s: %dx%d is not a whole number of logical pixels at texel_scale %d" % [name, image.get_width(), image.get_height(), scale])
		return {}
	return {"file": file, "texel_scale": scale, "image": image, "texture": ImageTexture.create_from_image(image),
		"logical": Vector2i(image.get_width() / scale, image.get_height() / scale)}

## The graphics owner's hand-off manifest (art/lab/workshop-forest/handoff.md), as delivered:
##   coordinates.bPixelsPerLogicalPx = texels per logical px of props and ground (2);
##   assets[]: id, file, pivotImagePx (texels), groundOffsetLogical, existingSlot. base / rock / tree-trunk fill
##     the slots in HANDOFF_SLOTS (bottom-centre pivot + ground offset must equal the slot's anchor, else the
##     entry is refused); tree-canopy is the overhead layer drawn at the trunk's ground point; shadow-* are the
##     contact shadows. workbench / ore-crate / timber have no slot and are not placed (no new collision).
##   terrain[]: grass, dirt, path-<n|e|s|w...> = one 64x64 logical world cell each (128x128).
##   animation: a 5-column atlas (idle, walk-1..4) x 4 rows (down, left, right, up), frameSizePx, pivotPx (feet),
##     paintedHeightPx, suggestedWalkFps. Drawn at the lab's chosen person height (gfx_lab.gd size option).
## Marked temporary: an experimental hand-off with known art faults (handoff.md), not final art.
static func _load_handoff(m: Dictionary, dir: String) -> int:
	_loaded = true
	_temporary = true
	var coords := _dict(m.get("coordinates"))
	var texel := int(coords.get("bPixelsPerLogicalPx", 0))
	if texel < 1 or texel > 4:
		_errors.append("coordinates.bPixelsPerLogicalPx must be 1-4")
		return 0
	for a: Variant in m.get("assets", []):
		var asset := _dict(a)
		var id := str(asset.get("id", ""))
		var pic := _handoff_picture(dir, "assets." + id, str(asset.get("file", "")))
		if pic.is_empty():
			continue
		var image: Image = pic.image
		var size := Vector2(image.get_size()) / texel
		var pivot := _vec(asset.get("pivotImagePx")) / texel
		var offset := _vec(asset.get("groundOffsetLogical"))
		if HANDOFF_SLOTS.has(id):
			var anchor: int = {"base": 4, "rock": 2, "tree-trunk": 2}[id]
			if image.get_width() % texel != 0 or image.get_height() % texel != 0 or pivot != Vector2(size.x / 2.0, size.y) \
					or offset != Vector2(0, anchor):
				_errors.append("assets.%s: needs a bottom-centre pivot and ground offset (0, %d) at a whole logical size" % [id, anchor])
				continue
			if id == "base" and Vector2i(size) != EXACT.base:
				_errors.append("assets.base: logical size must be %s (is %s)" % [EXACT.base, size])
				continue
			for key: String in HANDOFF_SLOTS[id]:
				_sprites[key] = {"file": pic.file, "texel_scale": texel, "image": image, "texture": pic.texture, "logical": Vector2i(size)}
		elif id == "tree-canopy" or id.begins_with("shadow-"):
			_layers[id] = {"file": pic.file, "texture": pic.texture, "size": size, "pivot": pivot, "offset": offset}
	for t: Variant in m.get("terrain", []):
		var cell := _dict(t)
		var id := str(cell.get("id", ""))
		var pic := _handoff_picture(dir, "terrain." + id, str(cell.get("file", "")))
		if pic.is_empty():
			continue
		if Vector2(pic.image.get_size()) / texel != Vector2(64, 64):
			_errors.append("terrain.%s: must cover one 64x64 logical world cell" % id)
			continue
		_terrain[id] = pic.texture
	_load_animation(m, dir)
	return _sprites.size() + _terrain.size() + _layers.size() + _characters.size()

## The hand-off artisan atlas (round 1 "animation"): idle + walk columns x rows down/left/right/up.
static func _load_animation(m: Dictionary, dir: String) -> void:
	var anim := _dict(m.get("animation"))
	var atlas := _dict(anim.get("atlas"))
	var pic := _handoff_picture(dir, "animation", str(atlas.get("file", "")))
	var frame := _vec(anim.get("frameSizePx"))
	var columns: Array = atlas.get("columns", [])
	var rows: Array = atlas.get("rows", [])
	if not pic.is_empty():
		if rows != DIRECTIONS or columns.size() < 2 or columns[0] != "idle" or frame.x <= 0 or frame.y <= 0 \
				or Vector2(pic.image.get_size()) != frame * Vector2(columns.size(), rows.size()):
			_errors.append("animation: atlas must be idle + walk columns x rows %s of frameSizePx" % [DIRECTIONS])
		else:
			var image: Image = pic.image
			image.generate_mipmaps()
			_characters["player"] = {"file": pic.file, "atlas": true, "texture": ImageTexture.create_from_image(image),
				"cell": Vector2i(frame), "columns": columns.size(), "pivot": _vec(anim.get("pivotPx")),
				"painted": float(anim.get("paintedHeightPx", frame.y)), "fps": clampf(float(anim.get("suggestedWalkFps", 8)), 1, 24),
				"texel_scale": 1, "frame": Vector2i(frame), "frames": columns.size() - 1}

## The designer's environment hand-off, round 2 (art/lab/workshop-forest-r2/handoff.md), as delivered:
##   coordinates.bCellPx / logicalCell = texels per logical px (2). Every picture is drawn at half its size.
##   assets[]: id, file, pivotPx (texels; a canopy's pivot lies below the picture, on its trunk's ground point),
##     layer (y-sort | overhead-occluder | low-ground-overlay | ground-shadow), groundOffsetLogical (the pivot
##     sits this far below the logical position), suggestedNewSceneCollisionRectLogical (unused: new decoration
##     never collides). ENV_SLOTS fill existing slots, only with a bottom-centre pivot and the slot's anchor as
##     ground offset; the base must be 64x58 logical. Every asset is also kept as a layer for the lab's layout.
##   terrain[]: 128x128 = one 64x64 logical world cell, grouped: grass-edge-v2 (10 ground variants),
##     material-moss / material-litter, yard-fill, lab-15-masks (path-<nesw>), generic-apron (yard-<side>:
##     the yard's edge on that side), workshop-specific (6 fixed cells: round apron and curved west approach).
##   composite.overlayGridRows / overlayGridOriginPcPx / groundAnchorsPcPx: where the 6 workshop cells sit
##     relative to the workshop's ground point (env_scene_cells).
## The temporary artisan walk (round 1, HANDOFF_PATH) is read too, for the person-size comparison.
static func _load_env(m: Dictionary, dir: String) -> int:
	_loaded = true
	_temporary = true
	_env = true
	var coords := _dict(m.get("coordinates"))
	var cell := _vec(coords.get("logicalCell"))
	var texel := int(_vec(coords.get("bCellPx")).x / cell.x) if cell.x > 0 else 0
	if texel < 1 or texel > 4:
		_errors.append("coordinates.bCellPx / logicalCell must be 1-4")
		return 0
	for a: Variant in m.get("assets", []):
		var asset := _dict(a)
		var id := str(asset.get("id", ""))
		var pic := _handoff_picture(dir, "assets." + id, str(asset.get("file", "")))
		if pic.is_empty():
			continue
		var image: Image = pic.image
		# Cut-outs may be an odd number of texels (21.5 logical px): drawn at that size, the pivot on the ground.
		var size := Vector2(image.get_size()) / texel
		var pivot := _vec(asset.get("pivotPx")) / texel
		var offset := _vec(asset.get("groundOffsetLogical"))
		var kind := str(asset.get("layer", ""))
		if kind == "overhead-occluder" or kind == "y-sort":
			image.generate_mipmaps()
		_layers[id] = {"file": pic.file, "texture": ImageTexture.create_from_image(image), "size": size, "pivot": pivot,
			"offset": offset, "layer": kind}
		if ENV_SLOTS.has(id):
			var key: String = ENV_SLOTS[id]
			var anchor: int = ENV_ANCHORS[key.get_slice(":", 0)]
			# Pictures are whole texels: a pivot on the centre column (within half a logical px) counts as centred.
			if absf(pivot.x - size.x / 2.0) > 0.5 or pivot.y != size.y or offset != Vector2(0, anchor):
				_errors.append("assets.%s: needs a bottom-centre pivot and ground offset (0, %d) for %s" % [id, anchor, key])
				continue
			var kind_key := key.get_slice(":", 0)
			if EXACT.has(kind_key) and Vector2i(size) != EXACT[kind_key]:
				_errors.append("assets.%s: logical size must be %s (is %s)" % [id, EXACT[kind_key], size])
				continue
			if MAX.has(kind_key) and (size.x > MAX[kind_key].x or size.y > MAX[kind_key].y):
				_errors.append("assets.%s: logical size at most %s (is %s)" % [id, MAX[kind_key], size])
				continue
			_sprites[key] = {"file": pic.file, "texel_scale": texel, "image": image, "texture": pic.texture, "logical": Vector2i(size)}
	for t: Variant in m.get("terrain", []):
		var entry := _dict(t)
		var id := str(entry.get("id", ""))
		var pic := _handoff_picture(dir, "terrain." + id, str(entry.get("file", "")))
		if pic.is_empty():
			continue
		if Vector2(pic.image.get_size()) / texel != cell:
			_errors.append("terrain.%s: must cover one %s logical world cell" % [id, cell])
			continue
		_terrain[id] = pic.texture
		var group := str(entry.get("group", ""))
		if not _groups.has(group):
			_groups[group] = []
		_groups[group].append(id)
	var composite := _dict(m.get("composite"))
	_env_scene = {"rows": composite.get("overlayGridRows", []), "origin": _vec(composite.get("overlayGridOriginPcPx")),
		"base": _vec(_dict(composite.get("groundAnchorsPcPx")).get("base")), "cell_px": _vec(coords.get("labPreviewCellPx"))}
	if FileAccess.file_exists(HANDOFF_PATH):
		var first: Variant = JSON.parse_string(FileAccess.get_file_as_string(HANDOFF_PATH))
		if first is Dictionary:
			_load_animation(first, HANDOFF_PATH.get_base_dir())
	return _sprites.size() + _terrain.size() + _layers.size() + _characters.size()

static var _env_scene := {}

## The 6 workshop-specific cells as [terrain id, top-left offset from the workshop's position (logical px)].
## From the composite grid: its cells are labPreviewCellPx on screen; the workshop's ground point is
## groundAnchorsPcPx.base, ANCHOR.base (4 px) below the workshop's position.
static func env_scene_cells() -> Array:
	var out: Array = []
	if _env_scene.is_empty() or (_env_scene.cell_px as Vector2).x <= 0:
		return out
	var per := (_env_scene.cell_px as Vector2).x / 64.0
	var rows: Array = _env_scene.rows
	for r in rows.size():
		var row: Array = rows[r]
		for c in row.size():
			var id := str(row[c])
			if id.is_empty() or not _terrain.has(id):
				continue
			var screen: Vector2 = _env_scene.origin + Vector2(c, r) * 64.0 * per
			var logical := (screen - (_env_scene.base as Vector2)) / per + Vector2(0, ENV_ANCHORS.base)
			out.append([id, logical.round()])
	return out

## Terrain ids of a group (environment hand-off), in manifest order.
static func group(name: String) -> Array:
	return _groups.get(name, [])

static func is_env() -> bool:
	return _env

static func _vec(v: Variant) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and v.size() == 2 else Vector2.ZERO

static func _handoff_picture(dir: String, name: String, file: String) -> Dictionary:
	if file.is_empty() or not file.ends_with(".png") or file.contains("..") or file.is_absolute_path():
		_errors.append("%s: file must be a .png inside the hand-off folder" % name)
		return {}
	var path := dir.path_join(file)
	var image: Image = null
	if ResourceLoader.exists(path):
		var texture := load(path) as Texture2D
		image = texture.get_image() if texture != null else null
	elif FileAccess.file_exists(path):
		image = Image.load_from_file(path)
	if image == null or image.is_empty():
		_errors.append("%s: %s not found or not a PNG" % [name, file])
		return {}
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	return {"file": file, "image": image, "texture": ImageTexture.create_from_image(image)}

## A hand-off ground cell (grass, dirt, path-<links>), or null.
static func terrain(id: String) -> Texture2D:
	return _terrain.get(id)

static func has_terrain() -> bool:
	return _terrain.has("grass") or _terrain.has("grass-base")

## A hand-off layer picture (tree-canopy, shadow-small, ...): {texture, size, pivot, offset} in logical px.
static func layer(id: String) -> Dictionary:
	return _layers.get(id, {})

static func clear() -> void:
	_slice = {}
	_astra_kept = []
	_terrain = {}
	_groups = {}
	_env = false
	_env_scene = {}
	_layers = {}
	_path = ""
	_temporary = true
	_sprites = {}
	_characters = {}
	_ground = {}
	_errors = []
	_loaded = false

static func sprite(key: String) -> Dictionary:
	return _sprites.get(key, {})

static func character(key: String) -> Dictionary:
	return _characters.get(key, {})

## A ground picture at the requested density (texels per logical pixel), or null.
static func ground_image(name: String, density: int) -> Image:
	if not _ground.has(name):
		return null
	var entry: Dictionary = _ground[name]
	var image: Image = (entry.image as Image).duplicate()
	if image.get_size() != GROUND * density:
		image.resize(GROUND.x * density, GROUND.y * density, Image.INTERPOLATE_NEAREST)
	return image

## A SpriteFrames for a character sheet: walk_<dir> and idle_<dir> (first frame), like scenes/player.tscn.
static func sprite_frames(key: String) -> SpriteFrames:
	var entry := character(key)
	if entry.is_empty():
		return null
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	if entry.get("atlas", false):
		# Hand-off atlas: column 0 idle, columns 1.. the walk loop; rows down, left, right, up.
		var c: Vector2i = entry.cell
		for row in DIRECTIONS.size():
			var dir: String = DIRECTIONS[row]
			for anim in ["walk_" + dir, "idle_" + dir]:
				frames.add_animation(anim)
				frames.set_animation_speed(anim, entry.fps)
				frames.set_animation_loop(anim, true)
				var cols: Array = range(1, int(entry.columns)) if anim.begins_with("walk") else [0]
				for col: int in cols:
					var region := AtlasTexture.new()
					region.atlas = entry.texture
					region.region = Rect2(Vector2(c.x * col, c.y * row), Vector2(c))
					frames.add_frame(anim, region)
		return frames
	var cell: Vector2i = entry.frame * int(entry.texel_scale)
	for row in DIRECTIONS.size():
		var dir: String = DIRECTIONS[row]
		for anim in ["walk_" + dir, "idle_" + dir]:
			frames.add_animation(anim)
			frames.set_animation_speed(anim, entry.fps)
			frames.set_animation_loop(anim, true)
			for i in (int(entry.frames) if anim.begins_with("walk") else 1):
				var atlas := AtlasTexture.new()
				atlas.atlas = entry.texture
				atlas.region = Rect2(Vector2(cell.x * i, cell.y * row), Vector2(cell))
				frames.add_frame(anim, atlas)
	return frames

static func summary() -> Dictionary:
	return {"path": _path, "loaded": _loaded, "temporary": _temporary or not _loaded,
		"sprites": _sprites.keys(), "ground": _ground.keys(), "characters": _characters.keys(),
		"terrain": _terrain.size(), "layers": _layers.keys(), "env": _env, "groups": _groups.keys(), "errors": _errors.duplicate(),
		"slice": {"file": _slice.file, "hero": has_hero(), "walk": hero_walk(), "props": slice_props().size(),
			"places": _slice.places.keys(), "astra_kept": _astra_kept.duplicate()} if not _slice.is_empty() else {}}


# --- start village slice --------------------------------------------------------------------------------------------

## The slice's pictures, read OVER the manifest already loaded (the round 2 environment stays):
##   {"format": "mining-workshop-slice-art", "version": 1, "temporary": true,
##    "sprites": v1 slots ("base" 64x58, "house" 72x58 logical, prop:*, ore:*),
##    "hero": {"idle": {"file"}, "walk": {"file", "fps"}},   idle 192x896 (1 column), walk 960x896 (idle, walk-1..4);
##                                                          rows down, left, right, up; feet at (96, 208)
##    "layers": {"<environment id>": {"file"}},              asset or terrain id, the same size as the picture it replaces
##    "props": [{"id", "file", "anchor", "offset"}],         pictures only: no collision, nothing to use
##    "places": {"<place>": {"file"}}}                       what the game paints itself, at PLACES' exact px size
## Each entry is checked alone: a wrong one is left out (what was there stays) and listed in summary().errors.
const SLICE_FORMAT := "mining-workshop-slice-art"
const SLICE_PATH := "res://art/lab/village-slice/slice-manifest.json"
const HERO_CELL := Vector2i(192, 224)
const PROP_ANCHORS := ["base", "house", "plaza", "garden", "appraiser", "museum"]
## Places the game paints with plain shapes, and the exact picture size (px, 2 per logical px) each one takes. The
## picture replaces the drawing only: the wall boxes, what E does and the save never change. Bottom centre is the
## ground point, except "garden", "room" and "rug" (a floor area, drawn where the game's own is).
const PLACES := {"board": Vector2i(48, 56), "garden": Vector2i(320, 216), "torch": Vector2i(24, 48),
	"appraiser:0": Vector2i(96, 96), "appraiser:1": Vector2i(96, 96), "appraiser:2": Vector2i(96, 96),
	"museum:0": Vector2i(128, 112), "museum:1": Vector2i(128, 112), "museum:2": Vector2i(128, 112),
	"room": Vector2i(616, 532), "rug": Vector2i(192, 96), "bed": Vector2i(104, 176), "shelf": Vector2i(128, 112),
	"table": Vector2i(96, 64), "stool": Vector2i(32, 36), "stove": Vector2i(72, 104), "chest": Vector2i(72, 56),
	"plant": Vector2i(40, 60), "decor:flowerPot": Vector2i(32, 40), "decor:bench": Vector2i(56, 36),
	"decor:lantern": Vector2i(28, 44), "decor:shrub": Vector2i(40, 40), "decor:oreStatue": Vector2i(36, 56),
	"decor:crystalFountain": Vector2i(60, 60), "decor:goldenPick": Vector2i(40, 60),
	# Village life props (candidates, ?astra=1): pictures only, beside the workshop and house walls (world_objects.gd
	# life_props); no wall box, no E, nothing saved.
	"life:herbLogs": Vector2i(64, 52), "life:repairTray": Vector2i(58, 34), "life:linenJars": Vector2i(46, 44)}
static var _slice := {}


static func load_slice(path := SLICE_PATH) -> int:
	_slice = {}
	if not FileAccess.file_exists(path):
		_errors.append("slice: %s not found" % path)
		return 0
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var m := _dict(parsed)
	if m.get("format") != SLICE_FORMAT or int(m.get("version", 0)) != 1 or not m.get("temporary") is bool:
		_errors.append("slice: format must be \"%s\", version 1, with \"temporary\"" % SLICE_FORMAT)
		return 0
	var dir := path.get_base_dir()
	_slice = {"file": path, "props": [], "places": {}}
	_read_sprites(m, dir)
	var hero := _dict(m.get("hero"))
	for part: Array in [["idle", 1], ["walk", 5]]:
		if not hero.has(part[0]):
			continue
		var spec := _dict(hero[part[0]])
		var pic := _handoff_picture(dir, "hero." + part[0], str(spec.get("file", "")))
		if pic.is_empty():
			continue
		var want := Vector2i(HERO_CELL.x * int(part[1]), HERO_CELL.y * DIRECTIONS.size())
		if pic.image.get_size() != want:
			_errors.append("hero.%s: sheet must be %s px (is %s)" % [part[0], want, pic.image.get_size()])
			continue
		var empty := _empty_cell(pic.image)
		if not empty.is_empty():
			_errors.append("hero.%s: empty frame %s" % [part[0], empty])
			continue
		# Nearly clear edge pixels may carry a stray colour, which mipmaps would spread into a fringe.
		pic.image.fix_alpha_edges()
		pic.image.generate_mipmaps()
		_slice[part[0]] = {"texture": ImageTexture.create_from_image(pic.image), "fps": clampf(float(spec.get("fps", 8)), 1, 24), "file": pic.file}
	for id: String in _dict(m.get("layers")):
		var pic := _handoff_picture(dir, "layers." + id, str(_dict(m.layers[id]).get("file", "")))
		if pic.is_empty():
			continue
		if _terrain.has(id):
			if pic.image.get_size() != Vector2i(_terrain[id].get_size()):
				_errors.append("layers.%s: must be %s px" % [id, _terrain[id].get_size()])
			else:
				_terrain[id] = pic.texture
			continue
		if not _layers.has(id) or Vector2i(_layers[id].texture.get_size()) != pic.image.get_size():
			_errors.append("layers.%s: must be an environment id, at that picture's size" % id)
			continue
		if _layers[id].get("layer", "") in ["overhead-occluder", "y-sort"]:
			pic.image.generate_mipmaps()
		_layers[id].texture = ImageTexture.create_from_image(pic.image)
		_layers[id].file = pic.file
		if ENV_SLOTS.has(id) and _sprites.has(ENV_SLOTS[id]) and not _dict(m.get("sprites")).has(ENV_SLOTS[id]):
			_sprites[ENV_SLOTS[id]].merge({"file": pic.file, "image": pic.image, "texture": pic.texture}, true)
	var props: Variant = m.get("props", [])
	for p: Variant in (props if props is Array else []):
		var spec := _dict(p)
		var id := str(spec.get("id", ""))
		var pic := _handoff_picture(dir, "props." + id, str(spec.get("file", "")))
		if pic.is_empty():
			continue
		if id.is_empty() or str(spec.get("anchor", "")) not in PROP_ANCHORS or not spec.get("offset") is Array or spec.offset.size() != 2 \
				or pic.image.get_width() > 128 or pic.image.get_height() > 128:
			_errors.append("props.%s: needs an id, an anchor of %s, an [x, y] offset and at most 128x128 px" % [id, PROP_ANCHORS])
			continue
		var size := Vector2(pic.image.get_size()) / 2.0
		pic.image.generate_mipmaps()
		_slice.props.append({"id": id, "anchor": str(spec.anchor), "at": _vec(spec.offset), "layer": {"file": pic.file,
			"texture": ImageTexture.create_from_image(pic.image), "size": size, "pivot": Vector2(size.x / 2.0, size.y), "offset": Vector2.ZERO}})
	_read_places(m, dir)
	return _sprites.size()


const ASTRA_PATH := "res://art/lab/astra18/catalog.json"
## Slots the Astra catalog left to an earlier picture (round 2 or the slice), as "sprites.<key>" / "places.<id>" / "ground.<key>".
static var _astra_kept: Array[String] = []

## Astra candidate pictures fill only slots that have no earlier picture yet. A slot already drawn from the round 2
## hand-off or the slice keeps that picture unless the catalog lists it under "override" (an array of
## "sprites.<key>" / "places.<id>" / "ground.<key>"; a missing field is an empty list). Its "ground" section fills
## the 1024 world's zone ground (ground__<zone>, 64x96 logical) the same way; its "characters" section adds
## resident walk sheets (npc:<id>, the manifest's characters format: 16x24 frames, rows down/left/right/up).
static func load_astra(path := ASTRA_PATH) -> void:
	_astra_kept = []
	if not has_slice() or not FileAccess.file_exists(path):
		return
	var catalog := _dict(JSON.parse_string(FileAccess.get_file_as_string(path)))
	var allowed: Array = catalog.get("override") if catalog.get("override") is Array else []
	var sprites := {}
	for key: String in _dict(catalog.get("sprites")):
		if _sprites.has(key) and not allowed.has("sprites." + key):
			_astra_kept.append("sprites." + key)
		else:
			sprites[key] = catalog.sprites[key]
	var places := {}
	for id: String in _dict(catalog.get("places")):
		if _dict(_slice.get("places")).has(id) and not allowed.has("places." + id):
			_astra_kept.append("places." + id)
		else:
			places[id] = catalog.places[id]
	var ground := {}
	for key: String in _dict(catalog.get("ground")):
		if _ground.has(key) and not allowed.has("ground." + key):
			_astra_kept.append("ground." + key)
		else:
			ground[key] = catalog.ground[key]
	# Resident walk sheets ("characters", npc:<id> only): a walk the slice already has is kept the same way.
	var characters := {}
	for key: String in _dict(catalog.get("characters")):
		if not key.begins_with("npc:"):
			continue
		if _characters.has(key) and not allowed.has("characters." + key):
			_astra_kept.append("characters." + key)
		else:
			characters[key] = catalog.characters[key]
	_read_sprites({"sprites": sprites}, path.get_base_dir())
	_read_ground({"ground": ground}, path.get_base_dir())
	_read_characters({"characters": characters}, path.get_base_dir())
	_read_places({"places": places}, path.get_base_dir())


## Slots where an earlier picture was kept over the Astra candidate.
static func astra_kept() -> Array[String]:
	return _astra_kept.duplicate()


static func _read_places(m: Dictionary, dir: String) -> void:
	for id: String in _dict(m.get("places")):
		var pic := _handoff_picture(dir, "places." + id, str(_dict(m.places[id]).get("file", "")))
		if pic.is_empty():
			continue
		if not PLACES.has(id) or pic.image.get_size() != PLACES[id]:
			_errors.append("places.%s: must be %s px (is %s)" % [id, PLACES[id], pic.image.get_size()] if PLACES.has(id) else "places.%s: unknown place" % id)
			continue
		pic.image.fix_alpha_edges()
		pic.image.generate_mipmaps()
		_slice.places[id] = {"texture": ImageTexture.create_from_image(pic.image), "size": Vector2(pic.image.get_size()) / 2.0, "file": pic.file}


## The slice's picture of a place ({texture, size in logical px, file}), or {} to paint it as the game does.
static func place(id: String) -> Dictionary:
	return _slice.get("places", {}).get(id, {})


## Draws a place's picture standing on `foot`; false when there is none.
static func draw_place(canvas: CanvasItem, id: String, foot: Vector2, tint := Color.WHITE) -> bool:
	var picture := place(id)
	if picture.is_empty():
		return false
	var size: Vector2 = picture.size
	canvas.draw_texture_rect(picture.texture, Rect2(foot - Vector2(size.x / 2.0, size.y), size), false, tint)
	return true


## The first fully transparent frame of a hero sheet, as "column,row" ("" when every frame is drawn).
static func _empty_cell(image: Image) -> String:
	for y in image.get_height() / HERO_CELL.y:
		for x in image.get_width() / HERO_CELL.x:
			if not image.get_region(Rect2i(Vector2i(x, y) * HERO_CELL, HERO_CELL)).get_used_rect().has_area():
				return "%d,%d" % [x, y]
	return ""


static func has_slice() -> bool:
	return not _slice.is_empty()


static func slice_props() -> Array:
	return _slice.get("props", [])


## A standing picture to show (its own sheet, or the walk sheet's first column).
static func has_hero() -> bool:
	return _slice.has("idle") or _slice.has("walk")


## Whose walk is shown: "hero", or "artisan (fallback)" while the hero has no walk sheet.
static func hero_walk() -> String:
	return "hero" if _slice.has("walk") else "artisan (fallback)"


## idle_<dir> and walk_<dir> for the hero. A standing picture is never moved as if it walked: without a walk sheet
## the walk is the temporary artisan's, whole.
static func hero_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	var still: Dictionary = _slice.get("idle", _slice.get("walk", {}))
	var walk: Dictionary = _slice.get("walk", character("player"))
	for row in DIRECTIONS.size():
		for item: Array in [["idle_", still, [0]], ["walk_", walk, [1, 2, 3, 4]]]:
			var anim: String = item[0] + DIRECTIONS[row]
			frames.add_animation(anim)
			frames.set_animation_speed(anim, float(item[1].fps))
			frames.set_animation_loop(anim, true)
			for col: int in item[2]:
				var region := AtlasTexture.new()
				region.atlas = item[1].texture
				region.region = Rect2(Vector2(Vector2i(col, row) * HERO_CELL), Vector2(HERO_CELL))
				frames.add_frame(anim, region)
	return frames

extends RefCounted
## The ground TileSet, painted in code from the web palette (js/topdown/tiles.js TD_COLORS), so no art file
## is needed yet. Atlas row = tile type (WorldTerrain.Tile), columns 0-3 = look variants, columns 4-7 = the
## same looks with a full-tile collision box (used for rock / edge tiles that touch walkable ground, so the
## physics stays light on the big seeded world).

const WorldTerrain := preload("res://scripts/world/world_terrain.gd")
const ArtManifest := preload("res://scripts/lab/art_manifest.gd")
const TILE := 16
## Texels per logical pixel of the painted ground and of ground pictures (GRAPHICS LAB; 1 = current game).
## The ground TileMapLayer is scaled by 1 / density, so a tile stays 16 logical pixels and collision is unchanged.
static var density := 1
const VARIANTS := 4
const SOLID_TILES := [WorldTerrain.Tile.ROCK, WorldTerrain.Tile.EDGE]

const BASE := {
	0: [Color8(78, 122, 70), Color8(84, 130, 74), Color8(72, 114, 66), Color8(92, 140, 80)],
	1: [Color8(58, 96, 62), Color8(63, 103, 66), Color8(53, 89, 58), Color8(70, 110, 70)],
	2: [Color8(110, 105, 98), Color8(102, 97, 91), Color8(118, 113, 106), Color8(95, 90, 85)],
	3: [Color8(86, 72, 58), Color8(80, 67, 54), Color8(92, 78, 62), Color8(86, 72, 58)],
	4: [Color8(38, 66, 44), Color8(44, 74, 48), Color8(33, 58, 39), Color8(38, 66, 44)],
	5: [Color8(150, 122, 86), Color8(143, 116, 81), Color8(158, 129, 92), Color8(150, 122, 86)],
}
const DETAIL := {
	0: Color8(107, 155, 85), 1: Color8(150, 110, 60), 2: Color8(80, 76, 72),
	3: Color8(120, 92, 60), 4: Color8(56, 92, 58), 5: Color8(176, 152, 116),
}

static func _h(a: int, b: int, salt: int) -> int:
	var h := (a * 374761393 + b * 668265263 + salt * 1013904223) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return h ^ (h >> 16)

## Art replacement slots (docs/art/art-slots.md): ground.png replaces the painted base looks, and
## ground__<zone>.png replaces one region's tinted looks (no tint on top). Each is 64 x 96: 4 looks across,
## one row per tile type (WorldTerrain.Tile order). Collision stays in code (columns 4-7), whatever the picture.
## With density 2 a picture of 128 x 192 (2 texels per logical pixel) is used as it is; a 64 x 96 one is
## enlarged without smoothing, so the same slot works in both.
static var art_dir := "res://art/tiles/"

## zones[i] names the region tints[i] is for (the 1024 world's frontier zones).
static func make_tileset(tints: Array[Color] = [], zones: Array[String] = []) -> TileSet:
	var tile := tile_size()
	var types := BASE.keys()
	var img := Image.create_empty(tile * VARIANTS * 2, tile * types.size() * (1 + tints.size()), false, Image.FORMAT_RGBA8)
	for t: int in types:
		for v in VARIANTS:
			for copy in 2:
				_paint(img, (copy * VARIANTS + v) * tile, t * tile, t, v)
	var source := Rect2i(0, 0, img.get_width(), tile * types.size())
	_put_art(img, "ground", 0)
	for index in tints.size():
		var row := (index + 1) * source.size.y
		if index < zones.size() and _put_art(img, "ground__" + zones[index], row):
			continue
		for y in source.size.y:
			for x in source.size.x:
				var pixel := img.get_pixel(x, y)
				img.set_pixel(x, row + y, pixel.lerp(tints[index], 0.48))
	var ts := TileSet.new()
	ts.tile_size = Vector2i(tile, tile)
	ts.add_physics_layer()
	ts.set_physics_layer_collision_layer(0, 1)
	var src := TileSetAtlasSource.new()
	src.texture = ImageTexture.create_from_image(img)
	src.texture_region_size = Vector2i(tile, tile)
	ts.add_source(src, 0)
	var half := tile / 2.0
	var square := PackedVector2Array([Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)])
	for t in range(types.size() * (1 + tints.size())):
		for col in VARIANTS * 2:
			var at := Vector2i(col, t)
			src.create_tile(at)
			if col >= VARIANTS:
				var data := src.get_tile_data(at, 0)
				data.add_collision_polygon(0)
				data.set_collision_polygon_points(0, 0, square)
	return ts

## Copies a ground picture into both halves (plain and solid) of one block of rows. A missing picture or one of
## the wrong size is left out (the painted looks stay), so a bad file never breaks the map.
static func _put_art(img: Image, name: String, row: int) -> bool:
	var picture := ground_art(name)
	if picture == null:
		return false
	for copy in 2:
		img.blit_rect(picture, Rect2i(Vector2i.ZERO, picture.get_size()), Vector2i(copy * VARIANTS * tile_size(), row))
	return true


static func ground_art(name: String) -> Image:
	var listed := ArtManifest.ground_image(name, density)
	if listed != null:
		return listed
	var path := art_dir.path_join(name + ".png")
	var image: Image = null
	if ResourceLoader.exists(path):
		var texture := load(path) as Texture2D
		image = texture.get_image() if texture != null else null
	elif FileAccess.file_exists(path):
		image = Image.load_from_file(path)
	var one := Vector2i(TILE * VARIANTS, TILE * BASE.size())
	if image == null or image.is_empty() or (image.get_size() != one and image.get_size() != one * density):
		return null
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	if image.get_size() != one * density:
		image.resize(one.x * density, one.y * density, Image.INTERPOLATE_NEAREST)
	return image


static func tile_size() -> int:
	return TILE * density


static func _paint(img: Image, ox: int, oy: int, t: int, v: int) -> void:
	var tile := tile_size()
	var base: Color = BASE[t][v]
	var detail: Color = DETAIL[t]
	for y in tile:
		for x in tile:
			var n := _h(x + ox, y + oy, t) % 100
			var c := base
			if n < 6:
				c = base.lightened(0.08)
			elif n < 12:
				c = base.darkened(0.08)
			img.set_pixel(ox + x, oy + y, c)
	# a few marks per look
	for k in (3 + v) * density * density:
		var px := _h(v, k, t + 7) % (tile - 2)
		var py := _h(k, v, t + 11) % (tile - 2)
		match t:
			WorldTerrain.Tile.ROCK:
				img.set_pixel(ox + px, oy + py, detail)
				img.set_pixel(ox + px + 1, oy + py + 1, detail)
			WorldTerrain.Tile.TUNNEL:
				if k == 0:
					for x in tile:
						img.set_pixel(ox + x, oy + (3 + v * 3) * density, detail)
			_:
				img.set_pixel(ox + px, oy + py, detail)
				img.set_pixel(ox + px, oy + py + 1, detail)

## Atlas cell for a tile type at an absolute tile (look picked from the tile position).
static func atlas_for(tile_type: int, tx: int, ty: int, collide: bool) -> Vector2i:
	var v := _h(tx, ty, 3) % VARIANTS
	return Vector2i(v + (VARIANTS if collide else 0), tile_type)

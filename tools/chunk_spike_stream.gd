extends RefCounted
## Isolated prototype. Coordinates are signed, absolute terrain tiles.

const Generator := preload("res://scripts/world/chunk_gen.gd")
const SIDE := Generator.CHUNK_TILES
const TILE_PX := 16
const MAX_SIZE := 16384

var bounds: Rect2i
var _seed: int
var _loaded: Dictionary = {}
var _changes: Dictionary = {}
var _center := Vector2i(2147483647, 2147483647)


func _init(world_size: int = 1024, seed_value: int = 42) -> void:
	assert(world_size >= SIDE * 2 and world_size <= MAX_SIZE and world_size % (SIDE * 2) == 0)
	var half := world_size >> 1
	bounds = Rect2i(-half, -half, world_size, world_size)
	_seed = seed_value


static func chunk_at(tile: Vector2i) -> Vector2i:
	return Vector2i(floori(float(tile.x) / SIDE), floori(float(tile.y) / SIDE))


static func tile_at_pixel(pixel: Vector2) -> Vector2i:
	return Vector2i((pixel / TILE_PX).floor())


## Prototype overlay: explicit changes survive eviction; pixels and the base seed stay intact.
func set_override(tile: Vector2i, value: int) -> bool:
	if not bounds.has_point(tile) or value < 0 or value > 2:
		return false
	var key := chunk_at(tile)
	var index := (tile.y - key.y * SIDE) * SIDE + tile.x - key.x * SIDE
	if not _changes.has(key):
		_changes[key] = {}
	_changes[key][index] = value
	if _loaded.has(key):
		var tiles: PackedByteArray = _loaded[key]
		tiles[index] = value
		_loaded[key] = tiles
	return true


func export_overrides() -> Array:
	var result: Array = []
	for key: Vector2i in _changes:
		for index: int in _changes[key]:
			var x := key.x * SIDE + posmod(index, SIDE)
			var y := key.y * SIDE + floori(float(index) / SIDE)
			result.append([x, y, _changes[key][index]])
	return result


## Return a read-only-by-convention snapshot of the currently resident chunks.
func update_at(tile: Vector2i) -> Dictionary:
	if not bounds.has_point(tile):
		_loaded = {}
		_center = Vector2i(2147483647, 2147483647)
		return _loaded
	var center := chunk_at(tile)
	if center == _center:
		return _loaded
	var next: Dictionary = {}
	for cy in range(center.y - 1, center.y + 2):
		for cx in range(center.x - 1, center.x + 2):
			var key := Vector2i(cx, cy)
			if bounds.has_point(key * SIDE):
				next[key] = _loaded[key] if _loaded.has(key) else _generate(key)
	_loaded = next
	_center = center
	return _loaded


func _generate(key: Vector2i) -> PackedByteArray:
	var origin := key * SIDE
	var tiles := PackedByteArray()
	tiles.resize(SIDE * SIDE)
	for y in SIDE:
		for x in SIDE:
			var tile := origin + Vector2i(x, y)
			var path := posmod(tile.x, SIDE) == 16 or posmod(tile.y, SIDE) == 16
			tiles[y * SIDE + x] = 0 if path else (2 if Generator.noise(_seed, tile.x, tile.y) >= 51117 else 1)
	var overrides: Dictionary = _changes.get(key, {})
	for index: int in overrides:
		tiles[index] = overrides[index]
	return tiles

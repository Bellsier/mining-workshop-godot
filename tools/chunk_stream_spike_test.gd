extends SceneTree

const Stream := preload("res://tools/chunk_spike_stream.gd")

var failures := 0


func _initialize() -> void:
	check(load("res://tools/chunk_stream_spike.tscn") is PackedScene, "visual spike scene loads")
	var stream := Stream.new()
	var first := stream.update_at(Vector2i(-1, 0))
	check(Stream.chunk_at(Vector2i(-1, -33)) == Vector2i(-1, -2), "negative tile coordinates floor correctly")
	check(first.size() == 9, "initial window contains nine chunks")
	check(first[Vector2i.ZERO].size() == 1024, "each chunk has 32 by 32 tiles")
	var original: PackedByteArray = first[Vector2i.ZERO]
	var moved := stream.update_at(Vector2i(32, 0))
	check(moved.size() == 9 and not moved.has(Vector2i(-2, 0)), "moving releases chunks behind the window")
	check(moved[Vector2i.ZERO] == original, "overlapping chunk stays stable")
	stream.update_at(Vector2i(400, 400))
	check(stream.update_at(Vector2i.ZERO)[Vector2i.ZERO] == original, "unloaded chunk regenerates identically")
	check(stream.update_at(Vector2i(-512, -512)).size() == 4, "window clips against the 1024-tile corner")
	check(stream.update_at(Vector2i(512, 0)).is_empty(), "exclusive outer boundary")
	var large := Stream.new(16384)
	check(large.update_at(Vector2i(8191, 8191)).size() == 4, "16384-tile extent still uses a bounded window")
	check_crossings()
	check_saved_boundary()
	print("Chunk stream spike failures: ", failures)
	quit(0 if failures == 0 else 1)


func check_saved_boundary() -> void:
	var stream := Stream.new()
	var pixel := Vector2(-500.5, 64.25)
	var tile := Stream.tile_at_pixel(pixel)
	var key := Stream.chunk_at(tile)
	check(tile == Vector2i(-32, 4) and key == Vector2i(-1, 0), "fractional legacy pixel position maps to a signed tile without changing the original")
	var local_index := posmod(tile.y, Stream.SIDE) * Stream.SIDE + posmod(tile.x, Stream.SIDE)
	var base: PackedByteArray = stream.update_at(tile)[key]
	var changed_value := (int(base[local_index]) + 1) % 3
	check(stream.set_override(tile, changed_value), "resident tile accepts a sparse override")
	check(not stream.set_override(Vector2i(512, 0), 1), "override outside bounds is rejected")
	check(stream.update_at(tile)[key][local_index] == changed_value, "resident data exposes the override immediately")
	stream.update_at(Vector2i(400, 400))
	check(stream.update_at(tile)[key][local_index] == changed_value, "override survives eviction")
	var encoded := JSON.stringify({"position": {"scene": "res://scenes/world/world_map.tscn", "x": pixel.x, "y": pixel.y}, "overrides": stream.export_overrides()})
	var saved: Dictionary = JSON.parse_string(encoded)
	check(saved.position == {"scene": "res://scenes/world/world_map.tscn", "x": -500.5, "y": 64.25}, "fixture preserves the original scene and fractional pixel coordinates")
	check(saved.overrides.size() == 1, "save fixture contains only the changed tile")
	var entry: Array = saved.overrides[0]
	var restored := Stream.new()
	check(restored.set_override(Vector2i(int(entry[0]), int(entry[1])), int(entry[2])),
		"serialized override can be applied before a chunk is resident")
	base[local_index] = changed_value
	check(restored.update_at(tile)[key] == base, "restored chunk retains every unchanged generated tile")


func check_crossings() -> void:
	var stream := Stream.new()
	var positions: Array[Vector2i] = []
	for y in range(-35, 36):
		positions.append(Vector2i(y, y))
		positions.append(Vector2i(y + 1, y))
	var previous: Dictionary = {}
	for tile in positions:
		var current := stream.update_at(tile)
		var center := Stream.chunk_at(tile)
		check(current.size() == 9, "diagonal step %s keeps nine resident chunks" % tile)
		for offset_y in range(-1, 2):
			for offset_x in range(-1, 2):
				var key := center + Vector2i(offset_x, offset_y)
				check(current.has(key), "diagonal step %s has visible neighbor %s" % [tile, key])
				if previous.has(key):
					check(current.get(key) == previous[key], "overlapping chunk %s retains its tiles" % key)
		previous = current


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)

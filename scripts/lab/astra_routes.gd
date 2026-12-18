extends RefCounted
## Presentation only. Use the same stationary rectangles as the world, in world units.
const Schedule := preload("res://scripts/world/village_residents.gd")
const STEP := 0.2
var grid := AStarGrid2D.new()
var routes := {}
var signature := 0


func update(anchors: Dictionary, walls: Array[Rect2]) -> void:
	var key := hash([anchors, walls])
	if key == signature:
		return
	signature = key
	routes.clear()
	var bounds := Rect2(anchors.workshop, Vector2.ZERO)
	for at: Vector2 in anchors.values():
		bounds = bounds.expand(at)
	bounds = bounds.grow(4.0)
	grid.region = Rect2i(Vector2i((bounds.position / STEP).floor()), Vector2i((bounds.size / STEP).ceil()))
	grid.cell_size = Vector2.ONE * STEP
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for wall in walls:
		var box := wall.grow(STEP + 0.06)
		var start := Vector2i((box.position / STEP).ceil())
		var end := Vector2i((box.end / STEP).floor())
		var clipped := Rect2i(start, end - start + Vector2i.ONE).intersection(grid.region)
		if clipped.has_area():
			grid.fill_solid_region(clipped)


func nearest(p: Vector2) -> Vector2i:
	var center := Vector2i((p / STEP).round())
	for radius in 12:
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var cell := center + Vector2i(dx, dy)
				if grid.is_in_boundsv(cell) and not grid.is_point_solid(cell):
					return cell
	return center


func position(r: Dictionary, hour: float, anchors: Dictionary) -> Variant:
	var slot := Schedule.slot(r, hour)
	var here: Variant = Schedule._anchor(slot[0], anchors, r)
	var prev: Variant = Schedule._anchor(slot[1], anchors, r)
	var duration := float(Schedule.data().walk_hours)
	if here == null:
		if prev == null or float(slot[2]) >= duration * 0.5:
			return null
		here = prev
	var finish := nearest(here)
	if grid.is_point_solid(finish):
		return null
	var goal := Vector2(finish) * STEP
	if prev == null or float(slot[2]) >= duration:
		return goal
	var start := nearest(prev)
	if start == finish or grid.is_point_solid(start):
		return goal
	var key := Vector4i(start.x, start.y, finish.x, finish.y)
	if not routes.has(key):
		routes[key] = grid.get_point_path(start, finish)
	var path: PackedVector2Array = routes[key]
	if path.is_empty():
		return goal
	var progress := float(slot[2]) / duration * (path.size() - 1)
	var i := floori(progress)
	return path[i].lerp(path[mini(i + 1, path.size() - 1)], progress - i)

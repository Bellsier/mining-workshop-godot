extends Node2D
## Standalone scene for inspecting the resident window without reading or writing save data.

const Stream := preload("res://tools/chunk_spike_stream.gd")
const TILE_PX := Stream.TILE_PX
const SPEED := 320.0
const COLORS := [Color("#79845d"), Color("#55674c"), Color("#545765")]
const CHECKPOINTS := [Vector2(-1, 0), Vector2(0, 0), Vector2(511, 0), Vector2(512, 0), Vector2(511, 0), Vector2(0, 0), Vector2(-1, 0)]

var _stream := Stream.new()
var _textures: Dictionary = {}
var _cursor := Vector2.ZERO
var _checkpoint := 0
var _capture_step := 0
var _capture := false
var _measure := false
@onready var _camera: Camera2D = $Camera2D
@onready var _status: Label = $CanvasLayer/Status


func _ready() -> void:
	_capture = "--capture-boundaries" in OS.get_cmdline_user_args()
	_measure = "--measure-traverse" in OS.get_cmdline_user_args()
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6:
		_cursor = CHECKPOINTS[_checkpoint]
		_checkpoint = (_checkpoint + 1) % CHECKPOINTS.size()
		_refresh()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _measure:
		# Cross the prototype diagonally at a fixed speed without writing capture frames.
		_cursor = Vector2.ONE * (-480 * TILE_PX + _capture_step * 32)
		_refresh()
		_capture_step += 1
		if _capture_step > 480:
			get_tree().quit()
		return
	if _capture:
		if _capture_step >= CHECKPOINTS.size() * 8:
			get_tree().quit()
			return
		_cursor = CHECKPOINTS[_capture_step >> 3]
		_capture_step += 1
		_refresh()
		return
	var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if direction.is_zero_approx():
		direction = Vector2(
			int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)),
			int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
		).normalized()
	if direction.is_zero_approx():
		return
	var lower := Vector2(_stream.bounds.position * TILE_PX)
	var upper := Vector2(_stream.bounds.end * TILE_PX) - Vector2.ONE
	_cursor = (_cursor + direction * SPEED * delta).clamp(lower, upper)
	_refresh()


func _refresh() -> void:
	_camera.position = _cursor
	var tile := Stream.tile_at_pixel(_cursor)
	var chunks := _stream.update_at(tile)
	var next: Dictionary = {}
	for key: Vector2i in chunks:
		next[key] = _textures[key] if _textures.has(key) else _texture(chunks[key])
	_textures = next
	_status.text = "WASD / arrows · F6: boundary step\npx %s   tile %s   chunks %d / 9" % [Vector2i(_cursor), Vector2i(tile), chunks.size()]
	queue_redraw()


func _texture(tiles: PackedByteArray) -> ImageTexture:
	var image := Image.create_empty(Stream.SIDE, Stream.SIDE, false, Image.FORMAT_RGB8)
	for y in Stream.SIDE:
		for x in Stream.SIDE:
			image.set_pixel(x, y, COLORS[tiles[y * Stream.SIDE + x]])
	return ImageTexture.create_from_image(image)


func _draw() -> void:
	var size := Vector2.ONE * Stream.SIDE * TILE_PX
	for key: Vector2i in _textures:
		draw_texture_rect(_textures[key], Rect2(Vector2(key) * size, size), false)
	draw_circle(_cursor, 5.0, Color.WHITE)

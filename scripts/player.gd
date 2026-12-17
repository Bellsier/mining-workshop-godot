extends CharacterBody2D
## Four-direction walk. Keyboard (WASD / arrows) and the touch stick both feed the move_* input actions.

## web BALANCE.world.PLAYER_SPEED: 3 world units (64 px each) per second.
@export var speed := 192.0
var mounted := false
var biking := false
var facing := "down"
@onready var sprite: AnimatedSprite2D = $Sprite

func _physics_process(_delta: float) -> void:
	var game := get_node("/root/Game")
	var dir := Vector2.ZERO if game.world_input_blocked() else Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var vigor: int = game.workshop.vigor_level() if is_instance_valid(game.workshop) else 0
	var multiplier := 1.05 if vigor == 2 else (1.02 if vigor == 1 else 1.0)
	var scene := get_tree().current_scene
	var on_map: bool = is_instance_valid(game.workshop) and scene != null and scene.scene_file_path == "res://scenes/world/world_map.tscn"
	var riding: bool = on_map and game.workshop.state.get("travel_mode") == "horse"
	var cycling: bool = on_map and game.workshop.state.get("travel_mode") == "bike"
	if mounted != riding or biking != cycling:
		if mounted != riding:
			sprite.position.y += -5 if riding else 5
		mounted = riding
		biking = cycling
		queue_redraw()
	# The map's world unit is 64 px; the workshop decides the speed there (horse, bicycle, mine cart in the tunnel).
	var travel: float = game.workshop.travel_speed(global_position.x / 64.0, global_position.y / 64.0) if on_map else 1.0
	velocity = dir * speed * multiplier * travel
	move_and_slide()
	if dir.length() > 0.01:
		# Four directions: the larger axis decides which way the character faces.
		if absf(dir.x) > absf(dir.y):
			facing = "right" if dir.x > 0 else "left"
		else:
			facing = "down" if dir.y > 0 else "up"
		sprite.play("walk_" + facing)
	else:
		sprite.play("idle_" + facing)
	if get_tree().current_scene != null:
		game.report(get_tree().current_scene.name, global_position, facing)

func _draw() -> void:
	if biking:
		# Placeholder bicycle (two wheels and a frame) until a sprite exists.
		var metal := Color("#3d4b5c")
		draw_arc(Vector2(-6, 9), 4, 0, TAU, 12, metal, 1.5)
		draw_arc(Vector2(6, 9), 4, 0, TAU, 12, metal, 1.5)
		draw_line(Vector2(-6, 9), Vector2(0, 4), metal, 1.5)
		draw_line(Vector2(0, 4), Vector2(6, 9), metal, 1.5)
		return
	if not mounted:
		return
	var coat := Color("#976943")
	var dark := Color("#553d32")
	draw_rect(Rect2(-10, -6, 18, 6), coat)
	draw_rect(Rect2(5, -11, 5, 7), coat)
	draw_rect(Rect2(8, -11, 5, 3), coat)
	draw_rect(Rect2(5, -13, 2, 3), dark)
	draw_rect(Rect2(-8, 0, 2, 4), dark)
	draw_rect(Rect2(5, 0, 2, 4), dark)
	draw_line(Vector2(-9, -5), Vector2(-13, 1), dark, 2)
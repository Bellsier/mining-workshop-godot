extends Control
## HUD LAB: the mechanical compass. The red needle always points north. The blue one unfolds from the hub while a
## destination is chosen and folds back when it is cleared or reached. The needles differ in shape as well as colour.
## Placeholder brass drawing.

const DIAL := 54.0
const UNFOLD := 0.35
const TURN := 9.0

var north := 0.0
var has_goal := false
var goal_angle := 0.0
## 0 folded into the hub .. 1 fully out.
var extend := 0.0
var shown_angle := 0.0


func _init() -> void:
	size = Vector2(DIAL, DIAL)
	custom_minimum_size = size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## `angle` is ignored without a goal: a folding needle keeps its last direction.
func point(north_angle: float, goal_set: bool, angle: float) -> void:
	north = north_angle
	if goal_set:
		if not has_goal and extend <= 0.0:
			shown_angle = angle
		goal_angle = angle
	has_goal = goal_set


func _process(delta: float) -> void:
	extend = move_toward(extend, 1.0 if has_goal else 0.0, delta / UNFOLD)
	if has_goal:
		shown_angle = lerp_angle(shown_angle, goal_angle, 1.0 - exp(-TURN * delta))
		if absf(angle_difference(shown_angle, goal_angle)) < 0.005:
			shown_angle = goal_angle
	queue_redraw()


func _at(angle: float, along: float, across := 0.0) -> Vector2:
	return size / 2.0 + Vector2(across, -along).rotated(angle)


func _draw() -> void:
	var c := size / 2.0
	var r := DIAL / 2.0
	draw_circle(c, r, Color("3a2a1a"))
	draw_circle(c, r - 1.0, Color("b98d47"))
	draw_circle(c, r - 4.0, Color("5e4423"))
	draw_circle(c, r - 5.0, Color("ecdfc0"))
	for i in 16:
		var a := north + TAU * i / 16.0
		draw_line(_at(a, r - 6.0), _at(a, r - (10.0 if i % 4 == 0 else 8.0)), Color("6b5335"), 1.0)
	# red: a broad two-tone lozenge with a tail, always out
	var tip := _at(north, r - 7.0)
	draw_colored_polygon(PackedVector2Array([tip, _at(north, 0, 4.5), _at(north, 0, 0)]), Color("a52a22"))
	draw_colored_polygon(PackedVector2Array([tip, _at(north, 0, 0), _at(north, 0, -4.5)]), Color("d0453a"))
	draw_colored_polygon(PackedVector2Array([_at(north, -10.0), _at(north, 0, -4.0), _at(north, 0, 4.0)]), Color("8d8069"))
	# blue: a thin rod with an arrow head
	if extend > 0.0:
		var length := (r - 6.0) * extend
		draw_line(c, _at(shown_angle, length - 3.0), Color("174a80"), 3.0)
		draw_line(c, _at(shown_angle, length - 3.0), Color("3f8fd6"), 1.0)
		var wing := 4.5 * extend
		draw_colored_polygon(PackedVector2Array([_at(shown_angle, length + 1.0), _at(shown_angle, length - 8.0 * extend, wing),
			_at(shown_angle, length - 8.0 * extend, -wing)]), Color("1f65ab"))
	draw_circle(c, 4.0, Color("5e4423"))
	draw_circle(c, 2.5, Color("d9b063"))

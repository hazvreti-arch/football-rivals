extends Control
class_name AnalogStick

signal value_changed(value: Vector2)

const BASE_RADIUS := 72.0
const KNOB_RADIUS := 31.0
const MAX_OFFSET := 49.0

var value := Vector2.ZERO
var _active_finger := -1
var _mouse_active := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(176, 176)
	queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _active_finger == -1 and get_global_rect().has_point(event.position):
			_active_finger = event.index
			_update_from_screen(event.position)
			get_viewport().set_input_as_handled()
		elif not event.pressed and event.index == _active_finger:
			_active_finger = -1
			_reset_value()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _active_finger:
		_update_from_screen(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and get_global_rect().has_point(event.position):
			_mouse_active = true
			_update_from_screen(event.position)
			get_viewport().set_input_as_handled()
		elif not event.pressed and _mouse_active:
			_mouse_active = false
			_reset_value()
	elif event is InputEventMouseMotion and _mouse_active:
		_update_from_screen(event.position)
		get_viewport().set_input_as_handled()

func _update_from_screen(screen_position: Vector2) -> void:
	var local_position: Vector2 = get_global_transform_with_canvas().affine_inverse() * screen_position
	var offset := local_position - size * 0.5
	if offset.length() > MAX_OFFSET:
		offset = offset.normalized() * MAX_OFFSET
	value = Vector2(offset.x / MAX_OFFSET, offset.y / MAX_OFFSET)
	value_changed.emit(value)
	queue_redraw()

func _reset_value() -> void:
	value = Vector2.ZERO
	value_changed.emit(value)
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	draw_circle(center, BASE_RADIUS + 7.0, Color(0.015, 0.04, 0.055, 0.28))
	draw_circle(center, BASE_RADIUS, Color(0.025, 0.09, 0.12, 0.58))
	draw_arc(center, BASE_RADIUS, 0.0, TAU, 72, Color(0.77, 0.88, 0.91, 0.62), 3.0, true)
	draw_arc(center, BASE_RADIUS - 9.0, 0.0, TAU, 72, Color(0.77, 0.88, 0.91, 0.12), 1.0, true)
	var knob_center := center + value * MAX_OFFSET
	draw_circle(knob_center, KNOB_RADIUS + 8.0, Color(0.01, 0.035, 0.05, 0.55))
	draw_circle(knob_center, KNOB_RADIUS, Color(0.78, 0.9, 0.93, 0.95))
	draw_arc(knob_center, KNOB_RADIUS - 3.0, 0.0, TAU, 56, Color.WHITE, 2.0, true)

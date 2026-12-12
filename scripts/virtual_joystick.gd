extends Control

signal value_changed(value: Vector2)

const KNOB_RADIUS := 31.0
const BASE_RADIUS := 67.0
const MAX_OFFSET := 52.0

var _value := Vector2.ZERO
var _finger_active := false
var _mouse_active := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_finger_active = true
			_update_value(event.position)
		else:
			_finger_active = false
			_reset_value()
	elif event is InputEventScreenDrag and _finger_active:
		_update_value(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_active = event.pressed
		if event.pressed:
			_update_value(event.position)
		else:
			_reset_value()
	elif event is InputEventMouseMotion and _mouse_active:
		_update_value(event.position)

func _update_value(pointer_position: Vector2) -> void:
	var center := size * 0.5
	var offset := pointer_position - center
	if offset.length() > MAX_OFFSET:
		offset = offset.normalized() * MAX_OFFSET
	_value = Vector2(offset.x / MAX_OFFSET, offset.y / MAX_OFFSET)
	value_changed.emit(_value)
	queue_redraw()

func _reset_value() -> void:
	_value = Vector2.ZERO
	value_changed.emit(_value)
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	draw_circle(center, BASE_RADIUS, Color(0.035, 0.075, 0.09, 0.48))
	draw_arc(center, BASE_RADIUS, 0.0, TAU, 64, Color(0.72, 0.86, 0.88, 0.45), 3.0, true)
	var knob_center := center + _value * MAX_OFFSET
	draw_circle(knob_center, KNOB_RADIUS + 4.0, Color(0.08, 0.18, 0.22, 0.75))
	draw_circle(knob_center, KNOB_RADIUS, Color(0.78, 0.9, 0.91, 0.92))

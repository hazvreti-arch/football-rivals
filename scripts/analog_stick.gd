extends Control
class_name AnalogStick

signal value_changed(value: Vector2)

const BASE_RADIUS := 72.0
const KNOB_RADIUS := 31.0
const MAX_OFFSET := 49.0
const DEAD_ZONE := 0.12

var value := Vector2.ZERO
var _active_finger := -1
var _mouse_active := false
var _floating_origin := false
var _parent_control: Control

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(176, 176)
	_parent_control = get_parent() as Control
	queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _active_finger == -1 and _can_start_at(event.position):
			_active_finger = event.index
			_place_origin(event.position)
			_update_from_screen(event.position)
			get_viewport().set_input_as_handled()
		elif not event.pressed and event.index == _active_finger:
			_active_finger = -1
			_reset_value()
			_restore_home_position()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _active_finger:
		_update_from_screen(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and _can_start_at(event.position):
			_mouse_active = true
			_place_origin(event.position)
			_update_from_screen(event.position)
			get_viewport().set_input_as_handled()
		elif not event.pressed and _mouse_active:
			_mouse_active = false
			_reset_value()
			_restore_home_position()
	elif event is InputEventMouseMotion and _mouse_active:
		_update_from_screen(event.position)
		get_viewport().set_input_as_handled()

func _can_start_at(screen_position: Vector2) -> bool:
	if not _parent_control:
		return get_global_rect().has_point(screen_position)
	var area := _parent_control.size
	return screen_position.x <= area.x * 0.47 and screen_position.y >= area.y * 0.28

func _place_origin(screen_position: Vector2) -> void:
	_floating_origin = true
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = screen_position - size * 0.5

func _restore_home_position() -> void:
	if not _floating_origin:
		return
	_floating_origin = false
	anchor_left = 0.0
	anchor_right = 0.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 24.0
	offset_right = 200.0
	offset_top = -200.0
	offset_bottom = -24.0

func _update_from_screen(screen_position: Vector2) -> void:
	var local_position: Vector2 = get_global_transform_with_canvas().affine_inverse() * screen_position
	var offset := local_position - size * 0.5
	if offset.length() > MAX_OFFSET:
		offset = offset.normalized() * MAX_OFFSET
	var raw_value := Vector2(offset.x / MAX_OFFSET, offset.y / MAX_OFFSET)
	value = Vector2.ZERO if raw_value.length() < DEAD_ZONE else raw_value
	value_changed.emit(value)
	queue_redraw()

func _reset_value() -> void:
	value = Vector2.ZERO
	value_changed.emit(value)
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	draw_circle(center, BASE_RADIUS + 8.0, Color(0.015, 0.04, 0.055, 0.28))
	draw_circle(center, BASE_RADIUS, Color(0.025, 0.09, 0.12, 0.68))
	draw_arc(center, BASE_RADIUS, 0.0, TAU, 72, Color(0.77, 0.88, 0.91, 0.72), 3.0, true)
	draw_arc(center, BASE_RADIUS - 9.0, 0.0, TAU, 72, Color(0.77, 0.88, 0.91, 0.16), 1.0, true)
	var knob_center := center + value * MAX_OFFSET
	draw_circle(knob_center, KNOB_RADIUS + 8.0, Color(0.01, 0.035, 0.05, 0.62))
	draw_circle(knob_center, KNOB_RADIUS, Color(0.78, 0.9, 0.93, 0.98))
	draw_arc(knob_center, KNOB_RADIUS - 3.0, 0.0, TAU, 56, Color.WHITE, 2.0, true)

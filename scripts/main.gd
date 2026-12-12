extends Node3D

const FIELD_WIDTH := 14.0
const FIELD_LENGTH := 22.0
const BALL_RADIUS := 0.36
const PLAYER_SPEED := 6.2
const SPRINT_SPEED := 8.4
const MATCH_LENGTH := 150.0
const JOYSTICK_SCRIPT = preload("res://scripts/virtual_joystick.gd")

var blue_team: Array[CharacterBody3D] = []
var red_team: Array[CharacterBody3D] = []
var ball: RigidBody3D
var camera: Camera3D
var local_player: CharacterBody3D
var remote_player: CharacterBody3D
var is_playing := false
var is_online := false
var is_host := true
var sprint_held := false
var move_input := Vector2.ZERO
var blue_score := 0
var red_score := 0
var time_left := MATCH_LENGTH
var network_tick := 0.0
var goal_pending := false
var ball_touch_cooldown := 0.0

var hud_score: Label
var hud_timer: Label
var status_label: Label
var menu_panel: PanelContainer
var menu_status: Label
var room_code_input: LineEdit
var touch_controls: Array[Control] = []
var move_up := false
var move_down := false
var move_left := false
var move_right := false

func _ready() -> void:
	_build_world()
	_build_teams()
	_build_ball()
	_build_ui()
	if Online.status_changed.is_connected(_on_online_status):
		Online.status_changed.disconnect(_on_online_status)
	Online.status_changed.connect(_on_online_status)
	Online.match_state_received.connect(_on_online_state)
	_show_menu()
	# Start a local match immediately so the first screen is playable.
	_start_offline_match()
	call_deferred("_verify_touch_controls")
	if OS.get_environment("FOOTBALL_RIVALS_SMOKE") == "1":
		call_deferred("_run_control_smoke_test")

func _build_world() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0b1c24")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.84, 0.91)
	env.ambient_light_energy = 0.85
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.light_energy = 1.15
	add_child(sun)

	camera = Camera3D.new()
	camera.position = Vector3(0, 22, 18)
	camera.fov = 55
	camera.current = true
	add_child(camera)
	camera.look_at(Vector3(0, 0, 0), Vector3.UP)

	_add_static_box(Vector3(FIELD_WIDTH, 0.25, FIELD_LENGTH), Vector3(0, -0.18, 0), Color("#247b49"))
	for i in range(8):
		var stripe_color: Color = Color("#2a8750") if i % 2 == 0 else Color("#247b49")
		_add_box("GrassStripe", Vector3(FIELD_WIDTH, 0.012, FIELD_LENGTH / 8.0), Vector3(0, -0.04, -FIELD_LENGTH / 2.0 + FIELD_LENGTH / 16.0 + i * FIELD_LENGTH / 8.0), stripe_color)

	_add_box("HalfwayLine", Vector3(FIELD_WIDTH, 0.025, 0.065), Vector3(0, 0.0, 0), Color.WHITE)
	_add_box("TouchlineLeft", Vector3(0.065, 0.025, FIELD_LENGTH), Vector3(-FIELD_WIDTH / 2.0, 0.0, 0), Color.WHITE)
	_add_box("TouchlineRight", Vector3(0.065, 0.025, FIELD_LENGTH), Vector3(FIELD_WIDTH / 2.0, 0.0, 0), Color.WHITE)
	_add_box("GoalLineTop", Vector3(FIELD_WIDTH, 0.025, 0.065), Vector3(0, 0.0, -FIELD_LENGTH / 2.0), Color.WHITE)
	_add_box("GoalLineBottom", Vector3(FIELD_WIDTH, 0.025, 0.065), Vector3(0, 0.0, FIELD_LENGTH / 2.0), Color.WHITE)
	_add_box("CenterMark", Vector3(0.18, 0.025, 0.18), Vector3(0, 0.02, 0), Color.WHITE)

	_add_static_box(Vector3(0.35, 1.0, FIELD_LENGTH), Vector3(-FIELD_WIDTH / 2.0 - 0.2, 0.5, 0), Color("#173d32"))
	_add_static_box(Vector3(0.35, 1.0, FIELD_LENGTH), Vector3(FIELD_WIDTH / 2.0 + 0.2, 0.5, 0), Color("#173d32"))
	for end_z in [-FIELD_LENGTH / 2.0 - 0.2, FIELD_LENGTH / 2.0 + 0.2]:
		for side_x in [-4.55, 4.55]:
			_add_static_box(Vector3(4.9, 1.0, 0.35), Vector3(side_x, 0.5, end_z), Color("#173d32"))

	_create_goal(-FIELD_LENGTH / 2.0 - 0.35, "blue")
	_create_goal(FIELD_LENGTH / 2.0 + 0.35, "red")
	_add_box("BackWall", Vector3(40, 0.5, 0.5), Vector3(0, -0.45, -FIELD_LENGTH / 2.0 - 3.0), Color("#132c38"))
	_add_box("BackWall", Vector3(40, 0.5, 0.5), Vector3(0, -0.45, FIELD_LENGTH / 2.0 + 3.0), Color("#132c38"))

func _add_box(label: String, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	instance.material_override = material
	add_child(instance)
	return instance

func _add_static_box(size: Vector3, pos: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	visual.material_override = material
	body.add_child(visual)
	add_child(body)

func _create_goal(z: float, scoring_team: String) -> void:
	var width := 4.0
	var post_material := StandardMaterial3D.new()
	post_material.albedo_color = Color("#f3f6f4")
	for x in [-width / 2.0, width / 2.0]:
		var post := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.075
		cylinder.bottom_radius = 0.075
		cylinder.height = 2.0
		post.mesh = cylinder
		post.position = Vector3(x, 1.0, z)
		post.material_override = post_material
		add_child(post)
	_add_box("GoalCrossbar", Vector3(width, 0.14, 0.14), Vector3(0, 2.0, z), Color("#f3f6f4"))
	_add_box("GoalNet", Vector3(width, 1.85, 0.08), Vector3(0, 0.95, z + (1.05 if z < 0 else -1.05)), Color("#9eb5bb"))

	var goal_area := Area3D.new()
	goal_area.position = Vector3(0, 0.9, z + (-0.6 if z < 0 else 0.6))
	var goal_collision := CollisionShape3D.new()
	var goal_shape := BoxShape3D.new()
	goal_shape.size = Vector3(width - 0.15, 1.8, 1.35)
	goal_collision.shape = goal_shape
	goal_area.add_child(goal_collision)
	goal_area.body_entered.connect(_on_goal_body_entered.bind(scoring_team))
	add_child(goal_area)

func _make_player(team_color: Color, pos: Vector3, label: String) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = label
	body.position = pos
	body.set_meta("team", "blue" if team_color == Color("#20b9e8") else "red")

	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.5
	collision.shape = capsule
	collision.position.y = 0.76
	body.add_child(collision)

	var torso := MeshInstance3D.new()
	var torso_mesh := CylinderMesh.new()
	torso_mesh.top_radius = 0.31
	torso_mesh.bottom_radius = 0.39
	torso_mesh.height = 0.82
	torso.mesh = torso_mesh
	torso.position.y = 0.83
	var shirt := StandardMaterial3D.new()
	shirt.albedo_color = team_color
	shirt.roughness = 0.58
	torso.material_override = shirt
	body.add_child(torso)

	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.22
	head_mesh.height = 0.44
	head.mesh = head_mesh
	head.position.y = 1.42
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color("#d3a07b")
	head.material_override = skin
	body.add_child(head)

	var number_label := Label3D.new()
	number_label.text = str(randi_range(2, 99))
	number_label.position = Vector3(0, 2.0, 0)
	number_label.font_size = 32
	number_label.modulate = Color.WHITE
	body.add_child(number_label)

	add_child(body)
	return body

func _build_teams() -> void:
	blue_team.clear()
	red_team.clear()
	blue_team.append(_make_player(Color("#20b9e8"), Vector3(0, 0, 6.5), "Blue_10"))
	blue_team.append(_make_player(Color("#20b9e8"), Vector3(-4.0, 0, 3.5), "Blue_7"))
	blue_team.append(_make_player(Color("#20b9e8"), Vector3(4.0, 0, 3.5), "Blue_9"))
	red_team.append(_make_player(Color("#f05b61"), Vector3(0, 0, -6.5), "Red_10"))
	red_team.append(_make_player(Color("#f05b61"), Vector3(-4.0, 0, -3.5), "Red_7"))
	red_team.append(_make_player(Color("#f05b61"), Vector3(4.0, 0, -3.5), "Red_9"))

func _build_ball() -> void:
	ball = RigidBody3D.new()
	ball.name = "Ball"
	ball.mass = 0.42
	ball.position = Vector3(0, 0.42, 0)
	ball.linear_damp = 0.55
	ball.angular_damp = 0.75
	ball.continuous_cd = true
	ball.can_sleep = false
	var physics_material := PhysicsMaterial.new()
	physics_material.bounce = 0.32
	physics_material.friction = 0.82
	ball.physics_material_override = physics_material

	var collision := CollisionShape3D.new()
	var sphere_shape := SphereShape3D.new()
	sphere_shape.radius = BALL_RADIUS
	collision.shape = sphere_shape
	ball.add_child(collision)

	var visual := MeshInstance3D.new()
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = BALL_RADIUS
	sphere_mesh.height = BALL_RADIUS * 2.0
	visual.mesh = sphere_mesh
	var ball_material := StandardMaterial3D.new()
	ball_material.albedo_color = Color("#f6f5ed")
	ball_material.roughness = 0.36
	visual.material_override = ball_material
	ball.add_child(visual)
	add_child(ball)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	layer.layer = 10
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	hud_score = Label.new()
	hud_score.text = "BLUE  0  -  0  RED"
	hud_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_score.add_theme_font_size_override("font_size", 28)
	hud_score.add_theme_color_override("font_color", Color.WHITE)
	hud_score.anchor_left = 0.28
	hud_score.anchor_right = 0.72
	hud_score.anchor_top = 0.02
	hud_score.anchor_bottom = 0.09
	root.add_child(hud_score)

	hud_timer = Label.new()
	hud_timer.text = "02:30"
	hud_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_timer.add_theme_font_size_override("font_size", 20)
	hud_timer.add_theme_color_override("font_color", Color("#d7e5e9"))
	hud_timer.anchor_left = 0.43
	hud_timer.anchor_right = 0.57
	hud_timer.anchor_top = 0.09
	hud_timer.anchor_bottom = 0.14
	root.add_child(hud_timer)

	status_label = Label.new()
	status_label.text = "FOOTBALL RIVALS"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 16)
	status_label.add_theme_color_override("font_color", Color("#c7d8dd"))
	status_label.anchor_left = 0.2
	status_label.anchor_right = 0.8
	status_label.anchor_top = 0.15
	status_label.anchor_bottom = 0.20
	root.add_child(status_label)

	# Explicit touch buttons are used instead of the old custom joystick.
	# Every button has fixed bottom-corner anchors, so it remains visible on wide phones.
	_add_touch_button(root, "▲", 0, 96, -210, 164, -144, Vector2.UP)
	_add_touch_button(root, "◀", 0, 22, -140, 90, -74, Vector2.LEFT)
	_add_touch_button(root, "▼", 0, 96, -140, 164, -74, Vector2.DOWN)
	_add_touch_button(root, "▶", 0, 170, -140, 238, -74, Vector2.RIGHT)

	var pass_button := _add_touch_button(root, "PAS", 1, -286, -108, -204, -20)
	pass_button.pressed.connect(_pass_ball)
	var sprint_button := _add_touch_button(root, "DEPAR", 1, -194, -108, -102, -20)
	sprint_button.button_down.connect(_set_sprint.bind(true))
	sprint_button.button_up.connect(_set_sprint.bind(false))
	var shoot_button := _add_touch_button(root, "ŞUT", 1, -92, -112, -10, -20)
	shoot_button.pressed.connect(_shoot)

	menu_panel = PanelContainer.new()
	menu_panel.anchor_left = 0.5
	menu_panel.anchor_right = 0.5
	menu_panel.anchor_top = 0.5
	menu_panel.anchor_bottom = 0.5
	menu_panel.offset_left = -190
	menu_panel.offset_right = 190
	menu_panel.offset_top = -205
	menu_panel.offset_bottom = 205
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("#101f2a")
	panel_style.border_color = Color("#31505e")
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(18)
	panel_style.content_margin_left = 22
	panel_style.content_margin_right = 22
	panel_style.content_margin_top = 18
	panel_style.content_margin_bottom = 18
	menu_panel.add_theme_stylebox_override("panel", panel_style)
	root.add_child(menu_panel)

	var menu_box := VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 10)
	menu_panel.add_child(menu_box)

	var title := Label.new()
	title.text = "FOOTBALL RIVALS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 27)
	title.add_theme_color_override("font_color", Color("#f4f7f7"))
	menu_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "3V3 ARCADE FOOTBALL"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", Color("#7ed9bf"))
	menu_box.add_child(subtitle)

	var quick_button := _make_action_button("BOTLARA KARŞI OYNA", Vector2(0, 48))
	quick_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_button.pressed.connect(_start_offline_match)
	menu_box.add_child(quick_button)

	var online_button := _make_action_button("ONLINE ODA OLUŞTUR", Vector2(0, 48))
	online_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	online_button.pressed.connect(_create_online_room)
	menu_box.add_child(online_button)

	room_code_input = LineEdit.new()
	room_code_input.placeholder_text = "kuzeninin oda kodu"
	room_code_input.custom_minimum_size = Vector2(0, 42)
	room_code_input.clear_button_enabled = true
	menu_box.add_child(room_code_input)

	var join_button := _make_action_button("ODA KODUYLA KATIL", Vector2(0, 46))
	join_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_button.pressed.connect(_join_online_room)
	menu_box.add_child(join_button)

	menu_status = Label.new()
	menu_status.text = "online için sunucu ayarı gereklidir"
	menu_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_status.add_theme_font_size_override("font_size", 12)
	menu_status.add_theme_color_override("font_color", Color("#adbec5"))
	menu_box.add_child(menu_status)

	_set_controls_visible(false)

func _add_touch_button(parent: Control, title: String, horizontal_anchor: int, left_offset: float, top_offset: float, right_offset: float, bottom_offset: float, direction: Vector2 = Vector2.ZERO) -> Button:
	var button := Button.new()
	button.text = title
	button.anchor_left = float(horizontal_anchor)
	button.anchor_right = float(horizontal_anchor)
	button.anchor_top = 1.0
	button.anchor_bottom = 1.0
	button.offset_left = left_offset
	button.offset_top = top_offset
	button.offset_right = right_offset
	button.offset_bottom = bottom_offset
	button.custom_minimum_size = Vector2(right_offset - left_offset, bottom_offset - top_offset)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.z_index = 50
	button.add_theme_font_size_override("font_size", 18 if direction != Vector2.ZERO else 15)
	button.add_theme_color_override("font_color", Color("#ffffff"))
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.10, 0.14, 0.88)
	style.border_color = Color("#b6d5dc")
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	button.add_theme_stylebox_override("normal", style)
	var pressed_style := style.duplicate()
	pressed_style.bg_color = Color("#187d78")
	button.add_theme_stylebox_override("pressed", pressed_style)
	parent.add_child(button)
	touch_controls.append(button)
	if direction != Vector2.ZERO:
		button.button_down.connect(_set_move_direction.bind(direction, true))
		button.button_up.connect(_set_move_direction.bind(direction, false))
	return button

func _make_action_button(text_value: String, min_size: Vector2) -> Button:
	var button := Button.new()
	button.text = text_value
	button.custom_minimum_size = min_size
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 15)
	return button

func _verify_touch_controls() -> void:
	await get_tree().process_frame
	var visible_count := 0
	for control in touch_controls:
		if is_instance_valid(control) and control.visible:
			visible_count += 1
			if control.size.x < 40.0 or control.size.y < 40.0:
				push_error("Touch control has invalid size: " + control.name)
	print("FOOTBALL_RIVALS_TOUCH_CONTROLS=", touch_controls.size(), " VISIBLE=", visible_count)
	if touch_controls.size() != 7 or visible_count != 7:
		push_error("Expected 7 visible touch controls; found %d visible %d" % [touch_controls.size(), visible_count])

func _run_control_smoke_test() -> void:
	if touch_controls.size() != 7:
		push_error("Touch control count is not seven.")
		get_tree().quit(1)
		return
	var right_button := touch_controls[3] as Button
	var starting_x: float = local_player.global_position.x
	right_button.button_down.emit()
	await get_tree().create_timer(0.55).timeout
	right_button.button_up.emit()
	var travelled: float = local_player.global_position.x - starting_x
	print("FOOTBALL_RIVALS_MOVEMENT_TEST=", travelled)
	if travelled < 0.5:
		push_error("Touch movement action did not move the controlled player.")
		get_tree().quit(1)
		return
	print("FOOTBALL_RIVALS_CONTROL_SMOKE=PASS")
	get_tree().quit(0)

func _show_menu() -> void:
	is_playing = false
	is_online = false
	menu_panel.show()
	_set_controls_visible(false)
	status_label.text = "3V3 ARCADE FOOTBALL"

func _set_controls_visible(visible_now: bool) -> void:
	for control in touch_controls:
		if is_instance_valid(control):
			control.visible = visible_now

func _start_offline_match() -> void:
	is_online = false
	is_host = true
	local_player = blue_team[0]
	remote_player = null
	_start_match()

func _create_online_room() -> void:
	menu_status.text = "sunucuya bağlanılıyor..."
	var room_id: String = await Online.create_room()
	if room_id.is_empty():
		return
	is_online = true
	is_host = true
	local_player = blue_team[0]
	remote_player = red_team[0]
	menu_status.text = "oda kodu: " + room_id
	status_label.text = "ODA KODU: " + room_id
	_start_match()

func _join_online_room() -> void:
	var room_id := room_code_input.text.strip_edges()
	if room_id.is_empty():
		menu_status.text = "önce oda kodunu gir"
		return
	menu_status.text = "odaya bağlanılıyor..."
	var joined: bool = await Online.join_room(room_id)
	if not joined:
		return
	is_online = true
	is_host = false
	local_player = red_team[0]
	remote_player = blue_team[0]
	status_label.text = "ONLINE MAÇ"
	_start_match()

func _start_match() -> void:
	blue_score = 0
	red_score = 0
	time_left = MATCH_LENGTH
	network_tick = 0.0
	goal_pending = false
	ball_touch_cooldown = 0.0
	sprint_held = false
	move_up = false
	move_down = false
	move_left = false
	move_right = false
	move_input = Vector2.ZERO
	ball.freeze = is_online and not is_host
	is_playing = true
	menu_panel.hide()
	_set_controls_visible(true)
	status_label.text = "MAÇ BAŞLADI"
	_reset_positions()
	_update_hud()

func _on_joystick_changed(value: Vector2) -> void:
	move_input = value

func _set_sprint(pressed: bool) -> void:
	sprint_held = pressed

func _set_move_direction(direction: Vector2, pressed: bool) -> void:
	if direction == Vector2.UP:
		move_up = pressed
	elif direction == Vector2.DOWN:
		move_down = pressed
	elif direction == Vector2.LEFT:
		move_left = pressed
	elif direction == Vector2.RIGHT:
		move_right = pressed
	move_input = Vector2(
		float(move_right or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(move_left or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)),
		float(move_down or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - float(move_up or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP))
	)

func _input(event: InputEvent) -> void:
	if not is_playing:
		return
	# Keyboard controls make the same match testable in the desktop editor.
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_SPACE:
			_shoot()
		elif event.keycode == KEY_E:
			_pass_ball()
		elif event.keycode == KEY_SHIFT:
			sprint_held = true
	elif event is InputEventKey and not event.pressed and event.keycode == KEY_SHIFT:
		sprint_held = false

func _process(delta: float) -> void:
	if not is_playing:
		return
	if not is_online or is_host:
		time_left = maxf(0.0, time_left - delta)
	if time_left <= 0.0:
		_finish_match()
		return
	_update_hud()

	if is_online:
		network_tick += delta
		if network_tick >= 0.05:
			network_tick = 0.0
			Online.send_state(1, {
				"type": "player",
				"x": local_player.global_position.x,
				"y": local_player.global_position.y,
				"z": local_player.global_position.z
			})
			if is_host:
				Online.send_state(2, _make_world_state())

func _physics_process(delta: float) -> void:
	if not is_playing:
		return
	ball_touch_cooldown = maxf(0.0, ball_touch_cooldown - delta)
	_update_local_player()
	_try_local_ball_control()
	if not is_online or is_host:
		_update_ai_players()

func _update_local_player() -> void:
	if not local_player:
		return
	var is_red_side := is_online and not is_host
	var input_x := float(move_right or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(move_left or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT))
	var input_y := float(move_down or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - float(move_up or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP))
	move_input = Vector2(input_x, input_y)
	var forward_input := -input_y if is_red_side else input_y
	var horizontal_input := -input_x if is_red_side else input_x
	var direction := Vector3(horizontal_input, 0, forward_input)
	if direction.length() > 1.0:
		direction = direction.normalized()
	var speed := SPRINT_SPEED if sprint_held else PLAYER_SPEED
	local_player.velocity.x = direction.x * speed
	local_player.velocity.z = direction.z * speed
	local_player.velocity.y = 0.0
	local_player.move_and_slide()
	_clamp_player_to_field(local_player)
	if direction.length() > 0.12:
		local_player.look_at(local_player.global_position + direction, Vector3.UP)

func _try_local_ball_control() -> void:
	if not local_player or ball_touch_cooldown > 0.0 or move_input.length() < 0.18:
		return
	var player_flat := Vector2(local_player.global_position.x, local_player.global_position.z)
	var ball_flat := Vector2(ball.global_position.x, ball.global_position.z)
	if player_flat.distance_to(ball_flat) > 1.18:
		return
	var direction := Vector3(move_input.x, 0.0, move_input.y)
	if is_online and not is_host:
		direction.x = -direction.x
		direction.z = -direction.z
	if direction.length() < 0.1:
		return
	direction = direction.normalized()
	ball.apply_central_impulse(direction * 2.7 + Vector3.UP * 0.18)
	ball_touch_cooldown = 0.24

func _update_ai_players() -> void:
	var ball_pos := ball.global_position
	for i in range(blue_team.size()):
		var teammate := blue_team[i]
		if teammate == local_player or teammate == remote_player:
			continue
		var target := ball_pos + Vector3(-2.0 if i == 1 else 2.0, 0, 2.0)
		if ball_pos.z < 1.0:
			target = Vector3(-3.0 if i == 1 else 3.0, 0, 3.0)
		_move_ai(teammate, target, 4.8)

	for i in range(red_team.size()):
		var opponent := red_team[i]
		if opponent == local_player or opponent == remote_player:
			continue
		var offset := Vector3(-1.8 if i == 1 else 1.8, 0, -1.0)
		var target := ball_pos + offset
		if i == 0:
			target = ball_pos
		_move_ai(opponent, target, 4.5)

func _move_ai(body: CharacterBody3D, target: Vector3, speed: float) -> void:
	var direction := target - body.global_position
	direction.y = 0
	if direction.length() > 0.25:
		direction = direction.normalized()
		body.velocity.x = direction.x * speed
		body.velocity.z = direction.z * speed
		body.look_at(body.global_position + direction, Vector3.UP)
	else:
		body.velocity.x = move_toward(body.velocity.x, 0.0, speed)
		body.velocity.z = move_toward(body.velocity.z, 0.0, speed)
	body.velocity.y = 0.0
	body.move_and_slide()
	_clamp_player_to_field(body)

func _clamp_player_to_field(body: CharacterBody3D) -> void:
	body.position.x = clampf(body.position.x, -FIELD_WIDTH / 2.0 + 0.65, FIELD_WIDTH / 2.0 - 0.65)
	body.position.z = clampf(body.position.z, -FIELD_LENGTH / 2.0 + 0.65, FIELD_LENGTH / 2.0 - 0.65)

func _shoot() -> void:
	if not is_playing or not local_player:
		return
	if Vector2(local_player.global_position.x, local_player.global_position.z).distance_to(Vector2(ball.global_position.x, ball.global_position.z)) > 2.25:
		status_label.text = "topa biraz daha yaklaş"
		return
	var goal := Vector3(0, ball.global_position.y, -FIELD_LENGTH / 2.0 - 1.0)
	if is_online and not is_host:
		goal.z = FIELD_LENGTH / 2.0 + 1.0
	if is_online and not is_host:
		Online.send_state(3, {"type": "action", "action": "shoot"})
		status_label.text = "ŞUT!"
		return
	var direction := (goal - ball.global_position).normalized()
	ball.apply_central_impulse(direction * 11.5 + Vector3.UP * 1.15)
	status_label.text = "ŞUT!"

func _pass_ball() -> void:
	if not is_playing or not local_player:
		return
	if Vector2(local_player.global_position.x, local_player.global_position.z).distance_to(Vector2(ball.global_position.x, ball.global_position.z)) > 2.25:
		status_label.text = "pas için topa yaklaş"
		return
	if is_online and not is_host:
		Online.send_state(3, {"type": "action", "action": "pass"})
		status_label.text = "PAS!"
		return
	var teammates := blue_team if (not is_online or is_host) else red_team
	var target_player: CharacterBody3D = null
	var best_distance := INF
	for teammate in teammates:
		if teammate == local_player:
			continue
		var distance := local_player.global_position.distance_to(teammate.global_position)
		if distance < best_distance:
			best_distance = distance
			target_player = teammate
	if target_player:
		var direction := (target_player.global_position - ball.global_position).normalized()
		ball.apply_central_impulse(direction * 7.8 + Vector3.UP * 0.45)
		status_label.text = "PAS!"

func _on_goal_body_entered(body: Node3D, scoring_team: String) -> void:
	if body != ball or not is_playing or goal_pending:
		return
	if is_online and not is_host:
		return
	goal_pending = true
	if scoring_team == "blue":
		blue_score += 1
	else:
		red_score += 1
	status_label.text = "GOOOL!"
	_update_hud()
	_reset_after_goal()

func _reset_after_goal() -> void:
	await get_tree().create_timer(1.1).timeout
	if is_playing:
		_reset_positions()
	goal_pending = false

func _reset_positions() -> void:
	ball.global_position = Vector3(0, 0.48, 0)
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	blue_team[0].position = Vector3(0, 0, 6.5)
	blue_team[1].position = Vector3(-4.0, 0, 3.5)
	blue_team[2].position = Vector3(4.0, 0, 3.5)
	red_team[0].position = Vector3(0, 0, -6.5)
	red_team[1].position = Vector3(-4.0, 0, -3.5)
	red_team[2].position = Vector3(4.0, 0, -3.5)

func _update_hud() -> void:
	hud_score.text = "BLUE  %d  -  %d  RED" % [blue_score, red_score]
	var total_seconds := int(ceil(time_left))
	hud_timer.text = "%02d:%02d" % [int(total_seconds / 60), total_seconds % 60]

func _finish_match() -> void:
	is_playing = false
	ball.freeze = false
	_set_controls_visible(false)
	menu_panel.show()
	menu_status.text = "MAÇ BİTTİ  |  BLUE %d - %d RED" % [blue_score, red_score]
	status_label.text = "MAÇ TAMAMLANDI"

func _make_world_state() -> Dictionary:
	var blue_positions: Array[Dictionary] = []
	var red_positions: Array[Dictionary] = []
	for p in blue_team:
		blue_positions.append({"x": p.position.x, "y": p.position.y, "z": p.position.z})
	for p in red_team:
		red_positions.append({"x": p.position.x, "y": p.position.y, "z": p.position.z})
	return {
		"type": "world",
		"ball": {"x": ball.position.x, "y": ball.position.y, "z": ball.position.z},
		"ball_velocity": {"x": ball.linear_velocity.x, "y": ball.linear_velocity.y, "z": ball.linear_velocity.z},
		"blue": blue_positions,
		"red": red_positions,
		"blue_score": blue_score,
		"red_score": red_score,
		"time_left": time_left
	}

func _on_online_state(_sender_id: String, payload: Dictionary) -> void:
	if not is_online or not is_playing:
		return
	var kind := str(payload.get("type", ""))
	if kind == "player":
		if remote_player:
			var target := Vector3(float(payload.get("x", 0.0)), float(payload.get("y", 0.0)), float(payload.get("z", 0.0)))
			remote_player.position = remote_player.position.lerp(target, 0.75)
	elif kind == "action" and is_host:
		_apply_remote_action(str(payload.get("action", "")))
	elif kind == "world" and not is_host:
		var ball_pos: Dictionary = payload.get("ball", {})
		var ball_vel: Dictionary = payload.get("ball_velocity", {})
		ball.global_position = Vector3(float(ball_pos.get("x", 0.0)), float(ball_pos.get("y", 0.4)), float(ball_pos.get("z", 0.0)))
		ball.linear_velocity = Vector3(float(ball_vel.get("x", 0.0)), float(ball_vel.get("y", 0.0)), float(ball_vel.get("z", 0.0)))
		blue_score = int(payload.get("blue_score", blue_score))
		red_score = int(payload.get("red_score", red_score))
		time_left = float(payload.get("time_left", time_left))
		_apply_team_positions(blue_team, payload.get("blue", []))
		_apply_team_positions(red_team, payload.get("red", []))
		_update_hud()

func _apply_team_positions(team: Array[CharacterBody3D], positions: Array) -> void:
	for i in range(mini(team.size(), positions.size())):
		var body := team[i]
		if body == local_player:
			continue
		var entry: Dictionary = positions[i]
		var target := Vector3(float(entry.get("x", body.position.x)), float(entry.get("y", body.position.y)), float(entry.get("z", body.position.z)))
		body.position = body.position.lerp(target, 0.8)

func _on_online_status(message: String) -> void:
	if menu_status:
		menu_status.text = message
	if status_label:
		status_label.text = message

func _apply_remote_action(action_name: String) -> void:
	if not remote_player or remote_player.global_position.distance_to(ball.global_position) > 2.6:
		return
	if action_name == "shoot":
		var target_goal := Vector3(0, ball.global_position.y, FIELD_LENGTH / 2.0 + 1.0)
		var direction := (target_goal - ball.global_position).normalized()
		ball.apply_central_impulse(direction * 11.5 + Vector3.UP * 1.15)
	elif action_name == "pass":
		var target_player: CharacterBody3D = null
		var best_distance := INF
		for teammate in red_team:
			if teammate == remote_player:
				continue
			var distance := remote_player.global_position.distance_to(teammate.global_position)
			if distance < best_distance:
				best_distance = distance
				target_player = teammate
		if target_player:
			var direction := (target_player.global_position - ball.global_position).normalized()
			ball.apply_central_impulse(direction * 7.8 + Vector3.UP * 0.45)

extends Node3D

const FIELD_LENGTH := 22.0
const FIELD_WIDTH := 14.0
const PLAYER_SPEED := 7.0
const BALL_RADIUS := 0.38

var player: CharacterBody3D
var rival: CharacterBody3D
var ball: RigidBody3D
var score_home := 0
var score_away := 0
var match_started := false
var held_buttons: Dictionary = {}
var hud_score: Label
var status_label: Label
var start_button: Button

func _ready() -> void:
	_build_world()
	_build_players()
	_build_ball()
	_build_ui()

func _build_world() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#10232b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.82, 0.9)
	env.ambient_light_energy = 0.8
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -25, 0)
	sun.light_energy = 1.25
	add_child(sun)

	var camera := Camera3D.new()
	camera.position = Vector3(0, 19, 15)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	camera.fov = 48
	add_child(camera)
	camera.current = true

	_add_box("Pitch", Vector3(FIELD_WIDTH, 0.25, FIELD_LENGTH), Vector3(0, -0.18, 0), Color("#247d4b"))
	for i in range(7):
		var stripe_color: Color = Color("#2b8954") if i % 2 == 0 else Color("#247d4b")
		_add_box("GrassStripe", Vector3(FIELD_WIDTH, 0.015, FIELD_LENGTH / 7.0), Vector3(0, -0.04, -FIELD_LENGTH / 2.0 + FIELD_LENGTH / 14.0 + i * FIELD_LENGTH / 7.0), stripe_color)

	_add_box("HalfwayLine", Vector3(FIELD_WIDTH, 0.025, 0.07), Vector3(0, 0.0, 0), Color.WHITE)
	_add_box("TouchlineLeft", Vector3(0.07, 0.025, FIELD_LENGTH), Vector3(-FIELD_WIDTH/2, 0.0, 0), Color.WHITE)
	_add_box("TouchlineRight", Vector3(0.07, 0.025, FIELD_LENGTH), Vector3(FIELD_WIDTH/2, 0.0, 0), Color.WHITE)
	_add_box("GoalLineTop", Vector3(FIELD_WIDTH, 0.025, 0.07), Vector3(0, 0.0, -FIELD_LENGTH/2), Color.WHITE)
	_add_box("GoalLineBottom", Vector3(FIELD_WIDTH, 0.025, 0.07), Vector3(0, 0.0, FIELD_LENGTH/2), Color.WHITE)
	_add_box("CenterMark", Vector3(0.18, 0.03, 0.18), Vector3(0, 0.03, 0), Color.WHITE)
	_add_goal(-FIELD_LENGTH / 2.0 - 0.65)
	_add_goal(FIELD_LENGTH / 2.0 + 0.65)

	_add_box("Backdrop", Vector3(40, 0.5, 0.5), Vector3(0, -0.5, -FIELD_LENGTH/2 - 2.5), Color("#172c36"))
	_add_box("Backdrop", Vector3(40, 0.5, 0.5), Vector3(0, -0.5, FIELD_LENGTH/2 + 2.5), Color("#172c36"))

func _add_box(label: String, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	instance.material_override = mat
	add_child(instance)
	return instance

func _add_goal(z: float) -> void:
	var width := 4.2
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color("#f3f5f7")
	for x in [-width/2, width/2]:
		var post := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.09
		mesh.bottom_radius = 0.09
		mesh.height = 2.0
		post.mesh = mesh
		post.position = Vector3(x, 1.0, z)
		post.material_override = post_mat
		add_child(post)
	_add_box("Crossbar", Vector3(width, 0.16, 0.16), Vector3(0, 2.0, z), Color("#f3f5f7"))
	_add_box("GoalNet", Vector3(width, 1.9, 0.08), Vector3(0, 0.95, z + (1.2 if z < 0 else -1.2)), Color("#8da5ad"))

func _make_player(team_color: Color, pos: Vector3, label: String) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = label
	body.position = pos
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.55
	collision.shape = capsule
	collision.position.y = 0.78
	body.add_child(collision)

	var torso := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.34
	cylinder.bottom_radius = 0.42
	cylinder.height = 0.9
	torso.mesh = cylinder
	torso.position.y = 0.85
	var material := StandardMaterial3D.new()
	material.albedo_color = team_color
	material.roughness = 0.55
	torso.material_override = material
	body.add_child(torso)

	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	head.mesh = sphere
	head.position.y = 1.48
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color("#d5a27c")
	head.material_override = skin
	body.add_child(head)
	add_child(body)
	return body

func _build_players() -> void:
	player = _make_player(Color("#20b9e8"), Vector3(-2.5, 0, 5.5), "BluePlayer")
	rival = _make_player(Color("#f05b61"), Vector3(2.5, 0, -5.5), "RedRival")

func _build_ball() -> void:
	ball = RigidBody3D.new()
	ball.name = "Ball"
	ball.mass = 0.45
	ball.position = Vector3(0, 0.42, 0)
	ball.linear_damp = 0.65
	ball.angular_damp = 0.8
	ball.continuous_cd = true
	var shape := CollisionShape3D.new()
	var sphere_shape := SphereShape3D.new()
	sphere_shape.radius = BALL_RADIUS
	shape.shape = sphere_shape
	ball.add_child(shape)
	var visual := MeshInstance3D.new()
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = BALL_RADIUS
	sphere_mesh.height = BALL_RADIUS * 2.0
	visual.mesh = sphere_mesh
	var ball_mat := StandardMaterial3D.new()
	ball_mat.albedo_color = Color("#f4f4ee")
	ball_mat.roughness = 0.35
	visual.material_override = ball_mat
	ball.add_child(visual)
	add_child(ball)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	var root := Control.new()
	root.name = "Control"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	hud_score = Label.new()
	hud_score.text = "BLUE  0  -  0  RED"
	hud_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_score.add_theme_font_size_override("font_size", 30)
	hud_score.add_theme_color_override("font_color", Color.WHITE)
	hud_score.anchor_left = 0.25
	hud_score.anchor_right = 0.75
	hud_score.anchor_top = 0.025
	hud_score.anchor_bottom = 0.11
	root.add_child(hud_score)

	status_label = Label.new()
	status_label.text = "FOOTBALL RIVALS"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 22)
	status_label.add_theme_color_override("font_color", Color("#dce8ee"))
	status_label.anchor_left = 0.25
	status_label.anchor_right = 0.75
	status_label.anchor_top = 0.12
	status_label.anchor_bottom = 0.18
	root.add_child(status_label)

	var controls := HBoxContainer.new()
	controls.anchor_left = 0.03
	controls.anchor_right = 0.97
	controls.anchor_top = 0.78
	controls.anchor_bottom = 0.97
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation", 12)
	root.add_child(controls)

	for item in [["◀", Vector2.LEFT], ["▲", Vector2.UP], ["▼", Vector2.DOWN], ["▶", Vector2.RIGHT]]:
		var button := Button.new()
		button.text = item[0]
		button.custom_minimum_size = Vector2(72, 72)
		button.add_theme_font_size_override("font_size", 26)
		button.button_down.connect(_set_direction.bind(item[1], true))
		button.button_up.connect(_set_direction.bind(item[1], false))
		controls.add_child(button)

	var shoot := Button.new()
	shoot.text = "ŞUT"
	shoot.custom_minimum_size = Vector2(112, 72)
	shoot.add_theme_font_size_override("font_size", 22)
	shoot.pressed.connect(_shoot)
	controls.add_child(shoot)

	start_button = Button.new()
	start_button.text = "MAÇA BAŞLA"
	start_button.custom_minimum_size = Vector2(220, 64)
	start_button.add_theme_font_size_override("font_size", 24)
	start_button.anchor_left = 0.5
	start_button.anchor_right = 0.5
	start_button.anchor_top = 0.48
	start_button.anchor_bottom = 0.48
	start_button.offset_left = -110
	start_button.offset_right = 110
	start_button.offset_top = -32
	start_button.offset_bottom = 32
	root.add_child(start_button)
	start_button.pressed.connect(_start_match)

func _start_match() -> void:
	match_started = true
	status_label.text = "MAÇ DEVAM EDİYOR"
	start_button.hide()

func _set_direction(direction: Vector2, pressed: bool) -> void:
	if pressed:
		held_buttons[direction] = true
	else:
		held_buttons.erase(direction)

func _physics_process(_delta: float) -> void:
	if not match_started:
		return
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): input_dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): input_dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): input_dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): input_dir.y += 1
	for direction in held_buttons.keys():
		input_dir += direction
	input_dir = input_dir.normalized()
	player.velocity.x = input_dir.x * PLAYER_SPEED
	player.velocity.z = input_dir.y * PLAYER_SPEED
	player.velocity.y = 0
	player.move_and_slide()
	player.position.x = clampf(player.position.x, -FIELD_WIDTH/2 + 0.7, FIELD_WIDTH/2 - 0.7)
	player.position.z = clampf(player.position.z, -FIELD_LENGTH/2 + 0.7, FIELD_LENGTH/2 - 0.7)

	var to_ball := ball.global_position - rival.global_position
	to_ball.y = 0
	if to_ball.length() > 0.9:
		rival.velocity.x = to_ball.normalized().x * PLAYER_SPEED * 0.72
		rival.velocity.z = to_ball.normalized().z * PLAYER_SPEED * 0.72
	else:
		rival.velocity = Vector3.ZERO
	rival.velocity.y = 0
	rival.move_and_slide()
	rival.position.x = clampf(rival.position.x, -FIELD_WIDTH/2 + 0.7, FIELD_WIDTH/2 - 0.7)
	rival.position.z = clampf(rival.position.z, -FIELD_LENGTH/2 + 0.7, FIELD_LENGTH/2 - 0.7)

	if ball.global_position.z < -FIELD_LENGTH/2 - 0.4:
		score_home += 1
		_reset_round()
	elif ball.global_position.z > FIELD_LENGTH/2 + 0.4:
		score_away += 1
		_reset_round()
	elif absf(ball.global_position.x) > FIELD_WIDTH/2 + 0.5:
		ball.linear_velocity.x *= -0.65
		ball.global_position.x = clampf(ball.global_position.x, -FIELD_WIDTH/2, FIELD_WIDTH/2)
	hud_score.text = "BLUE  %d  -  %d  RED" % [score_home, score_away]

func _shoot() -> void:
	if not match_started:
		return
	var offset := ball.global_position - player.global_position
	if offset.length() < 2.2:
		var direction := Vector3(offset.x * 0.25, 0.18, -1).normalized()
		ball.apply_central_impulse(direction * 8.5)

func _reset_round() -> void:
	ball.global_position = Vector3(0, 0.5, 0)
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	player.position = Vector3(-2.5, 0, 5.5)
	rival.position = Vector3(2.5, 0, -5.5)

extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player_footballer.gd")
const STICK_SCRIPT = preload("res://scripts/analog_stick.gd")
const FIELD_WIDTH := 30.0
const FIELD_LENGTH := 44.0
const GOAL_HALF_WIDTH := 3.2
const MATCH_SECONDS := 180.0
const BALL_RADIUS := 0.34

var model_scene: PackedScene
var low_model_scene: PackedScene
var home_players: Array[FootballerActor] = []
var away_players: Array[FootballerActor] = []
var all_players: Array[FootballerActor] = []
var controlled_player: FootballerActor
var ball: RigidBody3D
var camera: Camera3D
var world_environment: WorldEnvironment
var analog_stick: AnalogStick
var ui_layer: CanvasLayer

var score_home := 0
var score_away := 0
var time_left := MATCH_SECONDS
var match_running := false
var sprint_held := false
var shot_held := false
var shot_charge := 0.0
var action_cooldown := 0.0
var ai_tick := 0.0
var goal_reset_lock := 0.0
var crowd_multimesh_instance: MultiMeshInstance3D
var _box_batches: Dictionary = {}
var dynamic_render_scale := 0.78
var _fps_average := 30.0

var score_label: Label
var timer_label: Label
var status_label: Label
var player_name_label: Label
var stamina_bar: ProgressBar
var fps_label: Label
var fps_sample_timer := 0.0
var shot_button: Button
var sprint_button: Button

var ai_cooldowns: Dictionary = {}
var goal_flash_time := 0.0
var camera_yaw_offset := 0.0
var camera_pitch_offset := 0.0
var camera_drag_finger := -1
var last_camera_touch := Vector2.ZERO
var ball_outside_timer := 0.0

func _ready() -> void:
	Engine.max_fps = 30
	Engine.physics_ticks_per_second = 60
	Engine.physics_ticks_per_second = 60
	randomize()
	_load_character_asset()
	_build_environment()
	_build_stadium()
	_build_pitch()
	_build_goals()
	_flush_box_batches()
	_spawn_teams()
	_build_ball()
	_build_camera()
	_build_hud()
	_start_match()
	if OS.get_environment("FOOTBALL_RIVALS_GAMEPLAY_SMOKE") == "1":
		call_deferred("_run_gameplay_smoke_test")

func _load_character_asset() -> void:
	var detailed_path := "res://assets/characters/player-01-match.glb"
	var low_path := "res://assets/characters/player-01-low.glb"
	if ResourceLoader.exists(detailed_path):
		model_scene = load(detailed_path) as PackedScene
	if ResourceLoader.exists(low_path):
		low_model_scene = load(low_path) as PackedScene
	if not model_scene or not low_model_scene:
		push_warning("Footballer LOD assets are missing. Run scripts/fetch_assets.sh before exporting.")
	else:
		print("FOOTBALL_RIVALS_PLAYER_MODEL=high+low LOD loaded")

func _run_gameplay_smoke_test() -> void:
	await get_tree().process_frame
	if model_scene == null or low_model_scene == null:
		push_error("High/low CC0 footballer LOD models were not imported.")
		get_tree().quit(1)
		return
	if all_players.size() != 6:
		push_error("Expected six match players.")
		get_tree().quit(1)
		return
	if not analog_stick or not analog_stick.visible:
		push_error("Analog stick is not visible.")
		get_tree().quit(1)
		return
	var animation_names := controlled_player.get_animation_names()
	var low_animation_names := away_players[0].get_animation_names()
	print("FOOTBALL_RIVALS_HIGH_DETAIL_ANIMATIONS=", animation_names.size())
	print("FOOTBALL_RIVALS_LOW_DETAIL_ANIMATIONS=", low_animation_names.size())
	print("FOOTBALL_RIVALS_RENDER_SCALE=", ProjectSettings.get_setting("rendering/scaling_3d/scale"))
	print("FOOTBALL_RIVALS_CROWD_TARGET=180")
	if home_players[2].role != "goalkeeper" or away_players[2].role != "goalkeeper":
		push_error("Both teams must have goalkeeper AI.")
		get_tree().quit(1)
		return
	if home_players[2].global_position.distance_to(Vector3(0, 0, FIELD_LENGTH * 0.5 - 2.5)) > 0.2:
		push_error("Home goalkeeper did not reset into the goal area.")
		get_tree().quit(1)
		return
	if away_players[2].global_position.distance_to(Vector3(0, 0, -FIELD_LENGTH * 0.5 + 2.5)) > 0.2:
		push_error("Away goalkeeper did not reset into the goal area.")
		get_tree().quit(1)
		return
	if low_animation_names.size() != animation_names.size():
		push_error("Low LOD model animation set does not match the player model.")
		get_tree().quit(1)
		return
	for required_clip in ["idle", "jog", "dribble", "pass", "shoot", "sprint", "tackle", "header", "volley"]:
		if not animation_names.has(required_clip):
			push_error("Required animation missing: " + required_clip)
			get_tree().quit(1)
			return
	var away_before: Array[Vector3] = []
	for actor in away_players:
		away_before.append(actor.global_position)
	await get_tree().create_timer(0.8).timeout
	var ai_moved := false
	for i in range(away_players.size()):
		if away_players[i].global_position.distance_to(away_before[i]) > 0.3:
			ai_moved = true
			break
	if not ai_moved:
		push_error("Tactical AI did not move any away player.")
		get_tree().quit(1)
		return
	print("FOOTBALL_RIVALS_AI_TEST=PASS")

	var controlled_start := controlled_player.global_position
	analog_stick.value = Vector2(0.0, -1.0)
	await get_tree().create_timer(0.45).timeout
	var forward_facing := controlled_player.get_facing_direction()
	if forward_facing.dot(Vector3(0.0, 0.0, -1.0)) < 0.75:
		push_error("Player model is not facing the direction of travel.")
		get_tree().quit(1)
		return
	analog_stick.value = Vector2(1.0, 0.0)
	await get_tree().create_timer(0.55).timeout
	var right_facing := controlled_player.get_facing_direction()
	analog_stick.value = Vector2.ZERO
	var controlled_delta := controlled_player.global_position.distance_to(controlled_start)
	print("FOOTBALL_RIVALS_ANALOG_MOVEMENT=", controlled_delta)
	if controlled_delta < 0.5 or right_facing.dot(Vector3.RIGHT) < 0.7:
		push_error("Camera-relative analog movement or player turning failed.")
		get_tree().quit(1)
		return
	await get_tree().create_timer(1.0).timeout
	for actor in all_players:
		if actor.global_position.y < -0.1 or absf(actor.global_position.x) > 14.3 or absf(actor.global_position.z) > 21.3:
			push_error("Player left the pitch bounds: " + actor.player_name)
			get_tree().quit(1)
			return
	print("FOOTBALL_RIVALS_DIRECTION_TEST=PASS")
	print("FOOTBALL_RIVALS_BOUNDS_TEST=PASS")
	print("FOOTBALL_RIVALS_GAMEPLAY_SMOKE=PASS")
	get_tree().quit(0)

func _make_material(color: Color, roughness_value: float = 0.82, metallic_value: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness_value
	material.metallic = metallic_value
	return material

func _make_emissive_material(color: Color, glow_color: Color) -> StandardMaterial3D:
	var material := _make_material(color, 0.45, 0.12)
	material.emission_enabled = true
	material.emission = glow_color
	material.emission_energy_multiplier = 0.75
	return material

func _add_box_mesh(object_name: String, dimensions: Vector3, world_position: Vector3, material: Material) -> MeshInstance3D:
	# Queue unit-box instances by material. A few MultiMeshes replace dozens of nodes/draw calls.
	var key := material.get_instance_id()
	if not _box_batches.has(key):
		_box_batches[key] = {"material": material, "transforms": []}
	var batch: Dictionary = _box_batches[key]
	var transforms: Array = batch["transforms"]
	transforms.append(Transform3D(Basis().scaled(dimensions), world_position))
	batch["transforms"] = transforms
	_box_batches[key] = batch
	var marker := MeshInstance3D.new()
	marker.name = object_name
	return marker

func _flush_box_batches() -> void:
	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE
	for key in _box_batches.keys():
		var batch: Dictionary = _box_batches[key]
		var transforms: Array = batch["transforms"]
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = unit_box
		multi.instance_count = transforms.size()
		for i in range(transforms.size()):
			multi.set_instance_transform(i, transforms[i])
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multi
		instance.material_override = batch["material"]
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)
	_box_batches.clear()

func _add_cylinder(object_name: String, radius: float, height_value: float, world_position: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = object_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height_value
	mesh.radial_segments = 16
	instance.mesh = mesh
	instance.position = world_position
	instance.material_override = _make_material(color, 0.42, 0.25)
	add_child(instance)
	return instance

func _build_environment() -> void:
	world_environment = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#16354c")
	sky_material.sky_horizon_color = Color("#9bb4c1")
	sky_material.ground_bottom_color = Color("#111b23")
	sky_material.ground_horizon_color = Color("#566b71")
	sky_material.sun_angle_max = 18.0
	sky.sky_material = sky_material
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = false
	env.fog_enabled = false
	world_environment.environment = env
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "StadiumKeyLight"
	sun.rotation_degrees = Vector3(-47.0, -27.0, 0.0)
	sun.light_energy = 1.05
	sun.shadow_enabled = false
	add_child(sun)

func _build_stadium() -> void:
	# Architectural bowl: layered stands, roof ring, tunnels and ad boards.
	var concrete := _make_material(Color("#293843"), 0.92)
	var dark_concrete := _make_material(Color("#172731"), 0.94)
	var seat_a := _make_material(Color("#344d5b"), 0.85)
	var seat_b := _make_material(Color("#526875"), 0.85)
	var roof_material := _make_material(Color("#293d49"), 0.72, 0.16)
	var stand_offset := FIELD_WIDTH * 0.5 + 4.0
	for side in [-1.0, 1.0]:
		for row in range(9):
			var depth := 4.0
			var height := 0.48
			var x: float = side * (stand_offset + float(row) * 0.53)
			var y := 0.38 + float(row) * 0.43
			var seat_material := seat_a if row % 2 == 0 else seat_b
			_add_box_mesh("StandTier", Vector3(depth, height, FIELD_LENGTH + 8.0), Vector3(x, y, 0), seat_material)
			_add_box_mesh("StandRiser", Vector3(depth, 0.12, FIELD_LENGTH + 8.0), Vector3(x, y - 0.26, 0), dark_concrete)

		var tunnel := _add_box_mesh("PlayersTunnel", Vector3(2.2, 2.6, 3.0), Vector3(side * (stand_offset + 1.0), 1.0, 0), dark_concrete)
		tunnel.name = "Tunnel_" + str(side)
		_add_box_mesh("RoofWing", Vector3(8.8, 0.48, FIELD_LENGTH + 11.0), Vector3(side * (stand_offset + 2.0), 6.2, 0), roof_material)
		_add_box_mesh("RoofTrim", Vector3(8.8, 0.12, FIELD_LENGTH + 11.0), Vector3(side * (stand_offset + 2.0), 6.0, 0), _make_material(Color("#82939a"), 0.52, 0.25))

	# End stands behind both goals.
	for end_sign in [-1.0, 1.0]:
		for row in range(7):
			var z: float = end_sign * (FIELD_LENGTH * 0.5 + 3.0 + float(row) * 0.5)
			var y := 0.34 + float(row) * 0.42
			var material := seat_a if row % 2 == 0 else seat_b
			_add_box_mesh("EndStandTier", Vector3(FIELD_WIDTH + 12.0, 0.42, 4.4), Vector3(0, y, z), material)
			_add_box_mesh("EndStandRiser", Vector3(FIELD_WIDTH + 12.0, 0.1, 4.4), Vector3(0, y - 0.24, z), dark_concrete)

	# Crowd is a single MultiMesh for low draw-call overhead.
	_build_crowd(stand_offset)

	# Floodlight masts and luminaires.
	for x_sign in [-1.0, 1.0]:
		for z_sign in [-1.0, 1.0]:
			var x: float = x_sign * (FIELD_WIDTH * 0.5 + 12.5)
			var z: float = z_sign * (FIELD_LENGTH * 0.5 + 10.0)
			_add_cylinder("FloodlightMast", 0.18, 13.5, Vector3(x, 6.75, z), Color("#667984"))
			_add_box_mesh("FloodlightHousing", Vector3(2.2, 0.35, 0.8), Vector3(x, 13.4, z), _make_emissive_material(Color("#dce5e8"), Color("#b9d4e5")))

	# Digital advertising boards on both touchlines.
	for side in [-1.0, 1.0]:
		var board := _add_box_mesh("LEDAdvertising", Vector3(0.25, 0.82, FIELD_LENGTH - 1.0), Vector3(side * (FIELD_WIDTH * 0.5 + 0.55), 0.75, 0), _make_emissive_material(Color("#0b9b9a"), Color("#0b5554")))
		board.name = "LED_Board_" + str(side)
		var board_label := Label3D.new()
		board_label.text = "FOOTBALL RIVALS   •   PLAY THE GAME"
		board_label.font_size = 54
		board_label.pixel_size = 0.008
		board_label.modulate = Color("#e8ffff")
		board_label.position = Vector3(side * (FIELD_WIDTH * 0.5 + 0.4), 1.2, 0)
		board_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(board_label)

func _build_crowd(stand_offset: float) -> void:
	# Flat, lit human silhouettes: one quad mesh and one MultiMesh draw per stand section.
	# This replaces hundreds of individual 3D capsules while keeping the stands populated.
	var quad := QuadMesh.new()
	quad.size = Vector2(0.52, 0.96)
	var crowd_shader := Shader.new()
	crowd_shader.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
void fragment() {
	vec2 p = UV;
	float head = 1.0 - smoothstep(0.075, 0.095, distance(p, vec2(0.5, 0.83)));
	float torso_width = mix(0.13, 0.22, smoothstep(0.18, 0.76, p.y));
	float torso = step(0.20, p.y) * (1.0 - step(0.76, p.y)) * (1.0 - smoothstep(torso_width - 0.025, torso_width, abs(p.x - 0.5)));
	float arms = step(0.28, p.y) * (1.0 - step(0.66, p.y)) * (1.0 - smoothstep(0.22, 0.25, abs(p.x - 0.5)));
	float legs = (1.0 - step(0.22, p.y)) * (1.0 - smoothstep(0.10, 0.13, abs(p.x - 0.5)));
	float silhouette = max(max(head, torso), max(arms, legs));
	if (silhouette < 0.5) discard;
	ALBEDO = COLOR.rgb * mix(0.78, 1.04, p.y);
	ROUGHNESS = 0.95;
}
"""
	var crowd_material := ShaderMaterial.new()
	crowd_material.shader = crowd_shader
	var instance := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var palette: Array[Color] = [
		Color("#d9e0e0"), Color("#203653"), Color("#a7473e"),
		Color("#c9a45d"), Color("#38644f"), Color("#efeee5"),
		Color("#795b86"), Color("#367184"), Color("#6f7b85")
	]
	for side in [-1.0, 1.0]:
		for row in range(2):
			for index in range(30):
				var z: float = -FIELD_LENGTH * 0.5 - 2.0 + float(index) * (FIELD_LENGTH + 4.0) / 29.0
				var x: float = side * (stand_offset - 1.7 + float(row) * 0.72)
				var y: float = 1.00 + float(row) * 0.52 + randf_range(-0.025, 0.025)
				var yaw: float = -PI * 0.5 if side > 0.0 else PI * 0.5
				var basis := Basis().rotated(Vector3.UP, yaw).scaled(Vector3(1.0, 1.0, 1.0))
				transforms.append(Transform3D(basis, Vector3(x, y, z)))
				colors.append(palette[randi_range(0, palette.size() - 1)])
	for end_sign in [-1.0, 1.0]:
		for row in range(2):
			for index in range(15):
				var x: float = -FIELD_WIDTH * 0.5 - 1.0 + float(index) * (FIELD_WIDTH + 2.0) / 14.0
				var z: float = end_sign * (FIELD_LENGTH * 0.5 + 2.0 + float(row) * 0.68)
				var y: float = 0.94 + float(row) * 0.48
				var yaw: float = PI if end_sign > 0.0 else 0.0
				transforms.append(Transform3D(Basis().rotated(Vector3.UP, yaw), Vector3(x, y, z)))
				colors.append(palette[randi_range(0, palette.size() - 1)])
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])
	instance.multimesh = mm
	instance.material_override = crowd_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	crowd_multimesh_instance = instance
	print("FOOTBALL_RIVALS_CROWD_INSTANCES=", transforms.size())

func _build_pitch() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.name = "PitchCollision"
	var floor_shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(FIELD_WIDTH, 0.3, FIELD_LENGTH)
	floor_shape.shape = box_shape
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.16
	add_child(floor_body)

	var turf := PlaneMesh.new()
	turf.size = Vector2(FIELD_WIDTH, FIELD_LENGTH)
		var grass_shader := Shader.new()
	grass_shader.code = """
	shader_type spatial;
	void fragment() {
	vec2 uv = UV * vec2(1.0, 1.0);
	float stripe = mod(floor(uv.y * 10.0), 2.0);
	float grain = fract(sin(dot(floor(uv * vec2(280.0, 150.0)), vec2(127.1, 311.7))) * 43758.5453);
	vec3 dark_grass = vec3(0.025, 0.145, 0.072);
	vec3 light_grass = vec3(0.035, 0.185, 0.088);
	vec3 turf_color = mix(dark_grass, light_grass, stripe * 0.42 + 0.24);
	turf_color *= 0.94 + grain * 0.10;
	ALBEDO = turf_color;
	ROUGHNESS = 0.98;
	}
	"""
	var grass_material := ShaderMaterial.new()
	grass_material.shader = grass_shader
	var field := MeshInstance3D.new()
	field.name = "GrassSurface"
	field.mesh = turf
	field.position.y = 0.0
	field.material_override = grass_material
	add_child(field)
	
	# Two shared materials keep mowing strips batched into a tiny number of draw calls.
	var strip_a := _make_material(Color("#246b3d"), 0.98)
	var strip_b := _make_material(Color("#2d7946"), 0.98)
	for row in range(10):
		var strip_mat := strip_a if row % 2 == 0 else strip_b
		_add_box_mesh("MowingStrip", Vector3(FIELD_WIDTH, 0.006, FIELD_LENGTH / 10.0), Vector3(0, 0.009, -FIELD_LENGTH * 0.5 + FIELD_LENGTH / 20.0 + float(row) * FIELD_LENGTH / 10.0), strip_mat)
	var line_material := _make_material(Color("#f0f3eb"), 0.88)
	_add_box_mesh("HalfwayLine", Vector3(FIELD_WIDTH, 0.022, 0.075), Vector3(0, 0.025, 0), line_material)
	_add_box_mesh("TouchlineLeft", Vector3(0.075, 0.022, FIELD_LENGTH), Vector3(-FIELD_WIDTH * 0.5, 0.025, 0), line_material)
	_add_box_mesh("TouchlineRight", Vector3(0.075, 0.022, FIELD_LENGTH), Vector3(FIELD_WIDTH * 0.5, 0.025, 0), line_material)
	_add_box_mesh("GoalLineNear", Vector3(FIELD_WIDTH, 0.022, 0.075), Vector3(0, 0.025, FIELD_LENGTH * 0.5), line_material)
	_add_box_mesh("GoalLineFar", Vector3(FIELD_WIDTH, 0.022, 0.075), Vector3(0, 0.025, -FIELD_LENGTH * 0.5), line_material)
	_add_penalty_box(1.0, line_material)
	_add_penalty_box(-1.0, line_material)
	_add_center_circle(line_material)
	_add_box_mesh("CenterSpot", Vector3(0.22, 0.025, 0.22), Vector3(0, 0.035, 0), line_material)
	_add_corner_marks(line_material)

func _add_penalty_box(sign_value: float, material: Material) -> void:
	var z: float = sign_value * (FIELD_LENGTH * 0.5 - 5.2)
	var front_z := sign_value * (FIELD_LENGTH * 0.5 - 10.2)
	_add_box_mesh("PenaltyLine", Vector3(13.0, 0.022, 0.075), Vector3(0, 0.03, front_z), material)
	for x in [-6.5, 6.5]:
		_add_box_mesh("PenaltySide", Vector3(0.075, 0.022, 10.2), Vector3(x, 0.03, z), material)
	var goal_area_z := sign_value * (FIELD_LENGTH * 0.5 - 1.8)
	_add_box_mesh("SixYardFront", Vector3(7.2, 0.022, 0.075), Vector3(0, 0.03, sign_value * (FIELD_LENGTH * 0.5 - 3.6)), material)
	for x in [-3.6, 3.6]:
		_add_box_mesh("SixYardSide", Vector3(0.075, 0.022, 3.6), Vector3(x, 0.03, goal_area_z), material)

func _add_center_circle(material: Material) -> void:
	var circle := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 5.85
	torus.outer_radius = 5.92
	torus.ring_segments = 96
	torus.rings = 6
	circle.mesh = torus
	circle.position.y = 0.03
	circle.material_override = material
	add_child(circle)

func _add_corner_marks(material: Material) -> void:
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var arc := TorusMesh.new()
			arc.inner_radius = 0.42
			arc.outer_radius = 0.49
			arc.ring_segments = 24
			arc.rings = 4
			post.mesh = arc
			post.position = Vector3(x * (FIELD_WIDTH * 0.5 - 0.55), 0.03, z * (FIELD_LENGTH * 0.5 - 0.55))
			post.material_override = material
			add_child(post)

func _build_goals() -> void:
	_create_goal(-FIELD_LENGTH * 0.5 - 0.24)
	_create_goal(FIELD_LENGTH * 0.5 + 0.24)

func _create_goal(z: float) -> void:
	var width := GOAL_HALF_WIDTH * 2.0
	var depth := 2.1
	var white := _make_material(Color("#edf2ef"), 0.42, 0.18)
	for x in [-GOAL_HALF_WIDTH, GOAL_HALF_WIDTH]:
		_add_cylinder("GoalPost", 0.095, 2.45, Vector3(x, 1.22, z), Color("#f4f7f1"))
	_add_box_mesh("GoalCrossbar", Vector3(width, 0.16, 0.16), Vector3(0, 2.45, z), white)
	var net_mat := _make_material(Color("#d9e2df"), 0.78)
	for i in range(13):
		var x: float = -GOAL_HALF_WIDTH + float(i) * width / 12.0
		_add_box_mesh("GoalNetVertical", Vector3(0.025, 2.3, depth), Vector3(x, 1.15, z + (depth * 0.5 if z > 0 else -depth * 0.5)), net_mat)
	for i in range(8):
		var y := 0.16 + float(i) * 2.15 / 7.0
		_add_box_mesh("GoalNetHorizontal", Vector3(width, 0.025, depth), Vector3(0, y, z + (depth * 0.5 if z < 0 else -depth * 0.5)), net_mat)

func _spawn_teams() -> void:
	home_players.clear()
	away_players.clear()
	all_players.clear()
	var home_kit := Color("#e8edf3")
	var home_shorts := Color("#162c4d")
	var home_socks := Color("#e8edf3")
	var away_kit := Color("#cf3c37")
	var away_shorts := Color("#f1f1eb")
	var away_socks := Color("#cf3c37")
	var skins := [Color("#a96e4f"), Color("#d1a07d"), Color("#8d5b42")]

	home_players.append(_spawn_player("Avery Cole", 9, 0, "striker", home_kit, home_shorts, home_socks, skins[0], Vector3(0, 0, 11), true))
	home_players.append(_spawn_player("Mason Reed", 7, 0, "support", home_kit, home_shorts, home_socks, skins[1], Vector3(-5.4, 0, 7.2)))
	home_players.append(_spawn_player("Theo Park", 1, 0, "goalkeeper", home_kit, home_shorts, home_socks, skins[2], Vector3(0, 0, 19.5)))

	away_players.append(_spawn_player("Leo Costa", 10, 1, "striker", away_kit, away_shorts, away_socks, skins[1], Vector3(0, 0, -11)))
	away_players.append(_spawn_player("Noah Bell", 11, 1, "support", away_kit, away_shorts, away_socks, skins[0], Vector3(-5.4, 0, -7.2)))
	away_players.append(_spawn_player("Kai Morgan", 1, 1, "goalkeeper", away_kit, away_shorts, away_socks, skins[2], Vector3(0, 0, -19.5)))
	all_players = home_players + away_players

func _spawn_player(display_name: String, number: int, team: int, role: String, kit: Color, shorts: Color, socks: Color, skin: Color, spawn_position: Vector3, human: bool = false) -> FootballerActor:
	var actor := PLAYER_SCRIPT.new() as FootballerActor
	var actor_model: PackedScene = model_scene if human or low_model_scene == null else low_model_scene
	actor.configure(actor_model, display_name, number, team, role, kit, shorts, socks, skin, human, not human)
	actor.position = spawn_position
	add_child(actor)
	return actor

func _build_ball() -> void:
	ball = RigidBody3D.new()
	ball.name = "MatchBall"
	ball.mass = 0.43
	ball.position = Vector3(0, 0.45, 0)
	ball.linear_damp = 0.18
	ball.angular_damp = 0.25
	ball.continuous_cd = true
	ball.can_sleep = false
	ball.collision_layer = 1
	ball.collision_mask = 3
	var physics := PhysicsMaterial.new()
	physics.bounce = 0.28
	physics.friction = 0.78
	ball.physics_material_override = physics

	var collision := CollisionShape3D.new()
	var sphere_shape := SphereShape3D.new()
	sphere_shape.radius = BALL_RADIUS
	collision.shape = sphere_shape
	ball.add_child(collision)

	var visual := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = BALL_RADIUS
	sphere.height = BALL_RADIUS * 2.0
	sphere.radial_segments = 32
	sphere.rings = 20
	visual.mesh = sphere
	var ball_shader := Shader.new()
	ball_shader.code = "shader_type spatial; void fragment(){ vec2 p=UV*vec2(10.0,5.0); float tile=mod(floor(p.x)+floor(p.y),2.0); float seam=step(0.94,fract(p.x))*0.6+step(0.94,fract(p.y))*0.6; ALBEDO=mix(vec3(0.025,0.035,0.04),vec3(0.94,0.95,0.91),step(0.5,tile)); ALBEDO=mix(ALBEDO,vec3(0.08),clamp(seam,0.0,1.0)); ROUGHNESS=0.28; }"
	var ball_material := ShaderMaterial.new()
	ball_material.shader = ball_shader
	visual.material_override = ball_material
	ball.add_child(visual)
	add_child(ball)

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.name = "PlayerFollowCamera"
	camera.fov = 60.0
	camera.near = 0.05
	camera.far = 150.0
	camera.position = Vector3(0, 4.2, 18.0)
	camera.current = true
	add_child(camera)
	camera.look_at(Vector3(0, 1.5, 5.0), Vector3.UP)

func _build_hud() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.name = "MatchHUD"
	ui_layer.layer = 20
	add_child(ui_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(root)

	var score_panel := _make_panel()
	score_panel.anchor_left = 0.5
	score_panel.anchor_right = 0.5
	score_panel.anchor_top = 0.02
	score_panel.anchor_bottom = 0.02
	score_panel.offset_left = -190
	score_panel.offset_right = 190
	score_panel.offset_top = 0
	score_panel.offset_bottom = 66
	root.add_child(score_panel)

	var score_box := HBoxContainer.new()
	score_box.alignment = BoxContainer.ALIGNMENT_CENTER
	score_box.add_theme_constant_override("separation", 18)
	score_panel.add_child(score_box)
	score_label = _make_label("NORTHBRIDGE  0  -  0  RIVERSIDE", 24, Color.WHITE)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_box.add_child(score_label)

	timer_label = _make_label("03:00", 18, Color("#dce8eb"))
	timer_label.anchor_left = 0.43
	timer_label.anchor_right = 0.57
	timer_label.anchor_top = 0.12
	timer_label.anchor_bottom = 0.18
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(timer_label)

	status_label = _make_label("MATCH DAY", 15, Color("#e5eff2"))
	status_label.anchor_left = 0.35
	status_label.anchor_right = 0.65
	status_label.anchor_top = 0.2
	status_label.anchor_bottom = 0.25
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(status_label)

	fps_label = _make_label("FPS --", 13, Color("#d4e2e7"))
	fps_label.anchor_left = 1.0
	fps_label.anchor_right = 1.0
	fps_label.anchor_top = 0.02
	fps_label.anchor_bottom = 0.02
	fps_label.offset_left = -96
	fps_label.offset_right = -18
	fps_label.offset_top = 16
	fps_label.offset_bottom = 38
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(fps_label)

	analog_stick = STICK_SCRIPT.new() as AnalogStick
	analog_stick.anchor_left = 0.0
	analog_stick.anchor_right = 0.0
	analog_stick.anchor_top = 1.0
	analog_stick.anchor_bottom = 1.0
	analog_stick.offset_left = 24
	analog_stick.offset_right = 200
	analog_stick.offset_top = -200
	analog_stick.offset_bottom = -24
	analog_stick.z_index = 30
	analog_stick.value_changed.connect(_on_stick_changed)
	root.add_child(analog_stick)

	var sprint := _make_action_button(root, "DEPAR", 1, -294, -115, -202, -23, Color("#236f68"))
	sprint.button_down.connect(_set_sprint.bind(true))
	sprint.button_up.connect(_set_sprint.bind(false))
	sprint_button = sprint

	var pass_button := _make_action_button(root, "PAS", 1, -194, -94, -102, -22, Color("#26577d"))
	pass_button.pressed.connect(_pass_ball)

	shot_button = _make_action_button(root, "ŞUT", 1, -94, -118, -12, -24, Color("#a63a35"))
	shot_button.button_down.connect(_begin_shot_charge)
	shot_button.button_up.connect(_release_shot)

	var tackle := _make_action_button(root, "TOP KAP", 1, -194, -196, -102, -124, Color("#5b4c83"))
	tackle.pressed.connect(_tackle)

	var switch_button := _make_action_button(root, "OYUNCU", 1, -94, -204, -12, -126, Color("#3e5e71"))
	switch_button.pressed.connect(_switch_player)

	player_name_label = _make_label("9  AVERY COLE", 17, Color("#f7f9f6"))
	player_name_label.anchor_left = 0.5
	player_name_label.anchor_right = 0.5
	player_name_label.anchor_top = 1.0
	player_name_label.anchor_bottom = 1.0
	player_name_label.offset_left = -120
	player_name_label.offset_right = 120
	player_name_label.offset_top = -62
	player_name_label.offset_bottom = -38
	player_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(player_name_label)

	stamina_bar = ProgressBar.new()
	stamina_bar.min_value = 0
	stamina_bar.max_value = 100
	stamina_bar.value = 100
	stamina_bar.show_percentage = false
	stamina_bar.anchor_left = 0.5
	stamina_bar.anchor_right = 0.5
	stamina_bar.anchor_top = 1.0
	stamina_bar.anchor_bottom = 1.0
	stamina_bar.offset_left = -90
	stamina_bar.offset_right = 90
	stamina_bar.offset_top = -34
	stamina_bar.offset_bottom = -26
	root.add_child(stamina_bar)

func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.015, 0.045, 0.065, 0.78)
	style.border_color = Color(0.7, 0.84, 0.88, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(16)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	panel.add_theme_stylebox_override("panel", style)
	return panel

func _make_label(text_value: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	return label

func _make_action_button(parent: Control, title: String, horizontal_anchor: int, left_offset: float, top_offset: float, right_offset: float, bottom_offset: float, tint: Color) -> Button:
	var button := Button.new()
	button.text = title
	button.anchor_left = float(horizontal_anchor)
	button.anchor_right = float(horizontal_anchor)
	button.anchor_top = 1.0
	button.anchor_bottom = 1.0
	button.offset_left = left_offset
	button.offset_right = right_offset
	button.offset_top = top_offset
	button.offset_bottom = bottom_offset
	button.custom_minimum_size = Vector2(right_offset - left_offset, bottom_offset - top_offset)
	button.z_index = 35
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", Color.WHITE)
	var style := StyleBoxFlat.new()
	style.bg_color = tint.darkened(0.35)
	style.border_color = tint.lightened(0.6)
	style.set_border_width_all(2)
	style.set_corner_radius_all(20)
	button.add_theme_stylebox_override("normal", style)
	var pressed := style.duplicate()
	pressed.bg_color = tint
	button.add_theme_stylebox_override("pressed", pressed)
	parent.add_child(button)
	return button

func _input(event: InputEvent) -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		if event.pressed and camera_drag_finger == -1 and event.position.x > viewport_size.x * 0.46 and event.position.y < viewport_size.y * 0.62:
			camera_drag_finger = event.index
			last_camera_touch = event.position
		elif not event.pressed and event.index == camera_drag_finger:
			camera_drag_finger = -1
	elif event is InputEventScreenDrag and event.index == camera_drag_finger:
		var drag_delta: Vector2 = event.position - last_camera_touch
		camera_yaw_offset = clampf(camera_yaw_offset - drag_delta.x * 0.006, -1.25, 1.25)
		camera_pitch_offset = clampf(camera_pitch_offset + drag_delta.y * 0.003, -0.45, 0.65)
		last_camera_touch = event.position

func _start_match() -> void:
	score_home = 0
	score_away = 0
	time_left = MATCH_SECONDS
	camera_yaw_offset = 0.0
	camera_pitch_offset = 0.0
	match_running = true
	status_label.text = "KICK OFF"
	_reset_positions()
	_update_hud()

func _reset_positions() -> void:
	ball.global_position = Vector3(0, 0.48, 0)
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	home_players[0].global_position = Vector3(0, 0, 10.5)
	home_players[1].global_position = Vector3(-5.2, 0, 7.0)
	home_players[2].global_position = Vector3(0, 0, FIELD_LENGTH * 0.5 - 2.5)
	away_players[0].global_position = Vector3(0, 0, -10.5)
	away_players[1].global_position = Vector3(-5.2, 0, -7.0)
	away_players[2].global_position = Vector3(0, 0, -FIELD_LENGTH * 0.5 + 2.5)
	for actor in all_players:
		actor.set_move_direction(Vector3.ZERO)
	controlled_player = home_players[0]

func _process(delta: float) -> void:
	if not match_running:
		return
	time_left = maxf(0.0, time_left - delta)
	fps_sample_timer -= delta
	if fps_sample_timer <= 0.0:
		fps_sample_timer = 1.0
		var measured_fps := float(Engine.get_frames_per_second())
		_fps_average = lerpf(_fps_average, measured_fps, 0.35)
		if _fps_average < 25.0:
			dynamic_render_scale = maxf(0.55, dynamic_render_scale - 0.06)
		elif _fps_average > 29.0:
			dynamic_render_scale = minf(0.82, dynamic_render_scale + 0.025)
		get_viewport().scaling_3d_scale = dynamic_render_scale
		if fps_label:
			fps_label.text = "FPS %d · %d%%" % [int(measured_fps), int(dynamic_render_scale * 100.0)]
	action_cooldown = maxf(0.0, action_cooldown - delta)
	goal_reset_lock = maxf(0.0, goal_reset_lock - delta)
	ai_tick -= delta
	goal_flash_time = maxf(0.0, goal_flash_time - delta)
	if time_left <= 0.0:
		_finish_match()
		return
	if shot_held:
		shot_charge = minf(1.0, shot_charge + delta * 0.78)
	_update_camera(delta)
	_update_hud()

func _physics_process(delta: float) -> void:
	if not match_running:
		return
	_update_human_movement()
	if ai_tick <= 0.0:
		ai_tick = 0.16
		_update_all_ai()
	_update_ball_proximity()
	_update_dribble_assist(delta)
	_check_goal()
	_keep_ball_in_play()

func _update_human_movement() -> void:
	if not controlled_player or not analog_stick:
		return
	# Camera-relative movement: stick up always moves toward the top of the view.
	var camera_forward := -camera.global_transform.basis.z
	camera_forward.y = 0.0
	camera_forward = camera_forward.normalized()
	var camera_right := camera.global_transform.basis.x
	camera_right.y = 0.0
	camera_right = camera_right.normalized()
	var input_value: Vector2 = analog_stick.value
	var direction := camera_right * input_value.x + camera_forward * -input_value.y
	if direction.length() > 1.0:
		direction = direction.normalized()
	controlled_player.set_move_direction(direction, sprint_held)

func _update_all_ai() -> void:
	for actor in all_players:
		if actor == controlled_player:
			continue
		_update_ai_actor(actor)

func _update_ai_actor(actor: FootballerActor) -> void:
	var own_team := home_players if actor.team_id == 0 else away_players
	var opponents := away_players if actor.team_id == 0 else home_players
	var attack_direction := -1.0 if actor.team_id == 0 else 1.0
	var goal_position := Vector3(0, 0.2, -FIELD_LENGTH * 0.5 - 1.0) if actor.team_id == 0 else Vector3(0, 0.2, FIELD_LENGTH * 0.5 + 1.0)
	var my_distance := actor.global_position.distance_to(ball.global_position)
	var closest_own := _closest_to_ball(own_team)
	var closest_opponent := _closest_to_ball(opponents)
	var target := actor.global_position
	var should_chase := actor.role != "goalkeeper" and (actor == closest_own or (actor.role == "striker" and my_distance < 12.0))

	if should_chase:
		target = ball.global_position
		target.y = 0.0
	elif actor.role == "striker":
		target = ball.global_position + Vector3(0, 0, attack_direction * 3.0)
		target.x = clampf(target.x, -FIELD_WIDTH * 0.32, FIELD_WIDTH * 0.32)
	elif actor.role == "support":
		target = ball.global_position + Vector3(-attack_direction * 5.0, 0, attack_direction * 4.0)
		target.x = clampf(target.x, -FIELD_WIDTH * 0.36, FIELD_WIDTH * 0.36)
	elif actor.role == "goalkeeper":
		var keeper_line := FIELD_LENGTH * 0.5 - 1.7 if actor.team_id == 0 else -FIELD_LENGTH * 0.5 + 1.7
		var keeper_x := clampf(ball.global_position.x * 0.72, -GOAL_HALF_WIDTH + 0.55, GOAL_HALF_WIDTH - 0.55)
		var keeper_z := keeper_line
		if absf(ball.global_position.z - keeper_line) < 7.0:
			keeper_z = lerpf(keeper_line, ball.global_position.z, 0.18)
		target = Vector3(keeper_x, 0.0, keeper_z)
	else:
		target = ball.global_position + Vector3(-attack_direction * 4.5, 0, attack_direction * 4.0)

	target.x = clampf(target.x, -13.65, 13.65)
	target.z = clampf(target.z, -20.65, 20.65)
	var to_target := target - actor.global_position
	to_target.y = 0.0
	var direction := to_target.normalized() if to_target.length() > 0.5 else Vector3.ZERO
	var separation := Vector3.ZERO
	for teammate in own_team:
		if teammate == actor:
			continue
		var offset := actor.global_position - teammate.global_position
		offset.y = 0.0
		var separation_distance := offset.length()
		if separation_distance > 0.01 and separation_distance < 1.7:
			separation += offset.normalized() * (1.7 - separation_distance)
	if separation.length() > 0.01:
		direction = (direction + separation * 0.85).normalized()
	var sprint := my_distance > 7.0 and should_chase and actor.stamina > 20.0
	actor.set_move_direction(direction, sprint)
	actor.set_ball_close(my_distance < 1.5)

	var cooldown_key := str(actor.get_instance_id())
	var cooldown := float(ai_cooldowns.get(cooldown_key, randf_range(0.2, 0.7)))
	cooldown = maxf(0.0, cooldown - 0.16)
	ai_cooldowns[cooldown_key] = cooldown

	if actor.role == "goalkeeper" and my_distance < 1.45 and actor == closest_own and cooldown <= 0.0:
		var keeper_action := "diveLeft" if ball.global_position.x < actor.global_position.x else "diveRight"
		actor.play_action(keeper_action, 0.7)
		_kick_ball_to(Vector3(0.0, 0.35, actor.global_position.z + attack_direction * 9.0), 10.0, 0.35)
		ai_cooldowns[cooldown_key] = 1.4
		status_label.text = "KALECİ MÜDAHALESİ"
	elif my_distance < 1.35 and actor == closest_own and cooldown <= 0.0:
		var goal_distance := actor.global_position.distance_to(goal_position)
		var forward := Vector3(0, 0, attack_direction)
		var goal_delta := goal_position - actor.global_position
		goal_delta.y = 0.0
		var shot_lane := absf(actor.global_position.x) < 5.2
		if goal_distance < 14.0 and shot_lane:
			_ai_shoot(actor, goal_position)
			ai_cooldowns[cooldown_key] = 1.0
		else:
			var receiver := _best_pass_target(actor, own_team, goal_position)
			if receiver and receiver.global_position.distance_to(actor.global_position) > 4.0:
				_ai_pass(actor, receiver)
				ai_cooldowns[cooldown_key] = 0.9
			else:
				actor.set_move_direction(forward * 0.85 + Vector3(actor.global_position.x * -0.025, 0, 0), false)

func _closest_to_ball(team: Array[FootballerActor]) -> FootballerActor:
	var closest: FootballerActor
	var best := INF
	for actor in team:
		var distance := actor.global_position.distance_to(ball.global_position)
		if distance < best:
			best = distance
			closest = actor
	return closest

func _best_pass_target(actor: FootballerActor, teammates: Array[FootballerActor], goal_position: Vector3) -> FootballerActor:
	var best_player: FootballerActor
	var best_score := -INF
	for teammate in teammates:
		if teammate == actor:
			continue
		var distance := actor.global_position.distance_to(teammate.global_position)
		if distance < 3.0 or distance > 21.0:
			continue
		var progress := (teammate.global_position.z < actor.global_position.z) if actor.team_id == 0 else (teammate.global_position.z > actor.global_position.z)
		var score := (24.0 - distance) + (5.0 if progress else 0.0) - absf(teammate.global_position.x) * 0.08
		if score > best_score:
			best_score = score
			best_player = teammate
	return best_player

func _update_ball_proximity() -> void:
	for actor in all_players:
		var distance := actor.global_position.distance_to(ball.global_position)
		actor.set_ball_close(distance < 1.35)

func _update_dribble_assist(delta: float) -> void:
	if controlled_player.global_position.distance_to(ball.global_position) < 1.5:
		var direction := controlled_player.get_forward_direction()
		var target := controlled_player.global_position + direction * 1.0 + Vector3.UP * 0.38
		var force := (target - ball.global_position) * 18.0 - ball.linear_velocity * 2.1
		ball.apply_central_force(force * ball.mass)
		if ball.linear_velocity.length() > 13.0:
			ball.linear_velocity = ball.linear_velocity.normalized() * 13.0

func _begin_shot_charge() -> void:
	shot_held = true
	shot_charge = 0.0

func _release_shot() -> void:
	if not shot_held:
		return
	shot_held = false
	_shoot_ball(shot_charge)
	shot_charge = 0.0

func _shoot_ball(charge: float) -> void:
	if action_cooldown > 0.0:
		return
	var distance := controlled_player.global_position.distance_to(ball.global_position)
	if distance > 2.15:
		status_label.text = "TOPA YAKLAŞ"
		return
	var attack_sign := -1.0 if controlled_player.team_id == 0 else 1.0
	var target := Vector3(randf_range(-1.2, 1.2), 0.4, attack_sign * (FIELD_LENGTH * 0.5 + 3.0))
	var direction := (target - ball.global_position).normalized()
	var power := lerpf(8.0, 18.0, clampf(charge, 0.0, 1.0))
	ball.linear_velocity *= 0.3
	ball.apply_central_impulse(direction * power + Vector3.UP * (1.0 + charge * 2.0))
	ball.apply_torque_impulse(Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)))
	controlled_player.play_action("shoot", 0.55)
	action_cooldown = 0.7
	status_label.text = "ŞUT!"

func _pass_ball() -> void:
	if action_cooldown > 0.0:
		return
	if controlled_player.global_position.distance_to(ball.global_position) > 2.1:
		status_label.text = "PAS İÇİN TOPA YAKLAŞ"
		return
	var teammates := home_players if controlled_player.team_id == 0 else away_players
	var target_player := _best_pass_target(controlled_player, teammates, Vector3.ZERO)
	if not target_player:
		status_label.text = "PAS HEDEFİ YOK"
		return
	var target := target_player.global_position + target_player.get_forward_direction() * 1.2
	_kick_ball_to(target, 8.5, 0.55)
	controlled_player.play_action("pass", 0.42)
	action_cooldown = 0.45
	status_label.text = "PAS!"

func _ai_pass(actor: FootballerActor, receiver: FootballerActor) -> void:
	var target := receiver.global_position + receiver.get_forward_direction() * 0.9
	_kick_ball_to(target, 7.8, 0.48)
	actor.play_action("pass", 0.4)

func _ai_shoot(actor: FootballerActor, goal_position: Vector3) -> void:
	_kick_ball_to(goal_position, 12.5, 1.15)
	actor.play_action("shoot", 0.55)

func _kick_ball_to(target: Vector3, power: float, lift: float) -> void:
	var direction := target - ball.global_position
	direction.y = 0.0
	direction = direction.normalized()
	ball.linear_velocity *= 0.28
	ball.apply_central_impulse(direction * power + Vector3.UP * lift)

func _tackle() -> void:
	if action_cooldown > 0.0:
		return
	var opponents := away_players if controlled_player.team_id == 0 else home_players
	var target_player := _closest_to_ball(opponents)
	if not target_player or controlled_player.global_position.distance_to(target_player.global_position) > 2.1:
		status_label.text = "RAKİBE YAKLAŞ"
		return
	var direction := (ball.global_position - controlled_player.global_position)
	direction.y = 0.0
	if direction.length() < 0.2:
		direction = controlled_player.get_forward_direction()
	ball.apply_central_impulse(direction.normalized() * 6.5 + Vector3.UP * 0.3)
	controlled_player.play_action("tackle", 0.55)
	action_cooldown = 0.75
	status_label.text = "MÜDAHALE!"

func _switch_player() -> void:
	var teammates := home_players if controlled_player.team_id == 0 else away_players
	var closest := _closest_to_ball(teammates)
	if closest:
		controlled_player = closest
		player_name_label.text = "%d  %s" % [controlled_player.shirt_number, controlled_player.player_name]
		status_label.text = "OYUNCU DEĞİŞTİ"

func _set_sprint(value: bool) -> void:
	sprint_held = value

func _on_stick_changed(_value: Vector2) -> void:
	pass

func _update_camera(delta: float) -> void:
	if not controlled_player:
		return
	var attack_forward := Vector3(0.0, 0.0, -1.0) if controlled_player.team_id == 0 else Vector3(0.0, 0.0, 1.0)
	var forward := attack_forward.rotated(Vector3.UP, camera_yaw_offset).normalized()
	var desired_position := controlled_player.global_position - forward * 6.1 + Vector3.UP * (2.9 + camera_pitch_offset * 1.8)
	camera.global_position = camera.global_position.lerp(desired_position, minf(delta * 6.5, 1.0))
	var look_target := controlled_player.global_position + forward * 3.8 + Vector3.UP * (1.35 - camera_pitch_offset * 0.38)
	camera.look_at(look_target, Vector3.UP)

func _keep_ball_in_play() -> void:
	if goal_reset_lock > 0.0:
		return
	if absf(ball.global_position.x) > FIELD_WIDTH * 0.5 + 1.0 or absf(ball.global_position.z) > FIELD_LENGTH * 0.5 + 3.0:
		ball_outside_timer += get_physics_process_delta_time()
		if ball_outside_timer > 0.25:
			var reset_position := ball.global_position
			reset_position.x = clampf(reset_position.x, -FIELD_WIDTH * 0.5 + 0.5, FIELD_WIDTH * 0.5 - 0.5)
			reset_position.z = clampf(reset_position.z, -FIELD_LENGTH * 0.5 + 0.5, FIELD_LENGTH * 0.5 - 0.5)
			reset_position.y = BALL_RADIUS + 0.08
			ball.global_position = reset_position
			ball.linear_velocity = Vector3.ZERO
			ball.angular_velocity = Vector3.ZERO
			ball_outside_timer = 0.0
			status_label.text = "TOP OYUNDA KALSIN"
	else:
		ball_outside_timer = 0.0

func _check_goal() -> void:
	if goal_reset_lock > 0.0:
		return
	if absf(ball.global_position.x) > GOAL_HALF_WIDTH or ball.global_position.y > 2.9:
		return
	if ball.global_position.z < -FIELD_LENGTH * 0.5 - 0.3:
		score_home += 1
		_goal_scored("NORTHBRIDGE GOL!")
	elif ball.global_position.z > FIELD_LENGTH * 0.5 + 0.3:
		score_away += 1
		_goal_scored("RIVERSIDE GOL!")

func _goal_scored(message: String) -> void:
	goal_reset_lock = 1.8
	goal_flash_time = 1.4
	status_label.text = message
	_update_hud()
	await get_tree().create_timer(1.25).timeout
	if not match_running:
		return
	_reset_positions()

func _restart_match(overlay: PanelContainer) -> void:
	if is_instance_valid(overlay):
		overlay.queue_free()
	_start_match()

func _finish_match() -> void:
	match_running = false
	status_label.text = "MAÇ BİTTİ"
	var overlay := _make_panel()
	overlay.anchor_left = 0.5
	overlay.anchor_right = 0.5
	overlay.anchor_top = 0.5
	overlay.anchor_bottom = 0.5
	overlay.offset_left = -180
	overlay.offset_right = 180
	overlay.offset_top = -90
	overlay.offset_bottom = 90
	ui_layer.add_child(overlay)
	var box := VBoxContainer.new()
	overlay.add_child(box)
	var result := _make_label("FULL TIME", 27, Color.WHITE)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(result)
	var scores := _make_label("%d  -  %d" % [score_home, score_away], 32, Color("#e6f0f2"))
	scores.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(scores)
	var replay := _make_action_button(box, "YENİDEN OYNA", 0, 0, 0, 0, 0, Color("#26796c"))
	replay.anchor_left = 0
	replay.anchor_right = 0
	replay.anchor_top = 0
	replay.anchor_bottom = 0
	replay.custom_minimum_size = Vector2(230, 48)
	replay.pressed.connect(_restart_match.bind(overlay))

func _update_hud() -> void:
	score_label.text = "NORTHBRIDGE  %d  -  %d  RIVERSIDE" % [score_home, score_away]
	var total := int(ceil(time_left))
	timer_label.text = "%02d:%02d" % [int(total / 60), total % 60]
	if controlled_player:
		player_name_label.text = "%d  %s" % [controlled_player.shirt_number, controlled_player.player_name]
		stamina_bar.value = controlled_player.stamina

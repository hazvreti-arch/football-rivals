extends CharacterBody3D
class_name FootballerActor

const WALK_SPEED := 4.4
const RUN_SPEED := 7.0
const ACCELERATION := 13.5
const TURN_SPEED := 8.5

var player_name := "Avery Cole"
var shirt_number := 9
var team_id := 0
var role := "striker"
var shirt_color := Color("#f0f4f8")
var shorts_color := Color("#182a4a")
var socks_color := Color("#f0f4f8")
var skin_color := Color("#b98262")
var is_human := false

var _model_scene: PackedScene
var _visual_root: Node3D
var _animation_player: AnimationPlayer
var _move_direction := Vector3.ZERO
var _wants_sprint := false
var _action_timer := 0.0
var _action_name := ""
var _locomotion_name := "idle"
var _ball_close := false
var stamina := 100.0
var current_speed := 0.0
var _low_frequency_animation := false
var _animation_accumulator := 0.0
var _ground_shadow: MeshInstance3D
const FIELD_LIMIT_X := 14.15
const FIELD_LIMIT_Z := 21.15

func configure(model_scene: PackedScene, display_name: String, number: int, team: int, player_role: String, kit: Color, shorts: Color, socks: Color, skin: Color, human_controlled: bool = false, low_frequency_animation: bool = false) -> void:
	_model_scene = model_scene
	player_name = display_name
	shirt_number = number
	team_id = team
	role = player_role
	shirt_color = kit
	shorts_color = shorts
	socks_color = socks
	skin_color = skin
	is_human = human_controlled
	_low_frequency_animation = low_frequency_animation

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.22
	floor_max_angle = deg_to_rad(48.0)
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.72
	collision.shape = capsule
	collision.position.y = 0.86
	add_child(collision)
	_create_ground_shadow()

	_visual_root = Node3D.new()
	_visual_root.name = "AnimatedVisual"
	# Imported glTF player faces Godot's forward axis (-Z).
	_visual_root.rotation.y = 0.0 if team_id == 0 else PI
	add_child(_visual_root)
	if _model_scene:
		var model := _model_scene.instantiate()
		model.name = "FootballerModel"
		_visual_root.add_child(model)
		_apply_kit_materials(model)
		_animation_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if _animation_player and _low_frequency_animation:
			_animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if not _animation_player:
		_build_visual_fallback()
	_create_player_label()
	_play_locomotion("idle")


func _create_ground_shadow() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.95, 0.62)
	_ground_shadow = MeshInstance3D.new()
	_ground_shadow.name = "SoftContactShadow"
	_ground_shadow.mesh = quad
	_ground_shadow.rotation_degrees.x = -90.0
	_ground_shadow.position.y = 0.025
	_ground_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shadow_shader := Shader.new()
	shadow_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
void fragment() {
	float d = distance(UV, vec2(0.5));
	float alpha = 0.25 * (1.0 - smoothstep(0.12, 0.50, d));
	ALBEDO = vec3(0.008, 0.014, 0.012);
	ALPHA = alpha;
}
"""
	var shadow_material := ShaderMaterial.new()
	shadow_material.shader = shadow_shader
	_ground_shadow.material_override = shadow_material
	add_child(_ground_shadow)

func get_animation_names() -> PackedStringArray:
	if not _animation_player:
		return PackedStringArray()
	return _animation_player.get_animation_list()

func _build_visual_fallback() -> void:
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.34
	capsule.height = 1.45
	body.mesh = capsule
	body.position.y = 0.78
	var mat := StandardMaterial3D.new()
	mat.albedo_color = shirt_color
	body.material_override = mat
	_visual_root.add_child(body)
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.19
	sphere.height = 0.38
	head.mesh = sphere
	head.position.y = 1.63
	var skin := StandardMaterial3D.new()
	skin.albedo_color = skin_color
	head.material_override = skin
	_visual_root.add_child(head)

func _apply_kit_materials(model: Node) -> void:
	var mesh_nodes := model.find_children("*", "MeshInstance3D", true, false)
	for node in mesh_nodes:
		var mesh_instance := node as MeshInstance3D
		if not mesh_instance or not mesh_instance.mesh:
			continue
		for surface in range(mesh_instance.mesh.get_surface_count()):
			var original := mesh_instance.mesh.surface_get_material(surface)
			if not original:
				continue
			var material_name: String = original.resource_name.to_lower()
			var surface_name: String = mesh_instance.mesh.surface_get_name(surface).to_lower()
			var key: String = material_name + " " + surface_name
			var replacement := original.duplicate() as StandardMaterial3D
			if not replacement:
				continue
			var source_color := replacement.albedo_color
			var likely_skin := source_color.r > source_color.g * 1.12 and source_color.g > source_color.b * 1.06
			var likely_blue_green_kit := source_color.g > source_color.r * 1.18 and source_color.b > source_color.r * 1.12
			if key.contains("skin") or key.contains("face") or likely_skin:
				replacement.albedo_color = skin_color
			elif key.contains("shirt") or key.contains("jersey") or key.contains("top") or likely_blue_green_kit:
				replacement.albedo_color = shirt_color
			elif key.contains("short") or key.contains("trouser"):
				replacement.albedo_color = shorts_color
			elif key.contains("sock") or key.contains("collar"):
				replacement.albedo_color = socks_color
			replacement.roughness = 0.82
			mesh_instance.set_surface_override_material(surface, replacement)

func _create_player_label() -> void:
	var label := Label3D.new()
	label.name = "PlayerNumber"
	label.text = str(shirt_number)
	label.position = Vector3(0.0, 1.92, 0.0)
	label.font_size = 30
	label.pixel_size = 0.006
	label.modulate = Color.WHITE
	label.outline_size = 6
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)

func set_move_direction(direction: Vector3, sprint: bool = false) -> void:
	direction.y = 0.0
	if direction.length() > 1.0:
		direction = direction.normalized()
	_move_direction = direction
	_wants_sprint = sprint and stamina > 3.0

func set_ball_close(value: bool) -> void:
	_ball_close = value

func get_forward_direction() -> Vector3:
	return ( _visual_root.global_transform.basis * Vector3.FORWARD).normalized()

func get_facing_direction() -> Vector3:
	return get_forward_direction()

func play_action(action: String, lock_seconds: float = -1.0) -> void:
	if not _animation_player:
		_action_name = action
		_action_timer = maxf(lock_seconds, 0.25)
		return
	if not _animation_player.has_animation(action):
		return
	_action_name = action
	var clip := _animation_player.get_animation(action)
	_action_timer = lock_seconds if lock_seconds > 0.0 else maxf(clip.length, 0.25)
	_animation_player.play(action, 0.07)

func _physics_process(delta: float) -> void:
	if _action_timer > 0.0:
		_action_timer = maxf(0.0, _action_timer - delta)
		if _action_timer <= 0.0:
			_action_name = ""
	var moving := _move_direction.length() > 0.08
	var target_speed := RUN_SPEED if _wants_sprint else WALK_SPEED
	if not moving:
		target_speed = 0.0
	current_speed = move_toward(current_speed, target_speed, ACCELERATION * delta)
	velocity.x = _move_direction.x * current_speed
	velocity.z = _move_direction.z * current_speed
	velocity.y -= 22.0 * delta
	move_and_slide()
	# Hard playable-area bounds stop AI and user players falling into the stands.
	var bounded_position := global_position
	bounded_position.x = clampf(bounded_position.x, -FIELD_LIMIT_X, FIELD_LIMIT_X)
	bounded_position.z = clampf(bounded_position.z, -FIELD_LIMIT_Z, FIELD_LIMIT_Z)
	if bounded_position != global_position:
		global_position = bounded_position
		velocity.x = 0.0 if absf(global_position.x) >= FIELD_LIMIT_X else velocity.x
		velocity.z = 0.0 if absf(global_position.z) >= FIELD_LIMIT_Z else velocity.z
	if global_position.y < -0.5:
		bounded_position = global_position
		bounded_position.y = 0.08
		global_position = bounded_position
		velocity.y = 0.0
	if is_on_floor():
		velocity.y = 0.0
	if moving:
		# Godot/glTF characters face -Z; use that convention for every movement direction.
		var target_yaw := atan2(-_move_direction.x, -_move_direction.z)
		_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, minf(delta * TURN_SPEED, 1.0))
	if _wants_sprint and moving:
		stamina = maxf(0.0, stamina - 13.0 * delta)
	else:
		stamina = minf(100.0, stamina + 6.0 * delta)
	_update_animation(moving)
	if _animation_player and _low_frequency_animation:
		_animation_accumulator += delta
		if _animation_accumulator >= 0.083:
			_animation_player.advance(_animation_accumulator)
			_animation_accumulator = 0.0
	if _animation_player and _action_timer <= 0.0:
		var gait_speed := RUN_SPEED if _wants_sprint else WALK_SPEED
		_animation_player.speed_scale = clampf(current_speed / maxf(gait_speed, 0.1), 0.78, 1.38) if moving else 1.0

func _update_animation(moving: bool) -> void:
	if _action_timer > 0.0 or not _animation_player:
		return
	var wanted := "idle"
	if moving:
		if _wants_sprint:
			wanted = "sprint"
		elif _ball_close:
			wanted = "dribble"
		else:
			wanted = "jog"
	_play_locomotion(wanted)

func _play_locomotion(clip_name: String) -> void:
	if not _animation_player or not _animation_player.has_animation(clip_name):
		return
	if _locomotion_name == clip_name and _animation_player.is_playing():
		return
	_locomotion_name = clip_name
	_animation_player.play(clip_name, 0.16)

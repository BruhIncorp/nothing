extends CharacterBody3D

@onready var cam = $Head/cam
@onready var head = $Head

var lerp_speed := 10.0

const SPEED = 16.5
const JUMP_VELOCITY = 5.0
const GRAVITY = 18.5
const mouse_sensitivity = 0.4

@export var push_force := .5
@export var up_launch := .2

@export var shot_impulse := 15.0
@export var shoot_cooldown := 0.75
@export var aoe_radius := 6.0
@export var aoe_impulse := 18.0
@export var aoe_player_knockback := 14.0
@export var aoe_upward_bias := 0.25
@export var aoe_mask := 0xFFFFFFFF

@export var knockback_damping := 7.5
@export var explosion_anim_name: StringName = &"explotano"

@onready var explosion_sprite: AnimatedSprite3D = $Animations/AnimatedSprite3D
@onready var shot_ray = $Head/RayCast3D

var knockback_velocity := Vector3.ZERO
var _default_snap := 0.5
var _snap_lock_timer := 0.0
var _shoot_timer := 0.0

func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_default_snap = floor_snap_length
	if explosion_sprite:
		explosion_sprite.top_level = true
		explosion_sprite.hide()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		rotate_y(deg_to_rad(-event.relative.x * mouse_sensitivity))
		head.rotate_x(deg_to_rad(-event.relative.y * mouse_sensitivity))
		head.rotation.x = clamp(head.rotation.x, deg_to_rad(-75), deg_to_rad(75))

func _physics_process(delta) -> void:
	if _shoot_timer > 0.0:
		_shoot_timer = maxf(_shoot_timer - delta, 0.0)

	if _snap_lock_timer > 0.0:
		_snap_lock_timer = maxf(_snap_lock_timer - delta, 0.0)
		floor_snap_length = 0.0
	else:
		floor_snap_length = _default_snap

	if not is_on_floor():
		velocity += get_gravity() * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	if Input.is_action_just_pressed("shoot") and _shoot_timer <= 0.0:
		_shoot_timer = shoot_cooldown
		push_raycast_hit()

	var input_dir = Input.get_vector("left", "right", "up", "down")
	var wish_dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	var air_scale := 1.0 if is_on_floor() else 0.35
	var target_horiz := wish_dir * SPEED
	var current_horiz := Vector3(velocity.x, 0.0, velocity.z)
	var blended_horiz := current_horiz.lerp(target_horiz, clampf(lerp_speed * air_scale * delta, 0.0, 1.0))

	if knockback_velocity.length_squared() > 0.01:
		var decay := exp(-knockback_damping * delta)
		knockback_velocity *= decay
		blended_horiz = blended_horiz.lerp(wish_dir * SPEED, clampf(0.18 * delta * 60.0, 0.0, 1.0))
	else:
		knockback_velocity = Vector3.ZERO

	velocity.x = blended_horiz.x + knockback_velocity.x
	velocity.z = blended_horiz.z + knockback_velocity.z

	move_and_slide()
	_push_rigid_bodies()

func apply_knockback(impulse: Vector3) -> void:
	knockback_velocity += Vector3(impulse.x, 0.0, impulse.z)
	if impulse.y > 0.0:
		velocity.y = maxf(velocity.y, 0.0) + impulse.y
		_snap_lock_timer = 0.12

func _push_rigid_bodies() -> void:
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		var body := col.get_collider()
		if body is RigidBody3D:
			var normal := -col.get_normal()
			var rel_pos : Vector3 = col.get_position() - body.global_position
			var impulse := Vector3(normal.x, 0.0, normal.z).normalized() * push_force
			impulse.y = up_launch
			body.apply_impulse(impulse, rel_pos)

func push_raycast_hit() -> void:
	shot_ray.force_raycast_update()
	if not shot_ray.is_colliding():
		return
	var collider: Object = shot_ray.get_collider()
	var hitpos: Vector3 = shot_ray.get_collision_point()
	var hit_normal: Vector3 = shot_ray.get_collision_normal()
	if collider is RigidBody3D:
		var body := collider as RigidBody3D
		var dir: Vector3 = (shot_ray.to_global(shot_ray.target_position) - shot_ray.global_position).normalized()
		body.apply_impulse(dir * shot_impulse, hitpos - body.global_position)
	spawn_explosion(hitpos, hit_normal)
	apply_aoe_impulse(hitpos, aoe_radius, aoe_impulse)

func spawn_explosion(pos: Vector3, normal: Vector3) -> void:
	if explosion_sprite == null or explosion_sprite.sprite_frames == null:
		return

	var anim_name := explosion_anim_name
	if not explosion_sprite.sprite_frames.has_animation(anim_name):
		var names := explosion_sprite.sprite_frames.get_animation_names()
		if names.is_empty():
			return
		anim_name = names[0]

	var frames := explosion_sprite.sprite_frames.duplicate() as SpriteFrames
	frames.set_animation_loop(anim_name, false)

	var fx := AnimatedSprite3D.new()
	fx.sprite_frames = frames
	fx.animation = anim_name
	fx.billboard = explosion_sprite.billboard
	fx.no_depth_test = explosion_sprite.no_depth_test
	fx.modulate = explosion_sprite.modulate
	fx.pixel_size = explosion_sprite.pixel_size
	fx.scale = explosion_sprite.scale
	fx.top_level = true
	fx.visible = true

	get_tree().current_scene.add_child(fx)
	fx.global_position = pos + normal * 0.25
	fx.frame = 0
	fx.play()

	var fx_id := fx.get_instance_id()
	var cleanup := func(_id: int) -> void:
		var node := instance_from_id(_id)
		if is_instance_valid(node):
			node.queue_free()

	var frame_count := frames.get_frame_count(anim_name)
	var fps := maxf(frames.get_animation_speed(anim_name), 1.0)
	var fallback_time := (float(frame_count) / fps) + 0.25

	fx.animation_finished.connect(cleanup.bind(fx_id), CONNECT_ONE_SHOT)
	get_tree().create_timer(fallback_time).timeout.connect(cleanup.bind(fx_id), CONNECT_ONE_SHOT)

func apply_aoe_impulse(center: Vector3, radius: float, max_impulse: float) -> void:
	var space := get_world_3d().direct_space_state
	var shape := SphereShape3D.new()
	shape.radius = radius

	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.transform = Transform3D(Basis.IDENTITY, center)
	params.collision_mask = aoe_mask
	params.collide_with_bodies = true
	params.collide_with_areas = false

	var results := space.intersect_shape(params, 64)
	var hit_bodies := {}

	for entry in results:
		var obj: Object = entry.get("collider")
		if obj is RigidBody3D:
			var body := obj as RigidBody3D
			if hit_bodies.has(body):
				continue
			hit_bodies[body] = true

			var to_body := body.global_position - center
			var dist := to_body.length()
			if dist >= radius:
				continue

			var falloff := 1.0 - (dist / radius)
			var dir := to_body.normalized() if dist > 0.001 else Vector3.UP
			dir = (dir + Vector3.UP * aoe_upward_bias).normalized()
			body.apply_impulse(dir * (max_impulse * falloff), center - body.global_position)

		elif obj is CharacterBody3D:
			var player_body := obj as CharacterBody3D
			if hit_bodies.has(player_body):
				continue
			hit_bodies[player_body] = true

			var to_player := player_body.global_position - center
			var dist := to_player.length()
			if dist >= radius:
				continue

			var falloff := 1.0 - (dist / radius)
			var dir := to_player.normalized() if dist > 0.001 else Vector3.UP
			dir = (dir + Vector3.UP * aoe_upward_bias).normalized()
			var push := dir * (aoe_player_knockback * falloff)

			if player_body == self:
				apply_knockback(push)
			elif player_body.has_method("apply_knockback"):
				player_body.apply_knockback(push)

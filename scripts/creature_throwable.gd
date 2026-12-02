extends "res://scripts/throwable.gd"

const CREATURE_FRAMES = {
	&"bird": ["res://assets/sprites/bird_fly0.png", "res://assets/sprites/bird_fly1.png", "res://assets/sprites/bird_fly2.png", "res://assets/sprites/bird_fly3.png"],
	&"boar": ["res://assets/sprites/boar_walk0.png", "res://assets/sprites/boar_walk1.png", "res://assets/sprites/boar_walk2.png", "res://assets/sprites/boar_walk3.png"],
	&"bunny": ["res://assets/sprites/bunny_walk0.png", "res://assets/sprites/bunny_walk1.png", "res://assets/sprites/bunny_walk2.png", "res://assets/sprites/bunny_walk3.png"],
	&"deer": ["res://assets/sprites/deer_walk0.png", "res://assets/sprites/deer_walk1.png", "res://assets/sprites/deer_walk2.png", "res://assets/sprites/deer_walk3.png"],
	&"bear": ["res://assets/sprites/bear_walk0.png", "res://assets/sprites/bear_walk1.png", "res://assets/sprites/bear_walk2.png", "res://assets/sprites/bear_walk3.png"],
	&"fox": ["res://assets/sprites/fox_walk0.png", "res://assets/sprites/fox_walk1.png", "res://assets/sprites/fox_walk2.png", "res://assets/sprites/fox_walk3.png"],
	&"wolf": ["res://assets/sprites/wolf_walk0.png", "res://assets/sprites/wolf_walk1.png", "res://assets/sprites/wolf_walk2.png", "res://assets/sprites/wolf_walk3.png"],
}

const FLYER_GRAVITY_SCALE = 0.2
const FLYER_AMPLITUDE = 70.0
const FLYER_FREQUENCY = 2.4
const WANDER_RANGE = 240.0
const TURN_INTERVAL = 4.0
const WALKER_FPS = 10.0
const FLYER_FPS = 8.0
const CHASE_SPEED = 300.0
const CHASE_HOP_VELOCITY = -650.0
const CHASE_GIVE_UP_RANGE = 1200.0
const CHASE_KEEP_RANGE = 240.0
const CHASE_BACK_RANGE = 140.0

var walk_dir = 1
var wander_timer = 0.0
var fly_time = 0.0
var home_x = INF
var flip_cooldown = 0.0
var chase_target = null
var anim_time = 0.0
var was_held = false
var anim_frame = 0:
	set(value):
		anim_frame = maxi(value, 0)
		_apply_anim_frame()
var anim_flip = false:
	set(value):
		anim_flip = value

		if body_sprite != null:
			body_sprite.flip_h = anim_flip


func _frames():
	return CREATURE_FRAMES.get(data.get("id") if data != null else &"bird", CREATURE_FRAMES[&"bird"])


func _ready():
	super._ready()
	add_to_group("creature")


func _apply_data():
	var size_value = data.get("size")

	mass = data.get("mass")
	angular_damp = data.get("angular_damp")

	var material = PhysicsMaterial.new()
	material.bounce = data.get("bounce")
	material.friction = data.get("friction")
	physics_material_override = material

	var rectangle = RectangleShape2D.new()

	var texture = load(_frames()[0])
	body_sprite.texture = texture
	body_sprite.scale = size_value / Vector2(texture.get_width(), texture.get_height())
	# Creature sprites have large transparent margins. Match the collision shape
	# to the opaque artwork so animals do not hit the floor or ceiling early.
	var used_rect = texture.get_image().get_used_rect()
	var sprite_scale = body_sprite.scale
	var rect_size = Vector2(used_rect.size) * sprite_scale

	if rect_size.x > 56.0 or rect_size.y > 56.0:
		rect_size *= minf(56.0 / rect_size.x, 56.0 / rect_size.y)

	rectangle.size = rect_size
	shape.position = (Vector2(used_rect.position) + Vector2(used_rect.size) * 0.5 - Vector2(texture.get_size()) * 0.5) * sprite_scale
	shape.shape = rectangle
	body_sprite.flip_h = anim_flip
	_apply_anim_frame()


func _apply_anim_frame():
	var frames = _frames()

	if frames.is_empty() or body_sprite == null:
		return

	body_sprite.texture = load(frames[posmod(anim_frame, frames.size())])


func _physics_process(delta):
	super._physics_process(delta)

	if data == null:
		return

	if holder != null:
		chase_target = null
		was_held = true
		anim_time += delta
		body_sprite.position.y = sin(anim_time * 24.0) * 6.0
		body_sprite.rotation = sin(anim_time * 18.0) * 0.22

		if multiplayer.is_server():
			var creature_type = str(data.get("creature_type"))
			var fps = FLYER_FPS if creature_type == "flyer" else WALKER_FPS
			anim_frame = int(anim_time * fps)
			anim_flip = int(anim_time * 3.5) % 2 == 0

		return

	if was_held:
		was_held = false
		body_sprite.position = Vector2.ZERO
		body_sprite.rotation = 0.0

	if not multiplayer.is_server():
		return

	anim_time += delta
	var creature_type = str(data.get("creature_type"))

	if projectile_active:
		gravity_scale = 1.0
		anim_frame = int(anim_time * (FLYER_FPS if creature_type == "flyer" else WALKER_FPS))
		return

	if throw_grace > 0.0:
		return

	if chase_target != null:
		if not is_instance_valid(chase_target):
			chase_target = null
		elif global_position.distance_to(chase_target.global_position) > CHASE_GIVE_UP_RANGE:
			chase_target = null
		else:
			_chase()
			anim_frame = int(anim_time * WALKER_FPS)
			return

	if creature_type == "walker":
		_walk(delta)
		anim_frame = int(anim_time * WALKER_FPS)
	elif creature_type == "flyer":
		_fly(delta)
		anim_frame = int(anim_time * FLYER_FPS)


func _chase():
	var dx = chase_target.global_position.x - global_position.x
	var dy = chase_target.global_position.y - global_position.y
	var adx = absf(dx)
	var ady = absf(dy)
	var dir = signf(dx)

	angular_velocity = 0.0
	rotation = 0.0

	if str(data.get("creature_type")) == "flyer":
		gravity_scale = 0.0

		var dist = sqrt(dx * dx + dy * dy)

		if dist < CHASE_BACK_RANGE:
			var away = Vector2(dx, dy).normalized()
			linear_velocity = -away * 120.0
		elif dist < CHASE_KEEP_RANGE:
			linear_velocity = Vector2.ZERO
		else:
			linear_velocity = Vector2(dx, dy).normalized() * maxf(data.get("walk_speed") * 2.0, CHASE_SPEED)

		walk_dir = int(dir) if dir != 0.0 else walk_dir
		anim_flip = walk_dir < 0
		return

	gravity_scale = 1.0

	if adx < CHASE_BACK_RANGE and ady < 150.0:
		linear_velocity.x = -dir * 80.0
	elif adx < CHASE_KEEP_RANGE and ady < 150.0:
		linear_velocity.x = 0.0
	elif adx > 40.0:
		linear_velocity.x = dir * maxf(data.get("walk_speed") * 2.0, CHASE_SPEED)
	else:
		linear_velocity.x = 0.0

	walk_dir = int(dir) if dir != 0.0 else walk_dir
	anim_flip = walk_dir < 0

	if test_move(global_transform, Vector2(0.0, 8.0)) and dy < -96.0:
		linear_velocity.y = CHASE_HOP_VELOCITY


func _knock_player(player):
	super._knock_player(player)
	_set_chase_target(player)


func _on_body_entered(body):
	var was_projectile = projectile_active
	var impact_speed = last_speed
	super._on_body_entered(body)

	if not multiplayer.is_server() or not was_projectile or impact_speed < PLAYER_KNOCK_MIN_SPEED:
		return

	if body != null and (body.is_in_group("player") or body.is_in_group("creature")):
		_set_chase_target(body)


func cancel_chase():
	chase_target = null


func start_chasing(player):
	if multiplayer.is_server() and player != null and player.is_in_group("player"):
		_set_chase_target(player)


func _set_chase_target(target):
	chase_target = target
	var scene = get_tree().current_scene

	if multiplayer.is_server() and scene != null and scene.has_method("play_networked_sfx"):
		scene.play_networked_sfx(&"food_follow", global_position)


func get_followed_player():
	if chase_target != null and is_instance_valid(chase_target) and chase_target.is_in_group("player"):
		return chase_target

	return null


func prepare_for_next_stage(spawn_pos):
	if not multiplayer.is_server() or get_followed_player() == null:
		return

	global_position = spawn_pos
	linear_velocity = Vector2.ZERO
	angular_velocity = 0.0
	rotation = 0.0
	gravity_scale = FLYER_GRAVITY_SCALE if str(data.get("creature_type")) == "flyer" else 1.0
	projectile_active = false
	throw_grace = 0.0
	last_thrower = null
	settle_grace = 0.0
	freeze = false
	collision_layer = 4
	collision_mask = 7
	home_x = spawn_pos.x


func _walk(delta):
	wander_timer -= delta

	if wander_timer <= 0.0:
		wander_timer = TURN_INTERVAL + randf() * TURN_INTERVAL
		walk_dir = 1 if randf() < 0.5 else -1

	flip_cooldown = maxf(0.0, flip_cooldown - delta)

	var grounded = test_move(global_transform, Vector2(0.0, 8.0))

	if grounded:
		angular_velocity = 0.0
		rotation = 0.0

		if test_move(global_transform, Vector2(0.0, -8.0)):
			linear_velocity.x = 0.0
			return

		linear_velocity.x = walk_dir * data.get("walk_speed")

		if flip_cooldown <= 0.0:
			var blocked_ahead = test_move(global_transform, Vector2(walk_dir * 10.0, 0.0))
			var floor_ahead = test_move(global_transform, Vector2(walk_dir * 16.0, 16.0))

			if blocked_ahead or not floor_ahead:
				walk_dir = -walk_dir
				flip_cooldown = 0.6

		anim_flip = walk_dir < 0


func _fly(delta):
	fly_time += delta
	gravity_scale = FLYER_GRAVITY_SCALE if throw_grace > 0.0 else 0.0
	angular_velocity = 0.0
	rotation = 0.0

	if home_x == INF:
		home_x = global_position.x

	if global_position.x < home_x - WANDER_RANGE:
		walk_dir = 1
	elif global_position.x > home_x + WANDER_RANGE:
		walk_dir = -1

	linear_velocity = Vector2(walk_dir * data.get("walk_speed"), sin(fly_time * FLYER_FREQUENCY) * FLYER_AMPLITUDE)
	anim_flip = walk_dir < 0

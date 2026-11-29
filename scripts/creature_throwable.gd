extends "res://scripts/throwable.gd"

const CREATURE_FRAMES = {
	&"chicken": ["res://assets/sprites/chicken_fly0.png", "res://assets/sprites/chicken_fly1.png", "res://assets/sprites/chicken_fly2.png", "res://assets/sprites/chicken_fly3.png"],
	&"pig": ["res://assets/sprites/pig_walk0.png", "res://assets/sprites/pig_walk1.png", "res://assets/sprites/pig_walk2.png", "res://assets/sprites/pig_walk3.png", "res://assets/sprites/pig_walk4.png", "res://assets/sprites/pig_walk5.png"],
	&"rabbit": ["res://assets/sprites/rabbit_walk0.png", "res://assets/sprites/rabbit_walk1.png", "res://assets/sprites/rabbit_walk2.png", "res://assets/sprites/rabbit_walk3.png", "res://assets/sprites/rabbit_walk4.png", "res://assets/sprites/rabbit_walk5.png"],
	&"duck": ["res://assets/sprites/duck_walk0.png", "res://assets/sprites/duck_walk1.png", "res://assets/sprites/duck_walk2.png", "res://assets/sprites/duck_walk3.png", "res://assets/sprites/duck_walk4.png", "res://assets/sprites/duck_walk5.png"],
}

const FLYER_GRAVITY_SCALE = 0.2
const FLYER_AMPLITUDE = 70.0
const FLYER_FREQUENCY = 2.4
const WANDER_RANGE = 240.0
const TURN_INTERVAL = 4.0
const WALKER_FPS = 10.0
const FLYER_FPS = 8.0

var walk_dir = 1
var wander_timer = 0.0
var fly_time = 0.0
var home_x = INF
var anim_time = 0.0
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
	return CREATURE_FRAMES.get(data.get("id") if data != null else &"chicken", CREATURE_FRAMES[&"chicken"])


func _apply_data():
	var size_value = data.get("size")

	mass = data.get("mass")
	angular_damp = data.get("angular_damp")

	var material = PhysicsMaterial.new()
	material.bounce = data.get("bounce")
	material.friction = data.get("friction")
	physics_material_override = material

	var rectangle = RectangleShape2D.new()
	rectangle.size = size_value
	shape.shape = rectangle

	var texture = load(_frames()[0])
	body_sprite.texture = texture
	body_sprite.scale = size_value / Vector2(texture.get_width(), texture.get_height())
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
		anim_frame = 0
		return

	if not multiplayer.is_server():
		return

	anim_time += delta

	var creature_type = str(data.get("creature_type"))

	if creature_type == "walker":
		_walk(delta)
		anim_frame = int(anim_time * WALKER_FPS)
	elif creature_type == "flyer":
		_fly(delta)
		anim_frame = int(anim_time * FLYER_FPS)


func _walk(delta):
	wander_timer -= delta

	if wander_timer <= 0.0:
		wander_timer = TURN_INTERVAL + randf() * TURN_INTERVAL
		walk_dir = 1 if randf() < 0.5 else -1

	var grounded = test_move(global_transform, Vector2(0.0, 8.0))

	if grounded:
		angular_velocity = 0.0
		rotation = 0.0
		linear_velocity.x = walk_dir * data.get("walk_speed")

		var blocked_ahead = test_move(global_transform, Vector2(walk_dir * 10.0, 0.0))
		var floor_ahead = test_move(global_transform, Vector2(walk_dir * 16.0, 16.0))

		if blocked_ahead or not floor_ahead:
			walk_dir = -walk_dir

		anim_flip = walk_dir > 0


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
	anim_flip = walk_dir > 0

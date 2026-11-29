extends "res://scripts/throwable.gd"

const CREATURE_SPRITES = {
	&"chicken": preload("res://assets/sprites/chicken.png"),
	&"pig": preload("res://assets/sprites/pig.png"),
	&"rabbit": preload("res://assets/sprites/rabbit.png"),
	&"duck": preload("res://assets/sprites/duck.png"),
}

const FLYER_GRAVITY_SCALE = 0.2
const FLYER_AMPLITUDE = 70.0
const FLYER_FREQUENCY = 2.4
const WANDER_RANGE = 240.0
const TURN_INTERVAL = 4.0

var walk_dir = 1
var wander_timer = 0.0
var fly_time = 0.0
var home_x = INF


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

	var texture = CREATURE_SPRITES.get(data.get("id"), CREATURE_SPRITES[&"chicken"])
	body_sprite.texture = texture
	body_sprite.scale = size_value / Vector2(texture.get_width(), texture.get_height())


func _physics_process(delta):
	super._physics_process(delta)

	if holder != null or not multiplayer.is_server() or data == null:
		return

	var creature_type = str(data.get("creature_type"))

	if creature_type == "walker":
		_walk(delta)
	elif creature_type == "flyer":
		_fly(delta)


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

		body_sprite.flip_h = walk_dir > 0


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
	body_sprite.flip_h = walk_dir > 0

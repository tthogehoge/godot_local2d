extends RigidBody2D

@export var data: Resource

var holder = null
var broken = false
var last_speed: float = 0.0
var last_velocity: Vector2 = Vector2.ZERO
var last_thrower = null
var throw_grace: float = 0.0
var settle_grace = 0.0
var projectile_active = false
var spawn_position = Vector2.ZERO

const PLAYER_KNOCK_MIN_SPEED = 220.0
const SPRITES = {
	&"crate": preload("res://assets/sprites/box.png"),
	&"barrel": preload("res://assets/sprites/boxAlt.png"),
	&"explosive_barrel": preload("res://assets/sprites/boxExplosive.png"),
	&"heavy_block": preload("res://assets/sprites/stoneWall.png"),
}

@onready var body_sprite = $Body
@onready var shape = $CollisionShape2D


func _ready():
	add_to_group("throwable")

	if data != null:
		_apply_data()

	if not multiplayer.is_server():
		freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
		freeze = true
	else:
		contact_monitor = true
		max_contacts_reported = 4
		body_entered.connect(_on_body_entered)

	spawn_position = global_position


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

	var texture = SPRITES.get(data.get("id"), SPRITES[&"crate"])
	body_sprite.texture = texture
	body_sprite.scale = size_value / Vector2(texture.get_width(), texture.get_height())

	if data.get("id") == &"barrel":
		body_sprite.modulate = Color(0.7, 1.0, 0.7)


func _physics_process(delta):
	if holder == null:
		if settle_grace > 0.0:
			settle_grace -= delta

		last_speed = linear_velocity.length()
		last_velocity = linear_velocity

		if throw_grace > 0.0:
			throw_grace -= delta

			if throw_grace <= 0.0:
				if last_thrower != null and is_instance_valid(last_thrower):
					remove_collision_exception_with(last_thrower)

				last_thrower = null

		if multiplayer.is_server() and position.y > 1400.0:
			var scene = get_tree().current_scene

			if spawn_position.y < 200.0 and scene != null and scene.has_method("random_drop_position"):
				var pos = scene.random_drop_position()
				global_position = pos if pos != Vector2.INF else spawn_position
			else:
				global_position = spawn_position

			linear_velocity = Vector2.ZERO
			rotation = 0.0
			last_speed = 0.0
			last_velocity = Vector2.ZERO
			settle_grace = 1.5
			projectile_active = false

		return

	if not is_instance_valid(holder):
		holder = null
		freeze = not multiplayer.is_server()
		collision_layer = 4
		collision_mask = 7
		return

	var size_value = data.get("size")
	var target = holder.global_position + Vector2(0.0, -size_value.y * 0.5 - 40.0)
	global_position = global_position.lerp(target, 0.45)
	linear_velocity = Vector2.ZERO


@rpc("authority", "call_local", "reliable")
func pick_up(holder_peer_id):
	var players = get_tree().current_scene.get_node_or_null("Players")
	var new_holder = players.get_node_or_null(str(holder_peer_id)) if players != null else null

	if new_holder == null:
		return

	if throw_grace > 0.0 and last_thrower != null and is_instance_valid(last_thrower):
		remove_collision_exception_with(last_thrower)

	holder = new_holder
	SoundEffects.play(&"pickup", global_position)
	projectile_active = false
	throw_grace = 0.0
	last_thrower = null
	freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0


@rpc("authority", "call_local", "reliable")
func throw_item(impulse):
	if holder == null:
		return

	if not data.get("can_be_thrown"):
		return

	last_thrower = holder
	SoundEffects.play(&"throw", global_position)
	projectile_active = true
	throw_grace = 0.45
	holder = null
	if multiplayer.is_server():
		freeze = false
	else:
		freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
		freeze = true
	collision_layer = 4
	collision_mask = 7

	apply_central_impulse(impulse)

	if last_thrower != null:
		add_collision_exception_with(last_thrower)


func _on_body_entered(body):
	if data == null or broken or settle_grace > 0.0:
		return

	if body == last_thrower:
		return

	if body != null and body.is_in_group("creature") and not is_in_group("creature") and projectile_active and last_speed >= PLAYER_KNOCK_MIN_SPEED:
		body.cancel_chase()

	projectile_active = false

	if body != null and body.is_in_group("player") and last_speed >= PLAYER_KNOCK_MIN_SPEED:
		_knock_player(body)

	if not data.get("is_fragile"):
		return

	if last_speed >= data.get("break_impact_speed"):
		broken = true
		call_deferred("break_object")


func _knock_player(player):
	var dir = last_velocity

	if dir.length() < 1.0:
		dir = player.global_position - global_position

	var mass_value = data.get("mass")
	var knock_speed = clampf(last_speed * 0.8 * (0.7 + 0.3 * mass_value), 180.0, 900.0)
	var knock = dir.normalized()

	knock.y -= 0.3
	player.launch_player(knock.normalized() * knock_speed)


func break_object():
	var power = data.get("explosion_power")

	if power > 0.0:
		_explode(power)

	queue_free()


func _explode(power):
	var space = get_world_2d().direct_space_state
	var query = PhysicsShapeQueryParameters2D.new()

	var circle = CircleShape2D.new()
	circle.radius = 160.0
	query.shape = circle
	query.transform = global_transform
	query.collision_mask = 4

	var results = space.intersect_shape(query, 16)

	for result in results:
		var other = result["collider"]

		if other == null or other == self:
			continue

		if not (other is RigidBody2D):
			continue

		var dir = (other.global_position - global_position).normalized()
		other.apply_central_impulse(dir * power)

	var scene = get_tree().current_scene

	if scene != null and scene.has_method("server_explosion"):
		scene.server_explosion(global_position, power)

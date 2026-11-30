extends RigidBody2D

const BOMB_IMPACT_SPEED = 250.0
const ITEM_IMPACT_SPEED = 120.0

@export var item_data: Resource

var holder = null
var last_speed: float = 0.0
var last_velocity: Vector2 = Vector2.ZERO
var last_thrower = null
var thrower = null
var throw_grace: float = 0.0
var consumed = false
var spawn_position = Vector2.ZERO
var idle_time = 0.0
var settle_grace = 0.0

const RESPAWN_DEPTH = 1400.0
const RESPAWN_IDLE_TIME = 12.0
const RESPAWN_PLAYER_RADIUS = 800.0

const PLAYER_KNOCK_MIN_SPEED = 220.0
const ITEM_OUTLINE_SHADER = preload("res://shaders/item_outline.gdshader")
const SPRITES = {
	&"bomb": preload("res://assets/sprites/bomb.png"),
	&"red_key": preload("res://assets/sprites/keyRed.png"),
	&"battery": preload("res://assets/sprites/buttonBlue_pressed.png"),
	&"food": preload("res://assets/sprites/food.png"),
}

@onready var body_sprite = $Body
@onready var shape = $CollisionShape2D


func _ready():
	add_to_group("throwable")
	add_to_group("item_throwable")
	var outline_material = ShaderMaterial.new()
	outline_material.shader = ITEM_OUTLINE_SHADER
	body_sprite.material = outline_material

	if item_data != null:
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
	shape.shape.size = Vector2(32, 32)

	var texture = SPRITES.get(item_data.get("id"), SPRITES[&"battery"])
	body_sprite.texture = texture
	body_sprite.scale = Vector2(36.0, 36.0) / Vector2(texture.get_width(), texture.get_height())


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

		if multiplayer.is_server():
			if position.y > RESPAWN_DEPTH:
				_respawn()
			else:
				var player_near = false

				for p in get_tree().get_nodes_in_group("player"):
					if p.global_position.distance_to(global_position) < RESPAWN_PLAYER_RADIUS:
						player_near = true
						break

				if player_near or last_speed > 5.0:
					idle_time = 0.0
				else:
					idle_time += delta

					if idle_time >= RESPAWN_IDLE_TIME:
						_respawn()

		return

	if not is_instance_valid(holder):
		holder = null
		freeze = not multiplayer.is_server()
		return

	var target = holder.global_position + Vector2(0.0, -56.0)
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
	throw_grace = 0.0
	last_thrower = null
	thrower = null
	freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0


@rpc("authority", "call_local", "reliable")
func throw_item(impulse):
	if holder == null:
		return

	last_thrower = holder
	SoundEffects.play(&"throw", global_position)
	thrower = holder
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
	if item_data == null or consumed or settle_grace > 0.0:
		return

	if body == last_thrower:
		return

	if body != null and body.is_in_group("player") and last_speed >= PLAYER_KNOCK_MIN_SPEED:
		_knock_player(body)

	if last_speed < ITEM_IMPACT_SPEED:
		return

	var item_id = str(item_data.get("id"))
	var scene = get_tree().current_scene

	if scene == null:
		return

	if item_id == "bomb":
		var power = item_data.get("explosion_power")

		if power > 0.0 and last_speed >= BOMB_IMPACT_SPEED:
			consumed = true
			_explode(power)

		return

	if item_id == "food":
		if body != null and body.is_in_group("creature") and thrower != null and is_instance_valid(thrower):
			body.start_chasing(thrower)
			consumed = true
			queue_free()

		return

	if item_id == "red_key":
		if body != null and body.is_in_group("goal_gate") and scene.generator.gate_type == "door":
			for lock in body.get_children():
				if lock.is_in_group("gate_lock") and global_position.distance_to(lock.global_position) < 70.0:
					consumed = true
					scene._rpc_open_gate.rpc()
					queue_free()
					break

		return

	if item_id == "battery":
		if body != null and body.is_in_group("goal_gate") and scene.generator.gate_type == "machine":
			consumed = true
			scene.server_install_battery()
			queue_free()

		return


func _respawn():
	var scene = get_tree().current_scene

	if spawn_position.y < 200.0 and scene != null and scene.has_method("random_drop_position"):
		var pos = scene.random_drop_position()

		if pos != Vector2.INF:
			global_position = pos
		else:
			global_position = spawn_position
	else:
		global_position = spawn_position

	linear_velocity = Vector2.ZERO
	rotation = 0.0
	last_speed = 0.0
	last_velocity = Vector2.ZERO
	thrower = null
	idle_time = 0.0
	settle_grace = 1.5


func _knock_player(player):
	var dir = last_velocity

	if dir.length() < 1.0:
		dir = player.global_position - global_position

	var knock = dir.normalized()

	knock.y -= 0.3
	player.launch_player(knock.normalized() * clampf(last_speed * 0.8, 180.0, 900.0))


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

	queue_free()

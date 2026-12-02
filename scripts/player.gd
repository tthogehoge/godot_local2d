extends CharacterBody2D

@export var speed = 340.0
@export var jump_velocity = -820.0
@export var base_throw_speed = 900.0

var facing = 1
var carried_by = null
var thrown = false
var default_layer = 1
var default_mask = 2
var input_direction = 0.0
var jump_queued = false
var interact_queued = false
var interact_facing = 1
var grounded = false

const CARRY_OFFSET = Vector2(0.0, -110.0)
const PLAYER_THROW_SPEED = 820.0
const IDLE_FRAMES = ["idle0", "idle1", "idle2", "idle3"]
const WALK_FRAMES = ["walk0", "walk1", "walk2", "walk3", "walk4", "walk5"]

@onready var pickup_area = $PickupArea
@onready var body_sprite = $Body

var anim_time = 0.0
var char_index = 1:
	set(value):
		var clamped = clampi(value, 1, 10)

		if char_index == clamped and not textures.is_empty():
			return

		char_index = clamped
		textures.clear()

		if body_sprite != null:
			_set_texture("idle")
var textures = {}


func _enter_tree():
	set_multiplayer_authority(1)


func _ready():
	add_to_group("player")
	var pid = int(str(name))

	default_layer = collision_layer
	default_mask = collision_mask

	_set_texture("idle")


func _set_texture(kind):
	if not textures.has(kind):
		textures[kind] = load("res://assets/sprites/p%d_%s.png" % [char_index, kind])

	body_sprite.texture = textures[kind]


func _process(delta):
	anim_time += delta

	var game = get_parent()

	while game != null and game.get("celebrating") == null:
		game = game.get_parent()

	if game != null and game.get("celebrating") == true:
		_set_texture("cheer0" if int(anim_time * 6.0) % 2 == 0 else "cheer1")
		body_sprite.flip_h = false
	elif not grounded:
		_set_texture("fall" if velocity.y > 0.0 else "jump")
	elif absf(velocity.x) > 10.0:
		_set_texture(WALK_FRAMES[int(anim_time * 10.0) % WALK_FRAMES.size()])
	else:
		_set_texture(IDLE_FRAMES[int(anim_time * 4.0) % IDLE_FRAMES.size()])

	if absf(velocity.x) > 10.0 and not (game != null and game.get("celebrating") == true):
		body_sprite.flip_h = velocity.x < 0.0


func _physics_process(delta):
	var peer_id = int(str(name))

	if peer_id == multiplayer.get_unique_id():
		_forward_local_input()

	if not multiplayer.is_server():
		return

	var direction = input_direction
	var jump_pressed = jump_queued
	var interact_pressed = interact_queued
	var action_facing = interact_facing
	jump_queued = false
	interact_queued = false

	if interact_pressed:
		_handle_interact(peer_id, action_facing)

	if carried_by != null:
		if not is_instance_valid(carried_by):
			_release_carry()
		else:
			global_position = carried_by.global_position + CARRY_OFFSET
			velocity = Vector2.ZERO
			grounded = false

		return

	if thrown:
		if not is_on_floor():
			velocity.y += 1400.0 * delta

		move_and_slide()

		if is_on_floor():
			thrown = false
		grounded = is_on_floor()

		if position.y > 2000.0:
			position = Vector2(200, 600)
			velocity = Vector2.ZERO
			thrown = false

		return

	velocity.x = direction * speed

	if direction > 0.0:
		facing = 1
	elif direction < 0.0:
		facing = -1

	if not is_on_floor():
		velocity.y += 1400.0 * delta

	if jump_pressed and is_on_floor():
		velocity.y = jump_velocity
		get_tree().current_scene.play_networked_sfx(&"jump", global_position)

	move_and_slide()
	grounded = is_on_floor()

	for i in get_slide_collision_count():
		var collision = get_slide_collision(i)
		var other = collision.get_collider()

		if other is RigidBody2D and other.get("holder") == null and absf(collision.get_normal().x) > 0.5:
			other.apply_central_impulse(-collision.get_normal() * 40.0)

	if position.y > 2000.0:
		position = Vector2(200, 600)
		velocity = Vector2.ZERO


func _forward_local_input():
	var direction = Input.get_axis("move_left", "move_right")

	if direction > 0.0:
		facing = 1
	elif direction < 0.0:
		facing = -1

	if multiplayer.is_server():
		_apply_input(direction, facing)
	else:
		_submit_input.rpc_id(1, direction, facing)

	if Input.is_action_just_pressed("jump"):
		if multiplayer.is_server():
			_queue_action("jump", facing)
		else:
			_submit_action.rpc_id(1, "jump", facing)

	if Input.is_action_just_pressed("interact"):
		if multiplayer.is_server():
			_queue_action("interact", facing)
		else:
			_submit_action.rpc_id(1, "interact", facing)


@rpc("any_peer", "call_remote", "unreliable")
func _submit_input(direction, facing_dir):
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != int(str(name)):
		return

	_apply_input(direction, facing_dir)


func _apply_input(direction, facing_dir):
	input_direction = clampf(direction, -1.0, 1.0)
	if facing_dir != 0:
		facing = 1 if facing_dir > 0 else -1


@rpc("any_peer", "call_remote", "reliable")
func _submit_action(action, facing_dir):
	var sender = multiplayer.get_remote_sender_id()

	if not multiplayer.is_server() or sender != int(str(name)):
		return

	_queue_action(action, facing_dir)


func _queue_action(action, facing_dir):
	if action == "jump":
		jump_queued = true
	elif action == "interact":
		interact_queued = true
		interact_facing = facing_dir


func _find_held():
	for t in get_tree().get_nodes_in_group("throwable"):
		if t.holder == self:
			return t

	return null


func _find_held_player():
	for p in get_tree().get_nodes_in_group("player"):
		if p != self and p.carried_by == self:
			return p

	return null


func _nearest_throwable():
	var nearest = null
	var best = INF

	for body in pickup_area.get_overlapping_bodies():
		if not body.is_in_group("throwable"):
			continue

		if body.holder != null:
			continue

		var d = global_position.distance_to(body.global_position)

		if d < best:
			best = d
			nearest = body

	return nearest


func _nearest_player():
	var nearest = null
	var best = INF

	for body in pickup_area.get_overlapping_bodies():
		if not body.is_in_group("player") or body == self:
			continue

		if body.carried_by != null or body._find_held_player() != null:
			continue

		var d = global_position.distance_to(body.global_position)

		if d < best:
			best = d
			nearest = body

	return nearest


func _release_carry():
	carried_by = null
	thrown = false
	collision_layer = default_layer
	collision_mask = default_mask
	velocity = Vector2.ZERO


func set_carried_by(pid):
	if not multiplayer.is_server():
		return

	_apply_carried_by(pid)
	for peer_id in multiplayer.get_peers():
		_rpc_set_carried_by.rpc_id(peer_id, pid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_carried_by(pid):
	if multiplayer.get_remote_sender_id() != 1:
		return

	_apply_carried_by(pid)


func _apply_carried_by(pid):
	if pid <= 0:
		_release_carry()
		return

	var carrier = get_parent().get_node_or_null(str(pid))

	if carrier == null or carrier == self:
		_release_carry()
		return

	SoundEffects.play(&"pickup", global_position)
	carried_by = carrier
	thrown = false
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 0


func launch_player(vel):
	if not multiplayer.is_server():
		return

	var held_player = _find_held_player()

	if held_player != null:
		held_player.set_carried_by(0)

	_apply_launch(vel)
	for peer_id in multiplayer.get_peers():
		_rpc_launch_player.rpc_id(peer_id, vel)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_launch_player(vel):
	if multiplayer.get_remote_sender_id() != 1:
		return

	_apply_launch(vel)


func _apply_launch(vel):
	SoundEffects.play(&"throw", global_position)
	_release_carry()
	thrown = true
	velocity = vel


func _handle_interact(sender, facing_dir):
	if not multiplayer.is_server() or sender != int(str(name)):
		return

	if carried_by != null:
		set_carried_by(0)
		return

	var held_player = _find_held_player()

	if held_player != null:
		var dir = Vector2(facing_dir, -0.7).normalized()
		held_player.launch_player(dir * PLAYER_THROW_SPEED)
		return

	var held = _find_held()

	if held != null:
		var mass_value = 1.0
		var multiplier = 1.0
		var data = held.get("data")

		if data != null:
			mass_value = data.get("mass")
			multiplier = data.get("throw_power_multiplier")

		var speed_value = base_throw_speed * multiplier / (1.0 + 0.25 * (mass_value - 1.0))
		var dir = Vector2(facing_dir, -0.7).normalized()
		held.throw_item.rpc(dir * speed_value * mass_value)
		return

	var target = null
	var item_target = _nearest_throwable()
	var player_target = _nearest_player()

	if item_target != null and player_target != null:
		var item_dist = global_position.distance_to(item_target.global_position)
		var player_dist = global_position.distance_to(player_target.global_position)

		if player_dist < item_dist:
			target = player_target
		else:
			target = item_target
	elif item_target != null:
		target = item_target
	else:
		target = player_target

	if target != null:
		if target.is_in_group("player"):
			target.set_carried_by(sender)
		else:
			target.pick_up.rpc(sender)

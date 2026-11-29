extends CharacterBody2D

@export var speed = 340.0
@export var jump_velocity = -820.0
@export var base_throw_speed = 900.0

var facing = 1

@onready var pickup_area = $PickupArea
@onready var body_rect = $Body


func _ready():
	add_to_group("player")
	var pid = int(str(name))
	set_multiplayer_authority(pid)

	body_rect.size = Vector2(36, 56)
	body_rect.position = Vector2(-18, -28)
	body_rect.color = Color.from_hsv(float(pid % 7) / 7.0, 0.6, 0.95)


func _physics_process(delta):
	if not is_multiplayer_authority():
		return

	var direction = Input.get_axis("move_left", "move_right")
	velocity.x = direction * speed

	if direction > 0.0:
		facing = 1
	elif direction < 0.0:
		facing = -1

	if not is_on_floor():
		velocity.y += 1400.0 * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	if Input.is_action_just_pressed("interact"):
		request_interact.rpc_id(1, facing)

	move_and_slide()

	if position.y > 2000.0:
		position = Vector2(200, 600)
		velocity = Vector2.ZERO


func _find_held():
	for t in get_tree().get_nodes_in_group("throwable"):
		if t.holder == self:
			return t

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


func _nearest_item():
	var nearest = null
	var best = INF

	for area in pickup_area.get_overlapping_areas():
		if not area.is_in_group("item_pickup"):
			continue

		var d = global_position.distance_to(area.global_position)

		if d < best:
			best = d
			nearest = area

	return nearest


@rpc("any_peer", "call_local", "reliable")
func request_interact(facing_dir):
	if not multiplayer.is_server():
		return

	var sender = multiplayer.get_remote_sender_id()

	if sender == 0:
		sender = 1

	if sender != get_multiplayer_authority():
		return

	var held = _find_held()

	if held != null:
		var mass_value = 1.0
		var multiplier = 1.0

		if held.data != null:
			mass_value = held.data.get("mass")
			multiplier = held.data.get("throw_power_multiplier")

		var speed_value = base_throw_speed * multiplier / (1.0 + 0.25 * (mass_value - 1.0))
		var dir = Vector2(facing_dir, -0.7).normalized()
		held.throw_item(dir * speed_value * mass_value)
		return

	var target = _nearest_throwable()

	if target != null:
		target.pick_up(self)
		return

	var item = _nearest_item()

	if item != null:
		get_tree().current_scene.server_collect_item(item, sender)

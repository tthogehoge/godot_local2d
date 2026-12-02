extends Node2D

const PLAYER_SCENE = preload("res://scenes/player.tscn")
const THROWABLE_SCENE = preload("res://scenes/throwable.tscn")
const ITEM_THROWABLE_SCENE = preload("res://scenes/item_throwable.tscn")
const CREATURE_SCENE = preload("res://scenes/creature_throwable.tscn")
const CREATURE_IDS = ["bird", "boar", "bunny", "deer", "bear", "fox", "wolf"]
const WAITING_SCENE = "res://ui/waiting_host.tscn"

@onready var players = $Players
@onready var player_spawner = $PlayerSpawner
@onready var throwable_spawner = $ThrowableSpawner
@onready var generator = $StageGenerator
@onready var camera = $Camera2D
@onready var hud_label = $HUD/Label

var stage_seed = 0
var seed_received = false
var goal_reached = false
var goal_message = ""
var stage_number = 1
var celebrating = false
var pending_seed = -1
var gate_opened = false
var gate_installed = 0
var camera_shake_tween = null
var item_drop_timer = 15.0
var random_drop_timer = 6.0
var stage_token = 0

const ITEM_DROP_INTERVAL = 15.0
const RANDOM_DROP_INTERVAL = 6.0
const ITEM_DROP_HEIGHT = 4.0
const MAX_THROWABLES = 50
const RANDOM_DROP_POOL = [
	"crate", "crate", "crate",
	"barrel", "barrel",
	"explosive_barrel",
	"heavy_block",
	"bird", "boar", "bunny", "deer", "bear", "fox", "wolf",
	"item:bomb", "item:red_key", "item:battery", "item:food",
]


func _ready():
	player_spawner.add_spawnable_scene("res://scenes/player.tscn")
	throwable_spawner.spawn_function = Callable(self, "_spawn_throwable_custom")
	generator.spawn_throwable_cb = Callable(self, "_server_spawn_throwable")
	generator.stage_generated.connect(_on_stage_generated)

	# 画面サイズに関わらず縦方向の見える範囲をデザイン解像度に揃える
	get_viewport().size_changed.connect(_update_camera_zoom)
	_update_camera_zoom()

	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		stage_seed = randi()
		generator.stage_number = stage_number
		generator.generate(stage_seed, true)
		if PlayerSettings.host_plays:
			_spawn_player(1, PlayerSettings.char_index)
	else:
		_client_start()

	_refresh_hud()


# PC 1280x720 での見え方(ズーム0.9 = 縦800ワールド単位)を基準に、
# 画面の高さからズームを逆算する。スマホの高解像度画面でも
# キャラが極端に小さくならないようにする。
func _update_camera_zoom():
	var zoom_value = get_viewport_rect().size.y / 800.0
	camera.zoom = Vector2(zoom_value, zoom_value)


func _client_start():
	var peer = multiplayer.multiplayer_peer

	if peer == null:
		return

	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		await multiplayer.connected_to_server

	# サーバーが待機シーンから game シーンへ遷移する間は RPC が届かないためリトライする
	while not seed_received and is_inside_tree():
		_request_seed.rpc_id(1, PlayerSettings.char_index)
		await get_tree().create_timer(0.5).timeout


@rpc("any_peer", "call_remote", "reliable")
func _request_seed(char_index):
	if not multiplayer.is_server():
		return

	var sender = multiplayer.get_remote_sender_id()
	_receive_seed.rpc_id(sender, stage_seed, stage_number)
	_spawn_player(sender, char_index)


@rpc("authority", "call_remote", "reliable")
func _receive_seed(new_seed, new_stage_number):
	seed_received = true
	stage_seed = new_seed
	stage_number = new_stage_number

	if celebrating:
		pending_seed = new_seed
		return

	generator.stage_number = stage_number
	generator.generate(new_seed, false)


func _spawn_player(peer_id, char_index):
	if players.get_node_or_null(str(peer_id)) != null:
		return

	var player = PLAYER_SCENE.instantiate()
	player.name = str(peer_id)
	player.char_index = char_index
	player.position = generator.start_position + Vector2(players.get_child_count() * 48.0, 0.0)
	players.add_child(player, true)


func _on_stage_generated(_start_pos, _goal_pos):
	celebrating = false
	pending_seed = -1
	goal_reached = false
	goal_message = ""
	gate_opened = false
	gate_installed = 0

	if multiplayer.is_server():
		for player in players.get_children():
			player.set_carried_by(0)
			player.position = generator.start_position + Vector2(player.get_index() * 48.0, 0.0)
			player.velocity = Vector2.ZERO

		var follower_counts = {}
		for creature in get_tree().get_nodes_in_group("creature"):
			var followed_player = creature.get_followed_player()

			if followed_player == null:
				continue

			var player_id = followed_player.get_instance_id()
			var count = int(follower_counts.get(player_id, 0))
			var side = -1.0 if followed_player.facing >= 0 else 1.0
			var row = floori(float(count) / 3.0)
			var column = count % 3
			var spawn_offset = Vector2(side * (64.0 + column * 48.0), -32.0 - row * 48.0)
			creature.prepare_for_next_stage(followed_player.global_position + spawn_offset)
			follower_counts[player_id] = count + 1

	_refresh_hud()


func _server_goal_check():
	if goal_reached or players.get_child_count() == 0:
		return

	var floor_y = generator.goal_position.y + generator.TILE * 0.5
	var in_goal = 0

	for p in players.get_children():
		var dx = abs(p.global_position.x - generator.goal_position.x)
		var dy = floor_y - p.global_position.y

		# ゴール列の x かつ床から上 6 タイル以内なら、物の上に乗っていてもゴール扱い
		if dx <= generator.TILE * 0.75 and dy >= -20.0 and dy <= generator.TILE * 6.0:
			in_goal += 1

	if in_goal >= players.get_child_count():
		goal_reached = true
		_rpc_goal_reached.rpc()


@rpc("authority", "call_local", "reliable")
func _rpc_goal_reached():
	if celebrating:
		return

	celebrating = true
	goal_message = "STAGE %d CLEAR!" % stage_number
	_refresh_hud()
	_play_celebration_effects()

	var token = stage_token
	await get_tree().create_timer(2.6).timeout

	if token != stage_token:
		return

	if multiplayer.is_server():
		stage_number += 1
		stage_seed = randi()
		pending_seed = -1
		_clear_throwables()
		generator.stage_number = stage_number
		generator.generate(stage_seed, true)

		for peer_id in multiplayer.get_peers():
			_receive_seed.rpc_id(peer_id, stage_seed, stage_number)
	else:
		celebrating = false

		if pending_seed >= 0:
			generator.stage_number = stage_number
			generator.generate(pending_seed, false)
			pending_seed = -1


func _play_celebration_effects():
	SoundEffects.play(&"stage_clear", generator.goal_position)
	var goal_pos = generator.goal_position

	var confetti = CPUParticles2D.new()
	confetti.position = goal_pos + Vector2(0, -96)
	confetti.amount = 140
	confetti.one_shot = true
	confetti.explosiveness = 1.0
	confetti.lifetime = 1.6
	confetti.spread = 180.0
	confetti.gravity = Vector2(0, 1100)
	confetti.initial_velocity_min = 500.0
	confetti.initial_velocity_max = 1000.0
	confetti.angular_velocity_min = -540.0
	confetti.angular_velocity_max = 540.0
	confetti.scale_amount_min = 6.0
	confetti.scale_amount_max = 12.0

	var ramp = Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.2))
	ramp.set_color(1, Color(1.0, 0.3, 0.45))
	confetti.color_initial_ramp = ramp

	add_child(confetti)
	confetti.emitting = true

	var cleanup = create_tween()
	cleanup.tween_interval(3.0)
	cleanup.tween_callback(confetti.queue_free)

	var flash = ColorRect.new()
	flash.color = Color(1.0, 1.0, 1.0, 0.0)
	$HUD.add_child(flash)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)

	var flash_tween = create_tween()
	flash_tween.tween_property(flash, "color:a", 0.85, 0.12)
	flash_tween.tween_property(flash, "color:a", 0.0, 0.9)
	flash_tween.tween_callback(flash.queue_free)

	var big = Label.new()
	big.text = goal_message
	big.add_theme_font_size_override("font_size", 72)
	big.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	big.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.1))
	big.add_theme_constant_override("outline_size", 10)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	$HUD.add_child(big)
	big.set_anchors_preset(Control.PRESET_FULL_RECT)
	big.modulate.a = 0.0

	var label_tween = create_tween()
	label_tween.tween_property(big, "modulate:a", 1.0, 0.3)
	label_tween.tween_interval(1.6)
	label_tween.tween_property(big, "modulate:a", 0.0, 0.5)
	label_tween.tween_callback(big.queue_free)

	var zoom_tween = create_tween()
	var base_zoom = camera.zoom
	zoom_tween.tween_property(camera, "zoom", base_zoom * 1.1667, 0.25)
	zoom_tween.tween_property(camera, "zoom", base_zoom, 0.8)


func _clear_throwables():
	for t in $Throwables.get_children():
		if t.is_in_group("creature") and t.get_followed_player() != null:
			continue

		t.queue_free()


func _physics_process(_delta):
	if multiplayer.is_server():
		_server_gate_check()
		_server_goal_check()


func _player_near_with_item_held(x, item_id, range_value):
	for item in get_tree().get_nodes_in_group("item_throwable"):
		if item.holder == null:
			continue

		if str(item.item_data.get("id")) != item_id:
			continue

		if absf(item.holder.global_position.x - x) > range_value:
			continue

		return item

	return null


func _server_gate_check():
	if gate_opened:
		return

	var gate = generator.get_node_or_null("GeneratedStage/GoalGate")

	if gate == null:
		return

	if generator.gate_type == "door":
		var key = _player_near_with_item_held(gate.global_position.x, "red_key", 100.0)

		if key != null:
			for lock in gate.get_children():
				if lock.is_in_group("gate_lock") and key.global_position.distance_to(lock.global_position) < 120.0:
					key.queue_free()
					_rpc_open_gate.rpc()
					break

		return

	if generator.gate_type == "machine":
		var battery = _player_near_with_item_held(gate.global_position.x, "battery", 100.0)

		if battery != null:
			battery.queue_free()
			server_install_battery()


func server_explosion(pos, power):
	if not multiplayer.is_server():
		return

	_rpc_explosion_effect.rpc(pos)

	if generator.gate_type == "breakable" and not gate_opened:
		var gate = generator.get_node_or_null("GeneratedStage/GoalGate")
		var hits_gate = gate != null and _explosion_hits_gate(gate, pos)

		if hits_gate:
			_rpc_break_gate.rpc(pos)

	for creature in get_tree().get_nodes_in_group("creature"):
		if creature.global_position.distance_to(pos) <= 200.0:
			creature.cancel_chase()

	for p in players.get_children():
		if p.global_position.distance_to(pos) > 200.0:
			continue

		var dir = (p.global_position - pos).normalized() + Vector2(0.0, -0.6)
		var strength = min(power * 0.35, 900.0)

		p.launch_player(dir.normalized() * strength)


func play_networked_sfx(sound_id: StringName, pos: Vector2):
	if multiplayer.is_server():
		_rpc_play_sfx.rpc(sound_id, pos)


@rpc("authority", "call_local", "unreliable")
func _rpc_play_sfx(sound_id: StringName, pos: Vector2):
	SoundEffects.play(sound_id, pos)


func _explosion_hits_gate(gate, explosion_pos):
	var half_width = generator.TILE * 0.5
	var half_height = (generator.ROOM_H + 12) * generator.TILE * 0.5
	var offset = explosion_pos - gate.global_position
	var outside = Vector2(
		maxf(absf(offset.x) - half_width, 0.0),
		maxf(absf(offset.y) - half_height, 0.0)
	)
	var distance = outside.length()
	var hit = distance <= 180.0
	return hit


func server_install_battery():
	if not multiplayer.is_server() or gate_opened:
		return

	gate_installed += 1

	if gate_installed >= 2:
		_rpc_open_gate.rpc()
	else:
		_rpc_gate_progress.rpc(gate_installed)


@rpc("authority", "call_local", "reliable")
func _rpc_open_gate():
	if gate_opened:
		return

	gate_opened = true
	var gate = generator.get_node_or_null("GeneratedStage/GoalGate")
	var gate_pos = generator.goal_position

	if gate != null:
		gate_pos = gate.global_position

	_dismiss_gate()
	SoundEffects.play(&"gate_open", gate_pos)
	var effect_color = Color(1.0, 0.3, 0.25) if generator.gate_type == "door" else Color(0.25, 0.7, 1.0)
	_play_gate_open_effect(gate_pos, effect_color)


@rpc("authority", "call_local", "reliable")
func _rpc_break_gate(explosion_pos):
	if gate_opened:
		return

	gate_opened = true
	var gate = generator.get_node_or_null("GeneratedStage/GoalGate")
	var gate_pos = explosion_pos

	if gate != null:
		gate_pos = gate.global_position
		gate.queue_free()

	_play_gate_open_effect(gate_pos, Color(1.0, 0.55, 0.2))
	_spawn_explosion_effect(gate_pos)


@rpc("authority", "call_local", "reliable")
func _rpc_explosion_effect(pos):
	_shake_camera()
	SoundEffects.play(&"explosion", pos)
	_spawn_explosion_effect(pos)


@rpc("authority", "call_local", "reliable")
func _rpc_gate_progress(installed):
	gate_installed = installed
	var gate = generator.get_node_or_null("GeneratedStage/GoalGate")

	if gate == null:
		return

	SoundEffects.play(&"gate_progress", gate.global_position)

	var label = gate.get_node_or_null("GateLabel")

	if label != null:
		label.text = "バッテリー %d/2" % installed
		label.add_theme_font_size_override("font_size", 24)
		label.add_theme_color_override("font_color", Color(0.45, 0.9, 1.0))
		label.add_theme_color_override("font_outline_color", Color(0.02, 0.08, 0.2))
		label.add_theme_constant_override("outline_size", 5)

	_play_gate_activation_effect(gate)


func _play_gate_activation_effect(gate):
	var pulse = create_tween()
	pulse.tween_property(gate, "modulate", Color(0.45, 0.85, 1.0), 0.08)
	pulse.tween_property(gate, "modulate", Color.WHITE, 0.3)

	var burst = CPUParticles2D.new()
	burst.position = gate.global_position
	burst.amount = 36
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.lifetime = 0.8
	burst.spread = 180.0
	burst.gravity = Vector2.ZERO
	burst.initial_velocity_min = 180.0
	burst.initial_velocity_max = 420.0
	burst.scale_amount_min = 4.0
	burst.scale_amount_max = 9.0
	burst.color = Color(0.25, 0.75, 1.0)
	add_child(burst)
	burst.emitting = true

	var cleanup = create_tween()
	cleanup.tween_interval(1.2)
	cleanup.tween_callback(burst.queue_free)


func _play_gate_open_effect(pos, effect_color):
	_shake_camera()

	var burst = CPUParticles2D.new()
	burst.position = pos
	burst.z_index = 20
	burst.amount = 80
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.lifetime = 1.2
	burst.spread = 180.0
	burst.gravity = Vector2(0.0, 180.0)
	burst.initial_velocity_min = 260.0
	burst.initial_velocity_max = 680.0
	burst.scale_amount_min = 5.0
	burst.scale_amount_max = 12.0

	var particle_ramp = Gradient.new()
	particle_ramp.set_color(0, effect_color)
	particle_ramp.set_color(1, Color(effect_color.r, effect_color.g, effect_color.b, 0.0))
	burst.color_ramp = particle_ramp

	add_child(burst)
	burst.emitting = true

	var flash = ColorRect.new()
	flash.color = Color(effect_color.r, effect_color.g, effect_color.b, 0.0)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$HUD.add_child(flash)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	$HUD.move_child(flash, 0)

	var flash_tween = create_tween()
	flash_tween.tween_property(flash, "color:a", 0.6, 0.06)
	flash_tween.tween_property(flash, "color:a", 0.0, 0.4)
	flash_tween.tween_callback(flash.queue_free)

	var cleanup = create_tween()
	cleanup.tween_interval(1.5)
	cleanup.tween_callback(burst.queue_free)


func _shake_camera():
	if camera_shake_tween != null and camera_shake_tween.is_running():
		camera_shake_tween.kill()

	camera.offset = Vector2.ZERO
	camera_shake_tween = create_tween()

	for offset in [
		Vector2(24.0, 14.0),
		Vector2(-21.0, -16.0),
		Vector2(16.0, -10.0),
		Vector2(-11.0, 8.0),
		Vector2(6.0, -4.0),
		Vector2.ZERO,
	]:
		camera_shake_tween.tween_property(camera, "offset", offset, 0.05)


func _dismiss_gate():
	var gate = generator.get_node_or_null("GeneratedStage/GoalGate")

	if gate == null:
		return

	var tween = create_tween()
	tween.tween_property(gate, "modulate:a", 0.0, 0.4)
	tween.tween_callback(gate.queue_free)


func _spawn_explosion_effect(pos):
	var burst = CPUParticles2D.new()
	burst.position = pos
	burst.amount = 60
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.lifetime = 0.8
	burst.spread = 180.0
	burst.initial_velocity_min = 300.0
	burst.initial_velocity_max = 700.0
	burst.gravity = Vector2(0, 600)
	burst.scale_amount_min = 4.0
	burst.scale_amount_max = 9.0
	burst.color = Color(1.0, 0.55, 0.15)
	add_child(burst)
	burst.emitting = true

	var cleanup = create_tween()
	cleanup.tween_interval(1.5)
	cleanup.tween_callback(burst.queue_free)


func _on_peer_disconnected(peer_id):
	var player = players.get_node_or_null(str(peer_id))

	if player != null:
		player.queue_free()

	if multiplayer.is_server():
		var remaining = 0

		for p in players.get_children():
			if not p.is_queued_for_deletion():
				remaining += 1

		if remaining == 0:
			# 誰もいなくなったらステージごと破棄して待機シーンへ(負荷軽減)
			get_tree().change_scene_to_file.call_deferred(WAITING_SCENE)


func _server_spawn_throwable(id, pos):
	throwable_spawner.spawn({"id": id, "pos": pos})


func _spawn_throwable_custom(info):
	var id = str(info["id"])

	if id.begins_with("item:"):
		var item = ITEM_THROWABLE_SCENE.instantiate()
		item.item_data = load("res://data/items/%s.tres" % id.trim_prefix("item:"))
		item.position = info["pos"]
		return item

	if id in CREATURE_IDS:
		var creature = CREATURE_SCENE.instantiate()
		creature.data = load("res://data/throwables/%s.tres" % id)
		creature.position = info["pos"]
		return creature

	var item = THROWABLE_SCENE.instantiate()
	item.data = load("res://data/throwables/%s.tres" % id)
	item.position = info["pos"]
	return item


func _refresh_hud():
	var text = "STAGE %d\nA/D 移動  Space ジャンプ  E 拾う/投げる\n" % stage_number

	if goal_message != "":
		text += goal_message + "\n"

	hud_label.text = text


func _process(delta):
	var local_player = players.get_node_or_null(str(multiplayer.get_unique_id()))

	if local_player != null:
		if not camera.is_current():
			camera.make_current()
		camera.global_position = Vector2(local_player.global_position.x, 384.0)

	if multiplayer.is_server() and not gate_opened:
		item_drop_timer -= delta

		if item_drop_timer <= 0.0:
			item_drop_timer = ITEM_DROP_INTERVAL
			_drop_missing_required_item()

		random_drop_timer -= delta

		if random_drop_timer <= 0.0:
			random_drop_timer = RANDOM_DROP_INTERVAL
			_spawn_random_drop()


func random_drop_position():
	var living_players = get_tree().get_nodes_in_group("player").filter(func(p): return p.carried_by == null)

	if living_players.is_empty():
		return Vector2.INF

	var target = living_players[randi() % living_players.size()]
	var gate_x = (generator.room_count - 1) * generator.ROOM_W * generator.TILE
	var space = get_world_2d().direct_space_state

	for i in 5:
		var x = clampf(target.global_position.x + randf_range(-240.0, 240.0), 2.0 * generator.TILE, gate_x - 2.0 * generator.TILE)
		var query = PhysicsRayQueryParameters2D.create(Vector2(x, 32.0), Vector2(x, 960.0), 2)
		var hit = space.intersect_ray(query)

		if hit:
			return Vector2(x, hit.position.y - 72.0)

	return Vector2(clampf(target.global_position.x, 2.0 * generator.TILE, gate_x - 2.0 * generator.TILE), ITEM_DROP_HEIGHT)


func _spawn_random_drop():
	if get_tree().get_nodes_in_group("throwable").size() >= MAX_THROWABLES:
		return

	var pos = random_drop_position()

	if pos == Vector2.INF:
		return

	var id = RANDOM_DROP_POOL[randi() % RANDOM_DROP_POOL.size()]
	var node = throwable_spawner.spawn({"id": id, "pos": pos})

	if node != null:
		node.settle_grace = 1.5


func _required_item_id():
	if generator.gate_type == "machine":
		return "battery"
	elif generator.gate_type == "breakable":
		return "bomb"

	return "red_key"


func _drop_missing_required_item():
	var item_id = _required_item_id()
	var needed = 2 if item_id == "battery" else 1
	var existing = 0

	for item in get_tree().get_nodes_in_group("item_throwable"):
		if item.item_data != null and str(item.item_data.get("id")) == item_id:
			existing += 1

	var missing = needed - existing - gate_installed

	if missing <= 0:
		return

	var pos = random_drop_position()

	if pos == Vector2.INF:
		return

	var node = throwable_spawner.spawn({"id": "item:%s" % item_id, "pos": pos})

	if node != null:
		node.settle_grace = 1.5

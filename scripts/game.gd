extends Node2D

const PLAYER_SCENE = preload("res://scenes/player.tscn")
const THROWABLE_SCENE = preload("res://scenes/throwable.tscn")
const ITEM_THROWABLE_SCENE = preload("res://scenes/item_throwable.tscn")

@onready var players = $Players
@onready var player_spawner = $PlayerSpawner
@onready var throwable_spawner = $ThrowableSpawner
@onready var generator = $StageGenerator
@onready var camera = $Camera2D
@onready var hud_label = $HUD/Label

var stage_seed = 0
var goal_reached = false
var players_in_goal = {}
var goal_message = ""
var stage_number = 1
var celebrating = false
var pending_seed = -1
var player_hp = {}
var downed_peers = {}
var local_downed = false
var gate_opened = false
var gate_installed = 0


func _ready():
	player_spawner.add_spawnable_scene("res://scenes/player.tscn")
	throwable_spawner.spawn_function = Callable(self, "_spawn_throwable_custom")
	generator.spawn_throwable_cb = Callable(self, "_server_spawn_throwable")
	generator.stage_generated.connect(_on_stage_generated)

	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		stage_seed = randi()
		generator.generate(stage_seed, true)
		_spawn_player(1)
	else:
		_client_start()

	_refresh_hud()


func _client_start():
	var peer = multiplayer.multiplayer_peer

	if peer == null:
		return

	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		await multiplayer.connected_to_server

	_request_seed.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_seed():
	if not multiplayer.is_server():
		return

	var sender = multiplayer.get_remote_sender_id()
	_receive_seed.rpc_id(sender, stage_seed, stage_number)
	_spawn_player(sender)


@rpc("authority", "call_remote", "reliable")
func _receive_seed(new_seed, new_stage_number):
	stage_seed = new_seed
	stage_number = new_stage_number

	if celebrating:
		pending_seed = new_seed
		return

	generator.generate(new_seed, false)


func _spawn_player(peer_id):
	if players.get_node_or_null(str(peer_id)) != null:
		return

	var player = PLAYER_SCENE.instantiate()
	player.name = str(peer_id)
	player.position = generator.start_position + Vector2(players.get_child_count() * 48.0, 0.0)
	players.add_child(player, true)


func _on_stage_generated(_start_pos, _goal_pos):
	celebrating = false
	pending_seed = -1
	goal_reached = false
	players_in_goal = {}
	goal_message = ""
	player_hp = {}
	downed_peers = {}
	local_downed = false
	gate_opened = false
	gate_installed = 0

	for p in players.get_children():
		p.set_downed(false)

	var local_player = players.get_node_or_null(str(multiplayer.get_unique_id()))

	if local_player != null:
		local_player.position = generator.start_position + Vector2(local_player.get_index() * 48.0, 0.0)
		local_player.velocity = Vector2.ZERO

	_refresh_hud()

	var area = generator.get_node_or_null("GeneratedStage/GoalArea")

	if area != null:
		area.body_entered.connect(_on_goal_body_entered)
		area.body_exited.connect(_on_goal_body_exited)


func _on_goal_body_entered(body):
	if goal_reached or not multiplayer.is_server():
		return

	if not body.is_in_group("player"):
		return

	# ステージ再生成直後、物理判定が旧位置のままの残像イベントを棄却する
	if body.global_position.distance_to(generator.goal_position) > 100.0:
		return

	players_in_goal[body.name] = true
	_check_goal()


func _on_goal_body_exited(body):
	if goal_reached or not multiplayer.is_server():
		return

	players_in_goal.erase(body.name)


func _check_goal():
	var total = players.get_child_count()

	if total == 0 or players_in_goal.size() < total:
		return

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

	await get_tree().create_timer(2.6).timeout

	if multiplayer.is_server():
		stage_number += 1
		stage_seed = randi()
		pending_seed = -1
		_clear_throwables()
		generator.generate(stage_seed, true)

		for peer_id in multiplayer.get_peers():
			_receive_seed.rpc_id(peer_id, stage_seed, stage_number)
	else:
		celebrating = false

		if pending_seed >= 0:
			generator.generate(pending_seed, false)
			pending_seed = -1


func _play_celebration_effects():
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
	zoom_tween.tween_property(camera, "zoom", Vector2(1.05, 1.05), 0.25)
	zoom_tween.tween_property(camera, "zoom", Vector2(0.9, 0.9), 0.8)


func _clear_throwables():
	for t in throwable_spawner.get_children():
		t.queue_free()


func _physics_process(_delta):
	if multiplayer.is_server():
		_server_gate_check()
		_server_revive_check()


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
			key.queue_free()
			_rpc_open_gate.rpc()

		return

	if generator.gate_type == "machine":
		var battery = _player_near_with_item_held(gate.global_position.x, "battery", 100.0)

		if battery != null:
			battery.queue_free()
			server_install_battery()


func _server_revive_check():
	for pid in downed_peers.keys():
		var downed_player = players.get_node_or_null(str(pid))

		if downed_player == null:
			downed_peers.erase(pid)
			continue

		for item in get_tree().get_nodes_in_group("item_throwable"):
			if item.holder == null:
				continue

			if str(item.item_data.get("id")) != "health_kit":
				continue

			if item.holder.name == str(pid):
				continue

			if item.holder.global_position.distance_to(downed_player.global_position) > 100.0:
				continue

			item.queue_free()
			_set_downed(pid, false, 2)
			return


func server_explosion_damage(pos, _power):
	if not multiplayer.is_server():
		return

	_rpc_explosion_effect.rpc(pos)

	if generator.gate_type == "breakable" and not gate_opened:
		var gate = generator.get_node_or_null("GeneratedStage/GoalGate")

		if gate != null and gate.global_position.distance_to(pos) < 200.0:
			_rpc_break_gate.rpc(pos)

	for p in players.get_children():
		var pid = int(str(p.name))

		if p.global_position.distance_to(pos) > 170.0:
			continue

		var hp = player_hp.get(pid, 3) - 1

		if hp <= 0:
			_set_downed(pid, true, 0)
		else:
			_rpc_set_hp.rpc(pid, hp)


func server_install_battery():
	if not multiplayer.is_server() or gate_opened:
		return

	gate_installed += 1

	if gate_installed >= 2:
		_rpc_open_gate.rpc()
	else:
		_rpc_gate_progress.rpc(gate_installed)


func server_revive_player(pid):
	if not multiplayer.is_server():
		return

	if downed_peers.has(pid):
		_set_downed(pid, false, 2)


func _set_downed(pid, downed_value, recover_hp):
	if downed_value:
		if downed_peers.has(pid):
			return

		downed_peers[pid] = true
		_rpc_set_downed.rpc(pid, true)
		_rpc_set_hp.rpc(pid, 0)
		_auto_recover(pid)
		return

	downed_peers.erase(pid)
	player_hp[pid] = recover_hp
	_rpc_set_downed.rpc(pid, false)
	_rpc_set_hp.rpc(pid, recover_hp)


func _auto_recover(pid):
	await get_tree().create_timer(6.0).timeout

	if not downed_peers.has(pid):
		return

	_set_downed(pid, false, 1)


@rpc("authority", "call_local", "reliable")
func _rpc_set_hp(peer_id, hp):
	player_hp[peer_id] = hp

	if peer_id == multiplayer.get_unique_id():
		_refresh_hud()


@rpc("authority", "call_local", "reliable")
func _rpc_set_downed(peer_id, downed_value):
	var player = players.get_node_or_null(str(peer_id))

	if player != null:
		player.set_downed(downed_value)

	if peer_id == multiplayer.get_unique_id():
		local_downed = downed_value
		_refresh_hud()


@rpc("authority", "call_local", "reliable")
func _rpc_open_gate():
	if gate_opened:
		return

	gate_opened = true
	_dismiss_gate()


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

	_spawn_explosion_effect(gate_pos)


@rpc("authority", "call_local", "reliable")
func _rpc_explosion_effect(pos):
	_spawn_explosion_effect(pos)


@rpc("authority", "call_local", "reliable")
func _rpc_gate_progress(installed):
	gate_installed = installed

	var gate = generator.get_node_or_null("GeneratedStage/GoalGate")

	if gate == null:
		return

	var label = gate.get_node_or_null("GateLabel")

	if label != null:
		label.text = "バッテリー %d/2" % installed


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
	players_in_goal.erase(str(peer_id))
	var player = players.get_node_or_null(str(peer_id))

	if player != null:
		player.queue_free()


func _server_spawn_throwable(id, pos):
	throwable_spawner.spawn({"id": id, "pos": pos})


func _spawn_throwable_custom(info):
	var id = str(info["id"])

	if id.begins_with("item:"):
		var item = ITEM_THROWABLE_SCENE.instantiate()
		item.item_data = load("res://data/items/%s.tres" % id.trim_prefix("item:"))
		item.position = info["pos"]
		return item

	var item = THROWABLE_SCENE.instantiate()
	item.data = load("res://data/throwables/%s.tres" % id)
	item.position = info["pos"]
	return item


func _refresh_hud():
	var text = "STAGE %d\nA/D 移動  Space ジャンプ  E 拾う/投げる\n" % stage_number

	if goal_message != "":
		text += goal_message + "\n"

	var my_pid = multiplayer.get_unique_id()
	var my_hp = player_hp.get(my_pid, 3)
	var hp_text = "HP %d" % my_hp

	if local_downed:
		hp_text += "  [DOWN] 待ってるか回復キットで蘇生"

	text += "HP: %s" % hp_text
	hud_label.text = text


func _process(_delta):
	var local_player = players.get_node_or_null(str(multiplayer.get_unique_id()))

	if local_player != null:
		camera.position = Vector2(local_player.position.x, 384.0)

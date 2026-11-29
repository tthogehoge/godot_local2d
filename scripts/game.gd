extends Node2D

const PLAYER_SCENE = preload("res://scenes/player.tscn")
const THROWABLE_SCENE = preload("res://scenes/throwable.tscn")

@onready var players = $Players
@onready var player_spawner = $PlayerSpawner
@onready var throwable_spawner = $ThrowableSpawner
@onready var generator = $StageGenerator
@onready var camera = $Camera2D
@onready var hud_label = $HUD/Label

var stage_seed = 0
var inventories = {}
var goal_reached = false
var players_in_goal = {}
var goal_message = ""
var stage_number = 1
var celebrating = false
var pending_seed = -1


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


func _on_peer_disconnected(peer_id):
	players_in_goal.erase(str(peer_id))
	var player = players.get_node_or_null(str(peer_id))

	if player != null:
		player.queue_free()


func _server_spawn_throwable(id, pos):
	throwable_spawner.spawn({"id": id, "pos": pos})


func _spawn_throwable_custom(info):
	var item = THROWABLE_SCENE.instantiate()
	item.data = load("res://data/throwables/%s.tres" % info["id"])
	item.position = info["pos"]
	return item


func server_collect_item(item_node, peer_id):
	if not multiplayer.is_server():
		return

	var item_id = str(item_node.item_data.get("id"))
	_rpc_collect_item.rpc(str(item_node.name), peer_id, item_id)


@rpc("authority", "call_local", "reliable")
func _rpc_collect_item(item_name, peer_id, item_id):
	var stage = generator.get_node_or_null("GeneratedStage")

	if stage != null:
		var node = stage.get_node_or_null(item_name)

		if node != null:
			node.queue_free()

	if not inventories.has(peer_id):
		inventories[peer_id] = {}

	inventories[peer_id][item_id] = inventories[peer_id].get(item_id, 0) + 1
	_refresh_hud()


func _refresh_hud():
	var text = "STAGE %d\nA/D 移動  Space ジャンプ  E 拾う/投げる\n" % stage_number

	if goal_message != "":
		text += goal_message + "\n"

	text += "所持: "
	var inv = inventories.get(multiplayer.get_unique_id(), {})

	for item_id in inv:
		var def = generator.ITEM_DEFS.get(item_id)
		var label_name = item_id

		if def != null:
			label_name = def.get("display_name")

		text += "%s x%d  " % [label_name, inv[item_id]]

	hud_label.text = text


func _process(_delta):
	var local_player = players.get_node_or_null(str(multiplayer.get_unique_id()))

	if local_player != null:
		camera.position = Vector2(local_player.position.x, 384.0)

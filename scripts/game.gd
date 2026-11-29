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


func _ready():
	player_spawner.add_spawnable_scene("res://scenes/player.tscn")
	throwable_spawner.spawn_function = Callable(self, "_spawn_throwable_custom")
	generator.spawn_throwable_cb = Callable(self, "_server_spawn_throwable")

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
	_receive_seed.rpc_id(sender, stage_seed)
	_spawn_player(sender)


@rpc("authority", "call_remote", "reliable")
func _receive_seed(new_seed):
	stage_seed = new_seed
	generator.generate(new_seed, false)


func _spawn_player(peer_id):
	if players.get_node_or_null(str(peer_id)) != null:
		return

	var player = PLAYER_SCENE.instantiate()
	player.name = str(peer_id)
	player.position = generator.start_position + Vector2(players.get_child_count() * 48.0, 0.0)
	players.add_child(player, true)


func _on_peer_disconnected(peer_id):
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
	var text = "A/D 移動  Space ジャンプ  E 拾う/投げる\n所持: "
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

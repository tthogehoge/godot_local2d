extends Control

const GAME_SCENE = "res://main.tscn"
const LOBBY_SCENE = "res://ui/lobby.tscn"

var switching = false

@onready var status_label = %StatusLabel


func _ready():
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		get_tree().change_scene_to_file.call_deferred(LOBBY_SCENE)
		return

	multiplayer.peer_connected.connect(_on_peer_connected)
	status_label.text = "参加を待っています...\n(ポート 7777)"


func _exit_tree():
	if multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.disconnect(_on_peer_connected)


func _on_peer_connected(_id):
	# 2人同時接続でシーンが二重に切り替わらないようにする
	if switching:
		return

	switching = true
	get_tree().change_scene_to_file.call_deferred(GAME_SCENE)

extends Control

@onready var search_button = %SearchButton
@onready var host_list = %HostList
@onready var ip_edit = %IpLineEdit
@onready var host_button = %HostButton
@onready var join_button = %JoinButton
@onready var status_label = %StatusLabel

const PORT = 7777
const MAX_PLAYERS = 4
const GAME_SCENE = "res://main.tscn"


func _ready():
	search_button.pressed.connect(_on_search_pressed)
	host_list.item_selected.connect(_on_host_selected)
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	Discovery.host_found.connect(_on_host_found)


func _exit_tree():
	if Discovery.host_found.is_connected(_on_host_found):
		Discovery.host_found.disconnect(_on_host_found)

	Discovery.stop_discovery()


func _on_search_pressed():
	host_list.clear()
	status_label.text = "LAN内のホストを検索中..."
	Discovery.start_search()


func _on_host_found(host_ip, game_name):
	host_list.add_item("%s - %s" % [game_name, host_ip])
	host_list.set_item_metadata(host_list.item_count - 1, host_ip)
	status_label.text = "ホストが見つかりました"


func _on_host_selected(index):
	ip_edit.text = str(host_list.get_item_metadata(index))


func _on_host_pressed():
	var peer = ENetMultiplayerPeer.new()
	var error = peer.create_server(PORT, MAX_PLAYERS)

	if error != OK:
		status_label.text = "ホスト開始に失敗しました (%d)" % error
		return

	multiplayer.multiplayer_peer = peer
	Discovery.start_hosting()
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_join_pressed():
	var ip = ip_edit.text.strip_edges()

	if ip.is_empty():
		status_label.text = "ホストを選択するかIPを入力してください"
		return

	var peer = ENetMultiplayerPeer.new()
	var error = peer.create_client(ip, PORT)

	if error != OK:
		status_label.text = "接続に失敗しました (%d)" % error
		return

	multiplayer.multiplayer_peer = peer
	Discovery.stop_discovery()
	get_tree().change_scene_to_file(GAME_SCENE)

extends Control

@onready var search_button = %SearchButton
@onready var host_list = %HostList
@onready var ip_edit = %IpLineEdit
@onready var host_button = %HostButton
@onready var host_play_button = %HostPlayButton
@onready var join_button = %JoinButton
@onready var status_label = %StatusLabel
@onready var char_buttons = [%Char1, %Char2, %Char3]

const SELECTED_COLOR = Color(1.0, 0.85, 0.2)
const DESELECTED_COLOR = Color(1, 1, 1, 0.35)

const PORT = 7777
const MAX_PLAYERS = 4
const GAME_SCENE = "res://main.tscn"
const WAITING_SCENE = "res://ui/waiting_host.tscn"
const RECENT_PATH = "user://recent_hosts.cfg"
const MAX_RECENT_HOSTS = 8
var IS_WEB := OS.has_feature("web")
var recent_hosts: Array = []


func _ready():
	if "--server" in OS.get_cmdline_user_args():
		call_deferred("_start_hosting", false, true)
		return

	search_button.pressed.connect(_on_search_pressed)
	host_list.item_selected.connect(_on_host_selected)
	host_button.pressed.connect(_on_host_pressed)
	host_play_button.pressed.connect(_on_host_play_pressed)
	join_button.pressed.connect(_on_join_pressed)
	Discovery.host_found.connect(_on_host_found)

	for i in range(char_buttons.size()):
		char_buttons[i].pressed.connect(_on_char_pressed.bind(i + 1))

	if IS_WEB:
		host_button.visible = false
		host_play_button.visible = false
		search_button.visible = false
		host_list.visible = false
		status_label.text = "ブラウザ版: PCでホストを開始して、IPを入力して参加してください"
	else:
		_load_recent_hosts()
		_show_recent_hosts()

	_refresh_char_buttons()


func _on_char_pressed(index):
	PlayerSettings.char_index = index
	_refresh_char_buttons()


func _refresh_char_buttons():
	for i in range(char_buttons.size()):
		char_buttons[i].modulate = SELECTED_COLOR if i + 1 == PlayerSettings.char_index else DESELECTED_COLOR


func _exit_tree():
	if Discovery.host_found.is_connected(_on_host_found):
		Discovery.host_found.disconnect(_on_host_found)

	Discovery.stop_discovery()


func _on_search_pressed():
	host_list.clear()
	_show_recent_hosts()
	status_label.text = "LAN内のホストを検索中..."
	Discovery.start_search()


func _on_host_found(host_ip, game_name):
	for i in range(host_list.item_count):
		if str(host_list.get_item_metadata(i)) == host_ip:
			return

	host_list.add_item("%s - %s" % [game_name, host_ip])
	host_list.set_item_metadata(host_list.item_count - 1, host_ip)
	status_label.text = "ホストが見つかりました"


func _load_recent_hosts():
	recent_hosts = []
	var cfg = ConfigFile.new()

	if cfg.load(RECENT_PATH) != OK:
		return

	var keys = cfg.get_section_keys("recent")

	if keys == null:
		return

	for ip in keys:
		recent_hosts.append({"ip": ip, "time": int(cfg.get_value("recent", ip, 0))})

	recent_hosts.sort_custom(func(a, b): return a["time"] > b["time"])


func _save_recent_hosts():
	var cfg = ConfigFile.new()

	for entry in recent_hosts:
		cfg.set_value("recent", entry["ip"], entry["time"])

	cfg.save(RECENT_PATH)


func _add_recent_host(ip):
	recent_hosts = recent_hosts.filter(func(entry): return entry["ip"] != ip)
	recent_hosts.push_front({"ip": ip, "time": int(Time.get_unix_time_from_system())})
	recent_hosts = recent_hosts.slice(0, MAX_RECENT_HOSTS)
	_save_recent_hosts()


func _show_recent_hosts():
	for entry in recent_hosts:
		var item_text = "履歴: %s  (%s)" % [entry["ip"], _recent_date_str(entry["time"])]
		host_list.add_item(item_text)
		host_list.set_item_metadata(host_list.item_count - 1, entry["ip"])


func _recent_date_str(unix_time):
	var offset = Time.get_time_zone_from_system()["bias"] * 60
	var d = Time.get_datetime_dict_from_unix_time(unix_time + offset)
	return "%02d/%02d %02d:%02d" % [d["month"], d["day"], d["hour"], d["minute"]]


func _on_host_selected(index):
	ip_edit.text = str(host_list.get_item_metadata(index))


func _on_host_pressed():
	_start_hosting(false)


func _on_host_play_pressed():
	_start_hosting(true)


func _start_hosting(host_plays, headless_server = false):
	var peer = WebSocketMultiplayerPeer.new()
	var error = peer.create_server(PORT)

	if error != OK:
		var message = "ホスト開始に失敗しました (%d)" % error
		status_label.text = message
		if headless_server:
			push_error(message)
			get_tree().quit(1)
		return

	multiplayer.multiplayer_peer = peer
	PlayerSettings.host_plays = host_plays
	Discovery.start_hosting()
	if headless_server:
		print("Dedicated host listening on port %d" % PORT)
	# ホストがプレイしない場合は待機シーンで待ち、接続時にステージへ遷移する
	var scene = GAME_SCENE if host_plays else WAITING_SCENE
	get_tree().change_scene_to_file(scene)


func _on_join_pressed():
	var ip = ip_edit.text.strip_edges()

	if ip.is_empty():
		status_label.text = "ホストを選択するかIPを入力してください"
		return

	var peer = WebSocketMultiplayerPeer.new()
	var url = "ws://%s:%d" % [ip, PORT]
	var error = peer.create_client(url)

	if error != OK:
		status_label.text = "接続に失敗しました (%d)" % error
		return

	multiplayer.multiplayer_peer = peer
	Discovery.stop_discovery()
	_add_recent_host(ip)
	get_tree().change_scene_to_file(GAME_SCENE)

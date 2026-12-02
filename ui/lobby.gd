extends Control

@onready var search_button = %SearchButton
@onready var host_list = %HostList
@onready var ip_edit = %IpLineEdit
@onready var host_button = %HostButton
@onready var host_play_button = %HostPlayButton
@onready var join_button = %JoinButton
@onready var status_label = %StatusLabel
@onready var char_buttons = [%Char1, %Char2, %Char3, %Char4, %Char5, %Char6, %Char7, %Char8, %Char9, %Char10]

const SELECTED_COLOR = Color(1.0, 0.85, 0.2)
const DESELECTED_COLOR = Color(1, 1, 1, 0.35)
const STICK_THRESHOLD = 0.5

const PORT = 7777
const MAX_PLAYERS = 4
const GAME_SCENE = "res://main.tscn"
const WAITING_SCENE = "res://ui/waiting_host.tscn"
const RECENT_PATH = "user://recent_hosts.cfg"
const MAX_RECENT_HOSTS = 8
var IS_WEB := OS.has_feature("web")
var recent_hosts: Array = []
var _stick_x_dir = 0
var _stick_y_dir = 0


func _ready():
	if "--server" in OS.get_cmdline_user_args():
		call_deferred("_start_hosting", false, true)
		return

	search_button.pressed.connect(_on_search_pressed)
	host_list.item_clicked.connect(_on_host_selected)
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

	for ctl in _focusable_controls():
		_apply_focus_style(ctl)

	get_viewport().gui_focus_changed.connect(_on_gui_focus_changed)

	var touch_controls = get_node_or_null("TouchControls")

	if touch_controls != null:
		touch_controls.menu_move.connect(_on_menu_move)
		touch_controls.menu_accept.connect(_on_menu_accept)

	char_buttons[0].grab_focus()


# コントローラー操作: 左スティック/十字キーでフォーカス移動、A/X で決定。
# ui_* 既定割り当てとの二重処理を防ぐためここで握りつぶす。
func _input(event):
	if event is InputEventJoypadButton:
		if not event.pressed:
			return

		if event.button_index == JOY_BUTTON_A or event.button_index == JOY_BUTTON_X:
			_on_menu_accept()
			_mark_input_handled()
		elif event.button_index in [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN]:
			_on_menu_move(1)
			_mark_input_handled()
		elif event.button_index in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP]:
			_on_menu_move(-1)
			_mark_input_handled()
	elif event is InputEventJoypadMotion:
		if event.axis != JOY_AXIS_LEFT_X and event.axis != JOY_AXIS_LEFT_Y:
			return

		var dir = 0

		if event.axis_value >= STICK_THRESHOLD:
			dir = 1
		elif event.axis_value <= -STICK_THRESHOLD:
			dir = -1

		if event.axis == JOY_AXIS_LEFT_X:
			if dir == _stick_x_dir:
				return

			_stick_x_dir = dir
		else:
			if dir == _stick_y_dir:
				return

			_stick_y_dir = dir

		if dir != 0:
			_on_menu_move(dir)
			_mark_input_handled()


# 決定でシーン遷移するとこのノードが既にツリー外になることがあるためガードする
func _mark_input_handled():
	if is_inside_tree():
		get_viewport().set_input_as_handled()


func _on_menu_move(direction):
	var focused = get_viewport().gui_get_focus_owner()

	if focused == null:
		char_buttons[0].grab_focus()
		return

	var next = focused.find_next_valid_focus() if direction > 0 else focused.find_prev_valid_focus()

	if next != null:
		next.grab_focus()


func _on_menu_accept():
	var focused = get_viewport().gui_get_focus_owner()

	if focused == null:
		return

	if focused is BaseButton:
		if not focused.disabled:
			focused.pressed.emit()
	elif focused == host_list and host_list.item_count > 0:
		var selected = host_list.get_selected_items()
		var index = selected[0] if selected.size() > 0 else 0
		host_list.select(index)
		_on_host_selected(index)


func _on_char_pressed(index):
	PlayerSettings.char_index = index
	_refresh_char_buttons()


func _refresh_char_buttons():
	_refresh_char_modulates()


func _refresh_char_modulates():
	var focused = get_viewport().gui_get_focus_owner()

	for i in range(char_buttons.size()):
		if char_buttons[i] == focused:
			# 選択中キャラと同じ色なので、フォーカス中は不透明にして見分ける
			char_buttons[i].modulate = SELECTED_COLOR if i + 1 == PlayerSettings.char_index else Color(1, 1, 1)
		else:
			char_buttons[i].modulate = SELECTED_COLOR if i + 1 == PlayerSettings.char_index else DESELECTED_COLOR


func _focusable_controls():
	return char_buttons + [search_button, host_list, ip_edit, host_button, host_play_button, join_button]


func _apply_focus_style(ctl):
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = SELECTED_COLOR
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(6)
	sb.set_expand_margin_all(2)
	ctl.add_theme_stylebox_override("focus", sb)


func _on_gui_focus_changed(_control):
	_refresh_char_modulates()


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
	# 検出ホストは履歴と区別できるよう緑色で先頭に置く
	# (履歴に同じIPがあればその項目を検出表示に差し替える)
	for i in range(host_list.item_count):
		if str(host_list.get_item_metadata(i)) == host_ip:
			host_list.set_item_text(i, "検出: %s (%s)" % [game_name, host_ip])
			host_list.set_item_custom_fg_color(i, Color(0.4, 1.0, 0.5))
			host_list.move_item(i, 0)
			host_list.set_item_metadata(0, host_ip)
			status_label.text = "ホストが見つかりました"
			return

	host_list.add_item("検出: %s (%s)" % [game_name, host_ip])
	host_list.move_item(host_list.item_count - 1, 0)
	host_list.set_item_metadata(0, host_ip)
	host_list.set_item_custom_fg_color(0, Color(0.4, 1.0, 0.5))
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
		# 履歴は検出ホストと区別できるよう薄い色にする
		host_list.set_item_custom_fg_color(host_list.item_count - 1, Color(1, 1, 1, 0.55))


func _recent_date_str(unix_time):
	var offset = Time.get_time_zone_from_system()["bias"] * 60
	var d = Time.get_datetime_dict_from_unix_time(unix_time + offset)
	return "%02d/%02d %02d:%02d" % [d["month"], d["day"], d["hour"], d["minute"]]


# item_clicked は (index, at_position, mouse_button_index) の3引数で発火する
func _on_host_selected(index, _at_position = null, _mouse_button = null):
	# 履歴・検索結果をタップしたらIPを設定してそのまま接続する
	var ip = str(host_list.get_item_metadata(index))
	ip_edit.text = ip
	_on_join_pressed()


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

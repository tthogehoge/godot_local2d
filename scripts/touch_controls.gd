extends CanvasLayer

# タッチ端末向け仮想操作: 左半分ドラッグで移動ジョイスティック、
# 右下のボタンでジャンプ/拾う・投げる。InputMap アクションを合成するので
# player.gd 側の入力コードはそのまま動く。
# menu_mode = true ではロビー向けに動作し、ジョイスティック左右で
# UI フォーカス移動、E ボタンで決定 (menu_move / menu_accept シグナル)。

signal menu_move(direction)
signal menu_accept

const BASE_RADIUS = 96.0
const KNOB_RADIUS = 44.0
const RADIUS = 110.0
const DEADZONE = 0.12

var _joy_touch_index = -1
var _base_pos = Vector2.ZERO
var _knob_offset = 0.0
var _left_active = false
var _right_active = false

var _visual: Control
var _jump_button: Button
var _interact_button: Button
var menu_mode = false


func _ready():
	layer = 20
	visible = DisplayServer.is_touchscreen_available() or "--touch" in OS.get_cmdline_user_args()
	_build_ui()


func _build_ui():
	if _visual != null:
		return

	var area = Control.new()
	area.name = "JoystickArea"
	area.set_anchors_preset(Control.PRESET_FULL_RECT)
	area.anchor_right = 0.5
	area.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(area)
	area.gui_input.connect(_handle_joystick_event)

	_visual = Control.new()
	_visual.name = "JoystickVisual"
	_visual.set_anchors_preset(Control.PRESET_FULL_RECT)
	_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_visual.draw.connect(_draw_joystick)
	add_child(_visual)

	_jump_button = _make_button("JUMP")
	_jump_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_jump_button.offset_left = -136.0
	_jump_button.offset_top = -160.0
	_jump_button.offset_right = -24.0
	_jump_button.offset_bottom = -32.0

	_interact_button = _make_button("E")
	_interact_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_interact_button.offset_left = -268.0
	_interact_button.offset_top = -160.0
	_interact_button.offset_right = -156.0
	_interact_button.offset_bottom = -32.0

	if menu_mode:
		# ロビーではボタン操作を阻害しないようタッチ判定を _input 側で行う
		area.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_jump_button.visible = false
		_interact_button.text = "決定"
		_interact_button.button_down.connect(func(): menu_accept.emit())
	else:
		_jump_button.button_down.connect(_send_action.bind(&"jump", true, 1.0))
		_jump_button.button_up.connect(_send_action.bind(&"jump", false, 1.0))
		_interact_button.button_down.connect(_send_action.bind(&"interact", true, 1.0))
		_interact_button.button_up.connect(_send_action.bind(&"interact", false, 1.0))


func _make_button(text):
	var button = Button.new()
	button.text = text
	var normal = StyleBoxFlat.new()
	normal.bg_color = Color(1.0, 1.0, 1.0, 0.13)
	normal.border_color = Color(1.0, 1.0, 1.0, 0.4)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(52)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", normal)

	var pressed = normal.duplicate()
	pressed.bg_color = Color(1.0, 1.0, 1.0, 0.3)
	button.add_theme_stylebox_override("pressed", pressed)

	button.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.85))
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_font_size_override("font_size", 28)
	add_child(button)
	return button


func _input(event):
	if not menu_mode:
		return

	# menu_mode では JoystickArea を素通しにするため、左半分のタッチをここで拾う
	if event is InputEventScreenTouch and event.pressed:
		if event.position.x >= get_viewport().get_visible_rect().size.x * 0.5:
			return

	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_handle_joystick_event(event)


func _handle_joystick_event(event):
	if event is InputEventScreenTouch:
		if event.pressed and _joy_touch_index == -1:
			_joy_touch_index = event.index
			_base_pos = event.position
			_knob_offset = 0.0
			_visual.visible = true
			_visual.queue_redraw()
		elif not event.pressed and event.index == _joy_touch_index:
			_joy_touch_index = -1
			_knob_offset = 0.0
			_visual.visible = false
			_apply_axis(0.0)
			_visual.queue_redraw()
	elif event is InputEventScreenDrag and event.index == _joy_touch_index:
		_knob_offset = clampf(event.position.x - _base_pos.x, -RADIUS, RADIUS)
		_apply_axis(_knob_offset / RADIUS)
		_visual.queue_redraw()


func _apply_axis(axis):
	var a = axis if absf(axis) >= DEADZONE else 0.0

	if menu_mode:
		if a < 0.0 and not _left_active:
			_left_active = true
			menu_move.emit(-1)
		elif a >= 0.0 and _left_active:
			_left_active = false

		if a > 0.0 and not _right_active:
			_right_active = true
			menu_move.emit(1)
		elif a <= 0.0 and _right_active:
			_right_active = false

		return

	if a < 0.0 and not _left_active:
		_left_active = true
		_send_action(&"move_left", true, -a)
	elif a >= 0.0 and _left_active:
		_left_active = false
		_send_action(&"move_left", false)

	if a > 0.0 and not _right_active:
		_right_active = true
		_send_action(&"move_right", true, a)
	elif a <= 0.0 and _right_active:
		_right_active = false
		_send_action(&"move_right", false)

	if _left_active:
		_send_action(&"move_left", true, -a)

	if _right_active:
		_send_action(&"move_right", true, a)


func _send_action(action, pressed, strength = 1.0):
	var event = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = strength
	Input.parse_input_event(event)


func _draw_joystick():
	if _joy_touch_index == -1:
		return

	_visual.draw_circle(_base_pos, BASE_RADIUS, Color(1.0, 1.0, 1.0, 0.08))
	_visual.draw_arc(_base_pos, BASE_RADIUS, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.4), 3.0)

	var knob = _base_pos + Vector2(_knob_offset, 0.0)
	_visual.draw_circle(knob, KNOB_RADIUS, Color(1.0, 1.0, 1.0, 0.22))
	_visual.draw_arc(knob, KNOB_RADIUS, 0.0, TAU, 32, Color(1.0, 1.0, 1.0, 0.5), 3.0)

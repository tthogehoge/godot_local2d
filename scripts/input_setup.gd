extends Node


func _ready():
	_add_action("move_left", [KEY_A, KEY_LEFT], [], [[JOY_AXIS_LEFT_X, -1.0]])
	_add_action("move_right", [KEY_D, KEY_RIGHT], [], [[JOY_AXIS_LEFT_X, 1.0]])
	_add_action("jump", [KEY_SPACE, KEY_W, KEY_UP], [JOY_BUTTON_A], [])
	_add_action("interact", [KEY_E], [JOY_BUTTON_X], [])


func _add_action(action, keys, buttons, axes):
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.5)

	for k in keys:
		var key_event = InputEventKey.new()
		key_event.physical_keycode = k
		InputMap.action_add_event(action, key_event)

	for b in buttons:
		var button_event = InputEventJoypadButton.new()
		button_event.button_index = b
		InputMap.action_add_event(action, button_event)

	for a in axes:
		var motion_event = InputEventJoypadMotion.new()
		motion_event.axis = a[0]
		motion_event.axis_value = a[1]
		InputMap.action_add_event(action, motion_event)

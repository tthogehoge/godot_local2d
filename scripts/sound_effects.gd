extends Node

const STREAMS = {
	&"pickup": preload("res://assets/audio/pickup.wav"),
	&"throw": preload("res://assets/audio/throw.wav"),
	&"food_follow": preload("res://assets/audio/food_follow.wav"),
	&"jump": preload("res://assets/audio/jump.wav"),
	&"explosion": preload("res://assets/audio/explosion.wav"),
	&"gate_progress": preload("res://assets/audio/gate_progress.wav"),
	&"gate_open": preload("res://assets/audio/gate_open.wav"),
	&"stage_clear": preload("res://assets/audio/stage_clear.wav"),
}


func play(sound_id: StringName, world_position: Vector2):
	if not STREAMS.has(sound_id):
		push_error("Unknown sound effect: %s" % sound_id)
		return

	var world = get_tree().current_scene

	if not world is Node2D:
		push_error("Sound effects require a 2D game scene")
		return

	var player = AudioStreamPlayer2D.new()
	player.stream = STREAMS[sound_id]
	player.max_distance = 2400.0
	world.add_child(player)
	player.global_position = world_position
	player.finished.connect(player.queue_free)
	player.play()

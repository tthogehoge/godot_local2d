extends AudioStreamPlayer


func _ready():
	var mp3: AudioStreamMP3 = preload("res://assets/audio/echoes_of_lumen/echoes_of_lumen-pixel-art-game-soundtrack-chiptune-588667.mp3")
	mp3.loop = true
	stream = mp3
	volume_db = -14.0
	process_mode = Node.PROCESS_MODE_ALWAYS
	play()


func _notification(what):
	if what == NOTIFICATION_EXIT_TREE:
		stop()

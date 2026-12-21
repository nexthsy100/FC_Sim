extends Node
class_name BallKickAudio

const SOUND_PATH := "res://Sound/Ball_Kick/Ball_Kick_01.mp3"

var _player: AudioStreamPlayer


func _ready() -> void:
	# Headless CI physics simulations do not render or output audio.
	# Avoid loading/creating MP3 playback instances in those runs; repeated
	# simulated kicks otherwise leave AudioStreamPlaybackMP3 references alive
	# until the audio server shuts down.
	if DisplayServer.get_name() == "headless":
		return

	_player = AudioStreamPlayer.new()
	_player.name = "BallKickPlayer"
	_player.bus = "SFX"
	if ResourceLoader.exists(SOUND_PATH):
		_player.stream = load(SOUND_PATH) as AudioStream
	else:
		push_warning("공 킥 효과음 파일을 찾을 수 없습니다: %s" % SOUND_PATH)
	add_child(_player)


func play_kick() -> void:
	if not is_instance_valid(_player) or _player.stream == null:
		return
	_player.stop()
	_player.play()


func cleanup() -> void:
	if not is_instance_valid(_player):
		return
	_player.stop()
	_player.stream = null
	_player.queue_free()
	_player = null

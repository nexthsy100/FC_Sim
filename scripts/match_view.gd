extends Control

const MATCH_DATA_PATH := "user://match_data_latest.json"

@onready var score_label: Label = $Margin/Content/Header/Score
@onready var time_label: Label = $Margin/Content/Controls/Time
@onready var play_button: Button = $Margin/Content/Controls/Play
@onready var timeline: HSlider = $Margin/Content/Timeline
@onready var speed_option: OptionButton = $Margin/Content/Controls/Speed
@onready var pitch_view: Control = $Margin/Content/PitchPanel/PitchView

var _frames: Array = []
var _playhead := 0.0
var _playing := false
var _speed := 1.0
var _sample_interval_ms := 5000.0
var _duration_ms := 0


func _ready() -> void:
	play_button.pressed.connect(_on_play_pressed)
	timeline.value_changed.connect(_on_timeline_changed)
	speed_option.item_selected.connect(_on_speed_selected)
	speed_option.add_item("1x")
	speed_option.set_item_metadata(0, 1.0)
	speed_option.add_item("4x")
	speed_option.set_item_metadata(1, 4.0)
	speed_option.add_item("8x")
	speed_option.set_item_metadata(2, 8.0)
	speed_option.add_item("16x")
	speed_option.set_item_metadata(3, 16.0)
	speed_option.select(0)
	_load_match_data()


func _process(delta: float) -> void:
	if not _playing or _frames.size() < 2:
		return
	_playhead += delta * 1000.0 * _speed / _sample_interval_ms
	if _playhead >= float(_frames.size() - 1):
		_playhead = float(_frames.size() - 1)
		_playing = false
		play_button.text = "재생"
	_update_playback_view()


func _load_match_data() -> void:
	if not FileAccess.file_exists(MATCH_DATA_PATH):
		_show_error("경기 데이터 파일을 찾을 수 없습니다. 메인 화면에서 먼저 데이터를 추출하세요.")
		return

	var file := FileAccess.open(MATCH_DATA_PATH, FileAccess.READ)
	if file == null:
		_show_error("경기 데이터 파일을 열 수 없습니다: %s" % error_string(FileAccess.get_open_error()))
		return

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary or str(parsed.get("status", "")) != "MATCH_DATA_OK":
		_show_error("경기 데이터 JSON 형식이 올바르지 않습니다.")
		return

	_frames = parsed.get("frames", [])
	if _frames.size() < 2:
		_show_error("재생할 위치 프레임이 부족합니다.")
		return

	_sample_interval_ms = float(parsed.get("sample_interval_ms", 5000))
	_duration_ms = int(parsed.get("duration_ms", 0))
	score_label.text = "FC_Sim Demo    %d - %d" % [
		int(parsed.get("home_score", 0)),
		int(parsed.get("away_score", 0))
	]
	timeline.min_value = 0
	timeline.max_value = _frames.size() - 1
	timeline.step = 0.01
	timeline.value = 0
	pitch_view.set_frames(\_frames, float(parsed.get("field_width", 840.0)), float(parsed.get("field_height", 545.0)))
	_update_playback_view()
	print("[FC_Sim][Playback] MATCH_DATA_LOADED schema=", parsed.get("schema_version", 1),
		" frames=", _frames.size(),
		" duration_ms=", _duration_ms,
		" sample_interval_ms=", _sample_interval_ms,
		" field=", parsed.get("field_width", 840), "x", parsed.get("field_height", 545))


func _update_playback_view() -> void:
	if _frames.is_empty():
		return
	var index_a := clampi(int(floor(_playhead)), 0, _frames.size() - 1)
	var index_b := mini(index_a + 1, _frames.size() - 1)
	var alpha := _playhead - float(index_a)
	pitch_view.set_playback_frame(index_a, index_b, alpha)
	var elapsed_ms := int(round(_playhead * _sample_interval_ms))
	time_label.text = "%02d:%02d / %02d:%02d" % [
		elapsed_ms / 60000,
		(elapsed_ms / 1000) % 60,
		_duration_ms / 60000,
		(_duration_ms / 1000) % 60
	]
	timeline.set_value_no_signal(_playhead)


func _on_play_pressed() -> void:
	if _frames.size() < 2:
		return
	if _playhead >= float(_frames.size() - 1):
		_playhead = 0.0
	_playing = not _playing
	play_button.text = "일시정지" if _playing else "재생"
	_update_playback_view()


func _on_timeline_changed(value: float) -> void:
	_playhead = clampf(value, 0.0, float(maxi(_frames.size() - 1, 0)))
	_update_playback_view()


func _on_speed_selected(index: int) -> void:
	_speed = float(speed_option.get_item_metadata(index))


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _show_error(message: String) -> void:
	score_label.text = "경기 데이터 로드 실패"
	time_label.text = message
	play_button.disabled = true
	timeline.editable = false
	push_error("[FC_Sim][Playback] " + message)

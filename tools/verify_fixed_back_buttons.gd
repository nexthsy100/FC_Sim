extends SceneTree

const SCREEN_SCENES := [
	"res://scenes/match_preparation.tscn",
	"res://scenes/schedule.tscn",
	"res://scenes/player_info.tscn",
	"res://scenes/training.tscn",
	"res://scenes/roster.tscn",
	"res://scenes/standings.tscn",
	"res://scenes/personal_records.tscn",
	"res://scenes/match_start.tscn"
]

var _errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for scene_path in SCREEN_SCENES:
		var packed := load(scene_path) as PackedScene
		_check(packed != null, "%s loads" % scene_path)
		if packed == null:
			continue
		var screen := packed.instantiate()
		var button := screen.get_node_or_null("FixedBackButton") as Button
		_check(button != null, "%s has FixedBackButton at root" % scene_path)
		if button != null:
			_check(button.text == "‹ 뒤로", "%s uses the shared back label" % scene_path)
			_check(is_equal_approx(button.offset_left, 16.0)
				and is_equal_approx(button.offset_top, 16.0)
				and is_equal_approx(button.offset_right, 128.0)
				and is_equal_approx(button.offset_bottom, 62.0),
				"%s uses match_preparation button placement" % scene_path)
			if scene_path == "res://scenes/match_start.tscn":
				_check(not bool(button.get("navigate_to_career_home")),
					"match screen delegates back navigation to live-match safety handler")
			var button_script := button.get_script() as Script
			_check(button_script != null
				and button_script.resource_path == "res://scripts/ui/fixed_back_button.gd",
				"%s uses the shared navigation script" % scene_path)
		screen.free()

	var script_text := FileAccess.get_file_as_string("res://scripts/ui/fixed_back_button.gd")
	_check(script_text.contains('change_scene_to_file("res://scenes/career_lobby.tscn")'),
		"shared back button returns to career home")

	if _errors.is_empty():
		print("FIXED_BACK_BUTTON_VERIFY_OK screens=", SCREEN_SCENES.size())
		quit(0)
	else:
		print("FIXED_BACK_BUTTON_VERIFY_FAILED count=", _errors.size())
		quit(1)

func _check(condition: bool, description: String) -> void:
	if condition:
		print("[FIXED_BACK_BUTTON_CHECK_OK] ", description)
	else:
		_errors.append(description)
		push_error("[FIXED_BACK_BUTTON_CHECK_FAIL] " + description)

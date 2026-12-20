extends SceneTree

const REQUIRED_ASSETS := [
	"res://assets/ui/GameStart/Gamestart_BG_01.png",
	"res://assets/ui/Sample/Sample_BG.png",
	"res://assets/ui/buttons/button_001.png",
	"res://assets/ui/buttons/button_primary.png",
	"res://assets/ui/buttons/button_default.png",
	"res://assets/ui/panels/panel_default.png",
	"res://assets/Image/Player/uniform_001.png",
	"res://assets/Image/Emblem/kleague_K00.png"
]
const REQUIRED_SCRIPTS := [
	"res://scripts/ui/fc_visual_theme.gd",
	"res://scripts/screens/game_start.gd",
	"res://scripts/screens/player_creation.gd",
	"res://scripts/screens/career_lobby.gd"
]
const REQUIRED_SCENES := [
	"res://scenes/game_start.tscn",
	"res://scenes/player_creation.tscn",
	"res://scenes/career_lobby.tscn"
]

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for path in REQUIRED_ASSETS:
		if not ResourceLoader.exists(path):
			push_error("FC_VISUAL_THEME_FAIL missing_asset=" + path)
			quit(1)
			return
	for path in REQUIRED_SCRIPTS:
		if load(path) == null:
			push_error("FC_VISUAL_THEME_FAIL script_load=" + path)
			quit(1)
			return
	for path in REQUIRED_SCENES:
		if load(path) == null:
			push_error("FC_VISUAL_THEME_FAIL scene_load=" + path)
			quit(1)
			return
	print("FC_VISUAL_THEME_VERIFY_OK assets=", REQUIRED_ASSETS.size(),
		" scripts=", REQUIRED_SCRIPTS.size(), " scenes=", REQUIRED_SCENES.size())
	quit(0)

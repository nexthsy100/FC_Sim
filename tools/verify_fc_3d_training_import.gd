extends SceneTree

const TRAINING_SCENES: Array[String] = [
	"res://scenes/training/finishing_training_3d.tscn",
	"res://scenes/training/free_kick_training_3d_v2.tscn",
	"res://scenes/training/long_shooting_training.tscn",
	"res://scenes/training/dribbling_training_3d.tscn",
	"res://scenes/training/crossing_training.tscn",
	"res://scenes/training3d/worlds/speed_training_3d.tscn",
	"res://scenes/training3d/worlds/strength_training.tscn"
]

const REQUIRED_FILES: Array[String] = [
	"res://scripts/training3d/BaseTraining25D.gd",
	"res://scripts/training3d/physics/BallSim25D.gd",
	"res://scripts/training3d/physics/KickInput25D.gd",
	"res://scripts/training3d/physics/SoccerBall25D.gd",
	"res://scripts/training3d/entities/Player25D.gd",
	"res://scripts/training3d/entities/Goalkeeper25D.gd",
	"res://data/training_positions.json",
	"res://data/free_kick_positions_v2.json"
]

func _initialize() -> void:
	call_deferred("_run_verification")

func _run_verification() -> void:
	print("[FC_3D_TRAINING_VERIFY] No match simulation.")
	var failures: Array[String] = []
	for path in REQUIRED_FILES:
		if not ResourceLoader.exists(path):
			failures.append("REQUIRED_FILE_MISSING: " + path)
		else:
			print("[REQUIRED_FILE_OK] ", path)
	for path in TRAINING_SCENES:
		var packed := ResourceLoader.load(path) as PackedScene
		if packed == null:
			failures.append("TRAINING_SCENE_LOAD_FAILED: " + path)
		else:
			print("[TRAINING_SCENE_LOAD_OK] ", path)
	if failures.is_empty():
		print("[FC_3D_TRAINING_IMPORT_VERIFY_OK] playable_scenes=", TRAINING_SCENES.size(),
			" volley_excluded=true match_simulation=false")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	print("[FC_3D_TRAINING_IMPORT_VERIFY_FAILED] failures=", failures.size())
	quit(1)

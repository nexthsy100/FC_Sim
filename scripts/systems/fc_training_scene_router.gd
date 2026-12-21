extends Node

func go(scene_path: String) -> void:
	if ResourceLoader.exists(scene_path):
		get_tree().change_scene_to_file(scene_path)
	else:
		push_error("[SceneRouter] Scene not found: " + scene_path)

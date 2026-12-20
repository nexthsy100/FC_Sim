extends Node

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	if not TestDatabase.loaded:
		push_error("CAREER_SCENES_SMOKE_FAIL database_not_loaded: " + TestDatabase.load_error)
		get_tree().quit(1)
		return
	var teams: Array = TestDatabase.get_teams()
	if teams.is_empty():
		push_error("CAREER_SCENES_SMOKE_FAIL no_teams")
		get_tree().quit(1)
		return
	var original_profile: Dictionary = CareerProfile.profile.duplicate(true)
	CareerProfile.profile = {
		"name": "화면검증 선수",
		"club_id": str(teams[0].get("club_id", "")),
		"position": "FW",
		"role": "스트라이커",
		"shirt_number": 99,
		"preferred_foot": "오른발",
		"created_season": 2027
	}
	var lobby_script := load("res://scripts/screens/career_lobby.gd") as GDScript
	if lobby_script == null or not lobby_script.can_instantiate():
		push_error("CAREER_SCENES_SMOKE_FAIL career_lobby_script_compile")
		CareerProfile.profile = original_profile
		get_tree().quit(1)
		return
	var scene_paths := [
		"res://scenes/game_start.tscn",
		"res://scenes/player_creation.tscn",
		"res://scenes/career_lobby.tscn"
	]
	for scene_path in scene_paths:
		var packed := load(scene_path) as PackedScene
		if packed == null:
			push_error("CAREER_SCENES_SMOKE_FAIL load=" + scene_path)
			CareerProfile.profile = original_profile
			get_tree().quit(1)
			return
		var instance := packed.instantiate()
		if instance == null:
			push_error("CAREER_SCENES_SMOKE_FAIL instantiate=" + scene_path)
			CareerProfile.profile = original_profile
			get_tree().quit(1)
			return
		get_tree().root.add_child(instance)
		await get_tree().process_frame
		instance.queue_free()
		await get_tree().process_frame
		print("[CareerSceneSmoke] SCENE_OK ", scene_path)
	CareerProfile.profile = original_profile
	print("[CareerSceneSmoke] CAREER_SCENES_SMOKE_OK scenes=3 teams=", teams.size())
	get_tree().quit(0)

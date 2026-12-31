extends SceneTree

const TARGET_SCRIPT := "res://scripts/screens/match_start.gd"

func _initialize() -> void:
	call_deferred("_verify_target_script")

func _verify_target_script() -> void:
	var resource: Resource = ResourceLoader.load(TARGET_SCRIPT, "GDScript")
	if resource == null:
		push_error("HALFTIME_TARGET_SCRIPT_LOAD_FAIL path=%s" % TARGET_SCRIPT)
		quit(1)
		return
	if not resource is GDScript:
		push_error("HALFTIME_TARGET_SCRIPT_LOAD_FAIL wrong_resource_type=%s" % resource.get_class())
		quit(1)
		return
	print("HALFTIME_TARGET_SCRIPT_LOAD_OK path=", TARGET_SCRIPT, " class=", resource.get_class())
	quit(0)

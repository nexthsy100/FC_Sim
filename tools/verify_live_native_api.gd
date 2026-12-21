extends SceneTree

const REQUIRED_METHODS := [
	"begin_live_fixture",
	"advance_live_fixture",
	"get_live_fixture_snapshot",
	"queue_live_player_action",
	"cancel_live_fixture",
	"finish_live_fixture"
]

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var extension_path := "res://fc_sim_native.gdextension"
	var native_path := "res://bin/windows/debug/fc_sim_native.dll"
	if not FileAccess.file_exists(extension_path):
		push_error("LIVE_NATIVE_API_FAIL extension_descriptor_missing=" + extension_path)
		quit(1)
		return
	if OS.get_name() == "Windows" and not FileAccess.file_exists(native_path):
		push_error("LIVE_NATIVE_API_FAIL native_library_missing=" + native_path)
		quit(1)
		return
	if not ClassDB.class_exists("OpenFootballRuntime"):
		push_error("LIVE_NATIVE_API_FAIL class_not_registered=OpenFootballRuntime")
		quit(1)
		return
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		push_error("LIVE_NATIVE_API_FAIL class_instantiation_failed=OpenFootballRuntime")
		quit(1)
		return
	var missing: Array[String] = []
	for method_name in REQUIRED_METHODS:
		if not runtime.has_method(method_name):
			missing.append(method_name)
	if not missing.is_empty():
		push_error("LIVE_NATIVE_API_FAIL missing_methods=" + ",".join(PackedStringArray(missing)))
		runtime.free()
		quit(1)
		return
	print("LIVE_NATIVE_API_OK class=OpenFootballRuntime methods=", ",".join(PackedStringArray(REQUIRED_METHODS)), " simulation_started=false")
	runtime.free()
	quit(0)

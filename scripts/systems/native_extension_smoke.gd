extends SceneTree

const EXPECTED_BUILD := "FC_SIM_SEASON1_NATIVE_20261229_EPL_2025_26_SHOT_CALIBRATION_01"

func _initialize() -> void:
	call_deferred("_run_probe")

func _run_probe() -> void:
	var load_status: int = GDExtensionManager.load_extension("res://dll/fc_sim_native.gdextension")
	if not ClassDB.class_exists("OpenFootballRuntime"):
		push_error("[FC_SIM_NATIVE_SMOKE] status=LOAD_FAILED load_status=%s" % str(load_status))
		quit(2)
		return

	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		push_error("[FC_SIM_NATIVE_SMOKE] status=INSTANTIATE_FAILED")
		quit(3)
		return

	var identity := str(runtime.call("get_build_identity"))
	var integration := str(runtime.call("integration_status"))
	if identity != EXPECTED_BUILD:
		push_error("[FC_SIM_NATIVE_SMOKE] status=WRONG_BUILD expected=%s actual=%s" % [EXPECTED_BUILD, identity])
		quit(4)
		return

	print("[FC_SIM_NATIVE_LOAD] status=LOADED build=", identity, " integration=", integration)
	print("[FC_SIM_NATIVE_SMOKE] PASS")
	quit(0)

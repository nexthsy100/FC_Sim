extends Node

func _ready() -> void:
    if not ClassDB.class_exists("OpenFootballRuntime"):
        push_error("[FC_SIM_NATIVE_LOAD] status=NOT_LOADED class=OpenFootballRuntime")
        return

    var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
    if runtime == null:
        push_error("[FC_SIM_NATIVE_LOAD] status=INSTANTIATE_FAILED class=OpenFootballRuntime")
        return

    var identity := str(runtime.call("get_build_identity"))
    var integration := str(runtime.call("integration_status"))
    print("[FC_SIM_NATIVE_LOAD] status=LOADED build=", identity, " integration=", integration)
    # RefCounted instances are released automatically when this local reference leaves scope.

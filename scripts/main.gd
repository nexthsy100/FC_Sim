extends Control

const EXTENSION_PATH := "res://fc_sim_native.gdextension"
const DEBUG_DLL_PATH := "res://bin/windows/debug/fc_sim_native.dll"
const RELEASE_DLL_PATH := "res://bin/windows/release/fc_sim_native.dll"

@onready var status_label: Label = $Margin/Content/StatusPanel/Status
@onready var info_label: RichTextLabel = $Margin/Content/Info


func _ready() -> void:
	print("[FC_Sim][Native] Diagnostic start")
	print("[FC_Sim][Native] Godot version: ", Engine.get_version_info())
	print("[FC_Sim][Native] Extension descriptor exists: ", FileAccess.file_exists(EXTENSION_PATH))
	print("[FC_Sim][Native] Debug DLL exists: ", FileAccess.file_exists(DEBUG_DLL_PATH))
	print("[FC_Sim][Native] Release DLL exists: ", FileAccess.file_exists(RELEASE_DLL_PATH))
	_load_native_engine()


func _load_native_engine() -> void:
	# Godot may load a project GDExtension before the main scene enters _ready().
	# Check registration first; calling load_extension() again can return
	# ERR_UNAVAILABLE even though the extension is already active.
	var class_registered := ClassDB.class_exists("OpenFootballRuntime")
	print("[FC_Sim][Native] OpenFootballRuntime registered before manual load: ", class_registered)

	if not class_registered:
		print("[FC_Sim][Native] Loading extension explicitly: ", EXTENSION_PATH)
		var result: int = GDExtensionManager.load_extension(EXTENSION_PATH)
		print("[FC_Sim][Native] load_extension result: ", result, " (", error_string(result), ")")
		class_registered = ClassDB.class_exists("OpenFootballRuntime")
		print("[FC_Sim][Native] OpenFootballRuntime registered after load attempt: ", class_registered)

		if not class_registered:
			status_label.text = "네이티브 엔진 준비 필요"
			info_label.text = "GDExtension에서 OpenFootballRuntime 클래스를 등록하지 못했습니다.\n로드 결과: %d (%s)\n\nLog/005.txt의 [FC_Sim][Native] 항목을 확인하세요." % [result, error_string(result)]
			push_error("[FC_Sim][Native] OpenFootballRuntime registration failed: %d (%s)" % [result, error_string(result)])
			return
	else:
		print("[FC_Sim][Native] Extension was already initialized before the main scene")

	print("[FC_Sim][Native] Creating OpenFootballRuntime instance")
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		status_label.text = "네이티브 런타임 생성 실패"
		info_label.text = "OpenFootballRuntime 객체 생성에 실패했습니다.\nLog/005.txt의 [FC_Sim][Native] 항목을 확인하세요."
		push_error("[FC_Sim][Native] Failed to instantiate OpenFootballRuntime")
		return

	print("[FC_Sim][Native] Runtime instance created: ", runtime.get_class())
	var has_status_method := runtime.has_method("integration_status")
	print("[FC_Sim][Native] integration_status method exists: ", has_status_method)
	if not has_status_method:
		status_label.text = "네이티브 상태 함수 없음"
		push_error("[FC_Sim][Native] integration_status method is missing")
		return

	var integration_status := str(runtime.call("integration_status"))
	print("[FC_Sim][Native] integration_status: ", integration_status)
	status_label.text = integration_status
	info_label.text = "Godot 내부에서 Rust GDExtension과 Open Football 코어 연결을 확인했습니다.\n\n실제 경기 월드 생성 및 시뮬레이션 API 연결은 다음 단계에서 진행합니다."
	print("[FC_Sim][Native] Diagnostic completed successfully")
	# OpenFootballRuntime inherits RefCounted. Godot releases it automatically.

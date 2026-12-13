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
	print("[FC_Sim][Native] Loading extension: ", EXTENSION_PATH)
	var result: int = GDExtensionManager.load_extension(EXTENSION_PATH)
	print("[FC_Sim][Native] load_extension result: ", result, " (", error_string(result), ")")

	if result != OK:
		status_label.text = "네이티브 엔진 준비 필요"
		info_label.text = "GDExtension 로드에 실패했습니다.\\n오류 코드: %d (%s)\\n\\nLog/003.txt의 [FC_Sim][Native] 항목을 확인하세요." % [result, error_string(result)]
		push_error("[FC_Sim][Native] Extension load failed: %d (%s)" % [result, error_string(result)])
		return

	print("[FC_Sim][Native] Extension load returned OK")
	var class_registered := ClassDB.class_exists("OpenFootballRuntime")
	print("[FC_Sim][Native] OpenFootballRuntime registered: ", class_registered)
	if not class_registered:
		status_label.text = "확장 로드 후 클래스 등록 실패"
		info_label.text = "확장 파일은 로드됐지만 OpenFootballRuntime 클래스가 등록되지 않았습니다.\\nLog/003.txt의 [FC_Sim][Native] 항목을 확인하세요."
		push_error("[FC_Sim][Native] OpenFootballRuntime class is not registered")
		return

	print("[FC_Sim][Native] Creating OpenFootballRuntime instance")
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		status_label.text = "네이티브 런타임 생성 실패"
		info_label.text = "OpenFootballRuntime 객체 생성에 실패했습니다.\\nLog/003.txt의 [FC_Sim][Native] 항목을 확인하세요."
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
	info_label.text = "Godot 내부에서 Rust GDExtension을 직접 불러왔습니다.\\n\\n현재는 네이티브 확장과 Open Football 코어 연결 확인 단계입니다. 실제 경기 월드 생성 및 시뮬레이션 API 연결은 다음 단계에서 진행합니다."
	print("[FC_Sim][Native] Diagnostic completed successfully")
	# OpenFootballRuntime inherits RefCounted. Godot releases it automatically
	# when this local reference leaves scope; do not call free().

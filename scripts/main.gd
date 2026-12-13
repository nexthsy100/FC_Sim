extends Control

const EXTENSION_PATH := "res://fc_sim_native.gdextension"

@onready var status_label: Label = $Margin/Content/StatusPanel/Status
@onready var info_label: RichTextLabel = $Margin/Content/Info


func _ready() -> void:
	_load_native_engine()


func _load_native_engine() -> void:
	var result := GDExtensionManager.load_extension(EXTENSION_PATH)
	if result != OK:
		status_label.text = "네이티브 엔진 준비 필요"
		info_label.text = "별도 서버는 사용하지 않습니다.\\n\\n먼저 Git submodule을 초기화한 뒤 native\\\\build_windows.bat을 실행해 Rust GDExtension을 빌드하세요.\\n\\n빌드가 완료되면 Godot을 다시 실행해 연결 상태를 확인합니다."
		return

	if not ClassDB.class_exists("OpenFootballRuntime"):
		status_label.text = "확장 로드 후 클래스 등록 실패"
		return

	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		status_label.text = "네이티브 런타임 생성 실패"
		return

	status_label.text = str(runtime.call("integration_status"))
	info_label.text = "Godot 내부에서 Rust 확장을 직접 불러오는 구조입니다.\\n\\n현재는 GDExtension 로드 확인 단계입니다. 다음 단계에서 Open Football의 월드 생성, 데이터 로딩, 경기 진행 API를 네이티브 메서드로 연결합니다."
	# OpenFootballRuntime inherits RefCounted. Do not call free(); Godot
	# releases it automatically when this local reference leaves scope.

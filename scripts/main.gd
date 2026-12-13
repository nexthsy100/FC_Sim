extends Control

const SERVER_URL := "http://127.0.0.1:18000/"
const SERVER_MANIFEST := "vendor/open-football/Cargo.toml"

@onready var status_label: Label = $Margin/Content/StatusPanel/Status
@onready var start_button: Button = $Margin/Content/Actions/StartServer
@onready var open_button: Button = $Margin/Content/Actions/OpenWeb
@onready var stop_button: Button = $Margin/Content/Actions/StopServer
@onready var http_request: HTTPRequest = $HttpRequest

var server_pid: int = -1
var server_check_pending := false


func _ready() -> void:
	start_button.pressed.connect(_on_start_server_pressed)
	open_button.pressed.connect(_on_open_web_pressed)
	stop_button.pressed.connect(_on_stop_server_pressed)
	http_request.request_completed.connect(_on_server_check_completed)
	stop_button.disabled = true
	_set_status("상태: 서버 실행 전")


func _on_start_server_pressed() -> void:
	if server_pid > 0:
		_set_status("상태: 서버 프로세스가 이미 실행 중입니다.")
		return

	var project_root := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var manifest_path := project_root.path_join(SERVER_MANIFEST)
	if not FileAccess.file_exists(manifest_path):
		_set_status("엔진 파일을 찾을 수 없습니다. 먼저 setup_submodule.bat을 실행하세요.")
		return

	var command := "cd /d \"%s\" && cargo run --release --manifest-path \"%s\"" % [
		project_root,
		manifest_path
	]
	server_pid = OS.create_process("cmd.exe", ["/c", command], false)
	if server_pid <= 0:
		_set_status("오류: Rust 서버 프로세스를 시작하지 못했습니다.")
		return

	start_button.disabled = true
	stop_button.disabled = false
	_set_status("상태: Rust 서버 시작 중... 잠시 후 연결을 확인합니다.")
	await get_tree().create_timer(3.0).timeout
	_check_server()


func _on_open_web_pressed() -> void:
	OS.shell_open(SERVER_URL)


func _on_stop_server_pressed() -> void:
	if server_pid > 0:
		OS.kill(server_pid)
		server_pid = -1
	start_button.disabled = false
	stop_button.disabled = true
	_set_status("상태: 서버 종료 요청을 보냈습니다.")


func _check_server() -> void:
	if server_check_pending:
		return
	server_check_pending = true
	var error := http_request.request(SERVER_URL)
	if error != OK:
		server_check_pending = false
		_set_status("상태: 서버 응답 확인 실패 (요청 오류 %s)" % error)


func _on_server_check_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	_body: PackedByteArray
) -> void:
	server_check_pending = false
	if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 500:
		_set_status("상태: 서버 연결 확인됨 (HTTP %s)" % response_code)
	else:
		_set_status("상태: 서버 실행 중이나 아직 API 응답이 없습니다. Cargo 출력 창을 확인하세요.")


func _set_status(message: String) -> void:
	status_label.text = message

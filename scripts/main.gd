extends Control

const SERVER_URL := "http://127.0.0.1:18000"
const DATE_API_URL := SERVER_URL + "/api/date"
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
	_set_status("상태: Rust 서버 시작 중... 최초 실행은 데이터 로딩에 시간이 걸릴 수 있습니다.")
	await get_tree().create_timer(5.0).timeout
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
	var error := http_request.request(DATE_API_URL)
	if error != OK:
		server_check_pending = false
		_set_status("상태: API 연결 확인 요청 실패 (오류 %s)" % error)


func _on_server_check_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	server_check_pending = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_set_status("상태: API 응답을 받지 못했습니다. Cargo 서버 출력과 포트 18000을 확인하세요.")
		return

	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not parsed is Dictionary:
		_set_status("상태: 서버는 응답했지만 /api/date JSON 형식이 예상과 다릅니다.")
		return

	var payload: Dictionary = parsed
	var iso_date := str(payload.get("iso", ""))
	if iso_date.is_empty():
		_set_status("상태: API 응답에 시뮬레이션 날짜가 없습니다.")
		return

	_set_status("연결 성공 • 시뮬레이션 날짜: %s" % iso_date)


func _set_status(message: String) -> void:
	status_label.text = message

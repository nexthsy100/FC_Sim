extends Node
class_name OpenFootballBridge

signal connection_checked(available: bool, detail: String)
signal world_date_received(date_text: String, time_text: String, iso_text: String)

@export var base_url: String = "http://127.0.0.1:18000"

var _request: HTTPRequest


func _ready() -> void:
	_request = HTTPRequest.new()
	add_child(_request)
	_request.request_completed.connect(_on_request_completed)


func check_connection() -> void:
	var error := _request.request(_api_url("/api/date"))
	if error != OK:
		connection_checked.emit(false, "HTTP 요청 생성 실패: %s" % error)


func _api_url(path: String) -> String:
	return base_url.trim_suffix("/") + path


func _on_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		connection_checked.emit(false, "API 응답 실패: HTTP %s (result %s)" % [response_code, result])
		return

	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not parsed is Dictionary:
		connection_checked.emit(false, "API 응답 JSON 형식이 올바르지 않습니다.")
		return

	var payload: Dictionary = parsed
	var date_text := str(payload.get("date", ""))
	var time_text := str(payload.get("time", ""))
	var iso_text := str(payload.get("iso", ""))
	if iso_text.is_empty():
		connection_checked.emit(false, "API 응답에 iso 날짜 필드가 없습니다.")
		return

	world_date_received.emit(date_text, time_text, iso_text)
	connection_checked.emit(true, "시뮬레이션 날짜: %s %s" % [date_text, time_text])

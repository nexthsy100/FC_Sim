extends Node
class_name OpenFootballBridge

signal connection_checked(available: bool, detail: String)

@export var base_url: String = "http://127.0.0.1:18000"

var _request: HTTPRequest


func _ready() -> void:
	_request = HTTPRequest.new()
	add_child(_request)
	_request.request_completed.connect(_on_request_completed)


func check_connection() -> void:
	var error := _request.request(base_url.rstrip("/") + "/")
	if error != OK:
		connection_checked.emit(false, "HTTP 요청 생성 실패: %s" % error)


func _on_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	_body: PackedByteArray
) -> void:
	var available := result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 500
	connection_checked.emit(available, "HTTP %s (result %s)" % [response_code, result])

extends Control

const EXTENSION_PATH := "res://fc_sim_native.gdextension"
const DEBUG_DLL_PATH := "res://bin/windows/debug/fc_sim_native.dll"
const RELEASE_DLL_PATH := "res://bin/windows/release/fc_sim_native.dll"

@onready var status_label: Label = $Margin/Content/StatusPanel/Status
@onready var info_label: RichTextLabel = $Margin/Content/Info
@onready var simulate_button: Button = $Margin/Content/SimulateButton
@onready var data_button: Button = $Margin/Content/DataButton
@onready var playback_button: Button = $Margin/Content/PlaybackButton

var _runtime: Object


func _ready() -> void:
	simulate_button.disabled = true
	data_button.disabled = true
	playback_button.disabled = true
	simulate_button.pressed.connect(_on_simulate_button_pressed)
	data_button.pressed.connect(_on_data_button_pressed)
	playback_button.pressed.connect(_on_playback_button_pressed)
	if not TestDatabase.loaded:
		status_label.text = "2027 K리그 DB 로드 실패"
		info_label.text = TestDatabase.load_error
		push_error("[FC_Sim][KLeagueDB] " + TestDatabase.load_error)
		return
	print("[FC_Sim][KLeagueDB] loaded teams=", TestDatabase.teams.size(),
		" players=", TestDatabase.players.size(),
		" K1=", TestDatabase.get_team_ids("K1").size(),
		" K2=", TestDatabase.get_team_ids("K2").size())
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
			info_label.text = "GDExtension에서 OpenFootballRuntime 클래스를 등록하지 못했습니다.\n로드 결과: %d (%s)\n\nLog/006.txt의 [FC_Sim][Native] 항목을 확인하세요." % [result, error_string(result)]
			push_error("[FC_Sim][Native] OpenFootballRuntime registration failed: %d (%s)" % [result, error_string(result)])
			return
	else:
		print("[FC_Sim][Native] Extension was already initialized before the main scene")

	print("[FC_Sim][Native] Creating OpenFootballRuntime instance")
	_runtime = ClassDB.instantiate("OpenFootballRuntime")
	if _runtime == null:
		status_label.text = "네이티브 런타임 생성 실패"
		info_label.text = "OpenFootballRuntime 객체 생성에 실패했습니다.\nLog/006.txt의 [FC_Sim][Native] 항목을 확인하세요."
		push_error("[FC_Sim][Native] Failed to instantiate OpenFootballRuntime")
		return

	print("[FC_Sim][Native] Runtime instance created: ", _runtime.get_class())
	if not FixtureMatchRunner.configure(_runtime):
		status_label.text = "시즌 경기 실행 연결 실패"
		info_label.text = "FixtureMatchRunner가 네이티브 경기 실행 함수를 찾지 못했습니다."
		return
	print("[FC_Sim][Fixture] FixtureMatchRunner configured")
	var has_status_method := _runtime.has_method("integration_status")
	print("[FC_Sim][Native] integration_status method exists: ", has_status_method)
	if not has_status_method:
		status_label.text = "네이티브 상태 함수 없음"
		push_error("[FC_Sim][Native] integration_status method is missing")
		return

	var integration_status := str(_runtime.call("integration_status"))
	print("[FC_Sim][Native] integration_status: ", integration_status)
	status_label.text = integration_status
	info_label.text = "Open Football 경기 엔진과 2027 K리그 FM27 선수 DB 연결이 준비됐습니다.\n\n기본 테스트 대진: 수원삼성블루윙즈 vs FC서울\n실제 선수 661명 + 파주 임시 슬롯 18명 / K리그 28개 구단 / 선수 능력치·나이·신장·포지션 적용"
	simulate_button.disabled = false
	data_button.disabled = false
	playback_button.disabled = not FileAccess.file_exists("user://match_data_latest.json")
	print("[FC_Sim][Native] Diagnostic completed successfully")


func _on_simulate_button_pressed() -> void:
	if _runtime == null:
		return

	simulate_button.disabled = true
	status_label.text = "실제 경기 시뮬레이션 실행 중..."
	info_label.text = "2027 K리그 선수 DB에서 양 팀 선수단을 구성하고 Open Football 엔진으로 경기를 진행하고 있습니다."
	await get_tree().process_frame

	var report := str(_runtime.call("simulate_demo_match"))
	print("[FC_Sim][Match] ", report)
	info_label.text = report
	if report.begins_with("MATCH_SIMULATION_OK"):
		status_label.text = "실제 경기 시뮬레이션 완료"
	else:
		status_label.text = "경기 시뮬레이션 실패 - 로그 확인"
	simulate_button.disabled = false


func _on_data_button_pressed() -> void:
	if _runtime == null:
		return

	simulate_button.disabled = true
	data_button.disabled = true
	status_label.text = "선수·공 위치 데이터 추출 중..."
	info_label.text = "FM27 실제 선수 능력치가 적용된 수원삼성블루윙즈와 FC서울의 선수·공 이동 데이터를 수집하고 있습니다."
	await get_tree().process_frame

	if not PlayerCareerState.loaded:
		status_label.text = "선수 컨디션 데이터 준비 실패"
		info_label.text = PlayerCareerState.load_error
		push_error("[FC_Sim][MatchData] PlayerCareerState is not ready")
		simulate_button.disabled = false
		data_button.disabled = false
		return

	if not _runtime.has_method("simulate_kleague_match_data"):
		status_label.text = "선수 상태 연동 함수 없음 - DLL 재빌드 필요"
		info_label.text = "새 Rust 네이티브 DLL이 반영되지 않았습니다."
		push_error("[FC_Sim][MatchData] simulate_kleague_match_data method is missing")
		simulate_button.disabled = false
		data_button.disabled = false
		return

	var player_state_payload := PlayerCareerState.get_native_state_payload(["SUWON_BLUEWINGS", "FC_SEOUL"])
	var payload := str(_runtime.call("simulate_kleague_match_data", "SUWON_BLUEWINGS", "FC_SEOUL", player_state_payload))
	var parsed: Variant = JSON.parse_string(payload)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "MATCH_DATA_OK":
		status_label.text = "위치 데이터 추출 실패"
		info_label.text = payload.left(1200)
		print("[FC_Sim][MatchData][ERROR] ", payload)
		simulate_button.disabled = false
		data_button.disabled = false
		return

	var output_path := "user://match_data_latest.json"
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		status_label.text = "위치 데이터 파일 저장 실패"
		info_label.text = "파일 저장 오류: %s" % error_string(FileAccess.get_open_error())
		simulate_button.disabled = false
		data_button.disabled = false
		return

	file.store_string(payload)
	file.close()
	var absolute_path := ProjectSettings.globalize_path(output_path)
	status_label.text = "선수·공 위치 데이터 추출 완료"
	info_label.text = "경기 결과: %d - %d\n경기 시간: %d ms\n프레임: %d\n선수 위치 샘플: %d\n공 위치 샘플: %d\n\nJSON 저장 위치:\n%s" % [
		int(parsed.get("home_score", 0)),
		int(parsed.get("away_score", 0)),
		int(parsed.get("duration_ms", 0)),
		int(parsed.get("frame_count", 0)),
		int(parsed.get("player_sample_count", 0)),
		int(parsed.get("ball_sample_count", 0)),
		absolute_path
	]
	print("[FC_Sim][MatchData] MATCH_DATA_OK")
	print("[FC_Sim][MatchData] frames=", parsed.get("frame_count", 0),
		" player_samples=", parsed.get("player_sample_count", 0),
		" ball_samples=", parsed.get("ball_sample_count", 0))
	print("[FC_Sim][MatchData] saved=", absolute_path)
	simulate_button.disabled = false
	data_button.disabled = false
	playback_button.disabled = false


func _on_playback_button_pressed() -> void:
	if not FileAccess.file_exists("user://match_data_latest.json"):
		status_label.text = "재생할 경기 데이터가 없습니다."
		info_label.text = "먼저 선수·공 위치 데이터 추출을 실행하세요."
		return
	get_tree().change_scene_to_file("res://scenes/match_view.tscn")

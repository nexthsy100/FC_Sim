extends Control
## Match kickoff screen driven by incremental Open Football snapshots.

const REQUIRED_LIVE_API := [
	"preview_fixture_lineup",
	"begin_live_fixture",
	"advance_live_fixture",
	"get_live_fixture_snapshot",
	"queue_live_player_action",
	"cancel_live_fixture",
	"finish_live_fixture",
	"advance_half_time_movement",
	"start_second_half"
]

const PITCH_TEXTURE := "res://assets/ui/GamePlay/Match_Pitch_Turf_Portrait.svg"
const HOME_PLAYER_ICON_TEXTURE := "res://assets/match/markers/home_player_icon.svg"
const AWAY_PLAYER_ICON_TEXTURE := "res://assets/match/markers/away_player_icon.svg"
const USER_PLAYER_ICON_TEXTURE := "res://assets/match/markers/user_player_icon.svg"
const BALL_TEXTURE := "res://assets/match/markers/ball.png"
const PRE_MATCH_MARKER_SCENE := preload("res://scenes/match_player_marker.tscn")
const LIVE_PLAYER_MARKER_SCENE := preload("res://scenes/match_live_player_marker.tscn")
const MARKER_LAYOUT = preload("res://scripts/systems/player_marker_layout.gd")
const GAME_SETTINGS_SCENE = preload("res://scenes/game_settings.tscn")

var _fixture: Dictionary = {}
var _fixture_id := ""
var _runtime: Object
var _started := false
var _half_time_waiting_ui := false
var _live_session_id := 0
var _live_accumulator := 0.0
var _live_markers: Dictionary = {}
var _player_shirt_numbers: Dictionary = {}
var _player_names: Dictionary = {}
var _player_team_ids: Dictionary = {}
var _commentary_team_names: Dictionary = {}
var _commentary_last_restart_origin := ""
var _commentary_last_ball_owner_team_id := 0
var _commentary_penalty_pending := false
var _commentary_restart_initialized := false
var _commentary_last_period := ""
var _commentary_half_time_reported := false
var _commentary_full_time_reported := false
var _motion_diag_last_wall_ms := 0
var _motion_diag_last_match_clock_ms := -1
var _motion_diag_last_player_position := Vector2.ZERO
var _motion_diag_last_ball_position := Vector2.ZERO
var _motion_diag_last_player_valid := false
var _motion_diag_last_ball_valid := false
var _motion_diag_advance_total_ms := 0.0
var _motion_diag_advance_max_ms := 0.0
var _motion_diag_advance_batches := 0
var _motion_diag_last_all_positions: Dictionary = {}
var _motion_diag_last_all_ball_position := Vector2.ZERO
var _motion_diag_last_all_ball_position_valid := false
var _motion_diag_last_all_positions_valid := false
var _motion_diag_full_freeze_since_ms := 0
var _motion_diag_full_freeze_logged := false
var _motion_diag_full_freeze_classification := ""
var _motion_diag_ball_stall_since_ms := 0
var _motion_diag_ball_stall_logged := false
var _motion_diag_user_stall_since_ms := 0
var _motion_diag_user_stall_logged := false
var _motion_diag_last_user_position := Vector2.ZERO
var _motion_diag_last_user_position_valid := false
const FULL_FREEZE_POSITION_EPSILON := 0.01
const FULL_FREEZE_LOG_AFTER_MS := 500
const BALL_STALL_LOG_AFTER_MS := 1000
const USER_STALL_LOG_AFTER_MS := 1000
# A long OS/window stall must not trigger an unbounded catch-up loop on the
# main thread. Simulation time is paused for the excess frame delta.
const MAX_SIMULATION_FRAME_DELTA := 0.25
const MAX_ADVANCE_BATCHES_PER_FRAME := 3
@onready var _start_button: Button = $SafeArea/Content/StartButton
@onready var _status_label: Label = $SafeArea/Content/Status
@onready var _pitch_stage: Control = $SafeArea/Content/PitchStage
@onready var _ball_marker: TextureRect = $SafeArea/Content/PitchStage/BallMarker
var _ball_shadow: Panel
@onready var _score_label: Label = $SafeArea/Content/MatchTitle/FixtureColumn/Score
@onready var _clock_label: Label = $SafeArea/Content/MatchTitle/FixtureColumn/Clock
@onready var _action_row: HBoxContainer = $SafeArea/Content/ActionRow
@onready var _event_scroll: ScrollContainer = $SafeArea/Content/Event/EventColumn/EventScroll
@onready var _event_list: VBoxContainer = $SafeArea/Content/Event/EventColumn/EventScroll/EventList
@onready var _error_label: Label = $ErrorMessage
var _action_buttons: Dictionary = {}
const MAX_VISIBLE_MATCH_EVENTS := 80
var _user_native_id := 0
var _pre_match_markers: Array[Control] = []


func _ready() -> void:
	$FixedBackButton.back_requested.connect(_go_back_to_career_home)
	_fixture_id = SeasonSchedule.get_selected_fixture_id()
	_fixture = SeasonSchedule.get_fixture(_fixture_id)
	if _fixture.is_empty() or not CareerProfile.has_profile():
		_show_error("경기 일정 또는 커리어 프로필을 찾을 수 없습니다.")
		return
	var profile := CareerProfile.get_profile()
	_user_native_id = int(profile.get("native_id", 0))
	var club_id := str(profile.get("club_id", ""))
	if club_id != str(_fixture.get("home_club_id", "")) and club_id != str(_fixture.get("away_club_id", "")):
		_show_error("현재 커리어 구단의 경기가 아닙니다.")
		return
	_configure_screen_data()
	var safe_verify := OS.get_environment("FC_SIM_SAFE_VERIFY") == "1"
	var match_screen_entry_verify := OS.get_environment("FC_SIM_MATCH_SCREEN_ENTRY_VERIFY") == "1"
	if safe_verify and not match_screen_entry_verify:
		# General safe-verification screens do not create a native runtime or
		# expose kickoff. The dedicated entry smoke test opts in to read-only
		# runtime setup and lineup preview, but never presses the start button.
		_start_button.disabled = true
		_start_button.text = "검증 모드 · 경기 시작 차단"
		_status_label.text = "테스트 경기 데이터 확인 완료 · 엔진 미실행"
		print("[MatchStart] SAFE_VERIFY_CONTEXT_READY fixture_id=", _fixture_id,
			" native_preview=false match_started=false match_ticks=0")
		return
	_configure_runtime()
	if FixtureMatchRunner.has_pending_live_recovery():
		var pending_recovery := FixtureMatchRunner.get_pending_live_recovery()
		if str(pending_recovery.get("fixture_id", "")) == _fixture_id:
			call_deferred("_restore_pending_live_match")
	if match_screen_entry_verify:
		print("[MatchStart] ENTRY_VERIFY_RUNTIME_CONFIGURED fixture_id=", _fixture_id,
			" live_session_created=false simulation_started=false")


func _restore_pending_live_match() -> void:
	var action := FixtureMatchRunner.consume_pending_recovery_action()
	if action.is_empty():
		action = "continue"
	_status_label.text = "저장된 경기 구성으로 새 경기를 준비하고 있습니다..."
	_start_button.disabled = true
	var restarted: Dictionary = FixtureMatchRunner.restore_pending_live_fixture()
	if not bool(restarted.get("success", false)):
		var reason := str(restarted.get("error", "unknown"))
		_status_label.text = "새 경기 시작 실패: " + reason + " · 저장된 경기 구성은 유지됩니다."
		push_error("[MatchStart] LIVE_RECOVERY_FRESH_RESTART_FAILED " + reason)
		call_deferred("_return_to_pending_recovery_prompt")
		return
	_live_session_id = int(restarted.get("session_id", 0))
	var snapshot: Dictionary = restarted.get("snapshot", {})
	if _live_session_id <= 0:
		_status_label.text = "새 경기 세션 ID가 올바르지 않습니다."
		push_error("[MatchStart] LIVE_RECOVERY_FRESH_SESSION_ID_INVALID")
		return
	if action == "forfeit":
		_status_label.text = "경기 포기 결과를 저장하고 있습니다..."
		var forfeited := FixtureMatchRunner.forfeit_live_fixture(_fixture_id, _live_session_id)
		if not bool(forfeited.get("success", false)):
			_status_label.text = "경기 포기 저장 실패: " + str(forfeited.get("error", "unknown"))
			push_error("[MatchStart] PENDING_RECOVERY_FORFEIT_FAILED " + str(forfeited.get("error", "unknown")))
			return
		_live_session_id = 0
		_started = false
		await _simulate_remaining_matchday_results()
		get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
		return
	_started = true
	_live_accumulator = 0.0
	_half_time_waiting_ui = false
	_start_button.disabled = true
	_start_button.text = "경기 진행 중..."
	_status_label.text = "새 시드로 경기를 처음부터 시작했습니다."
	_render_live_snapshot(snapshot)
	print("[MatchStart] LIVE_RECOVERY_FRESH_MATCH_STARTED fixture_id=", _fixture_id,
		" session_id=", _live_session_id, " seed=", str(snapshot.get("seed", "")),
		" match_clock_ms=", int(snapshot.get("match_clock_ms", 0)),
		" previous_player_actions_restored=false command_replay=false")

func _return_to_pending_recovery_prompt() -> void:
	await get_tree().create_timer(0.8).timeout
	get_tree().change_scene_to_file("res://scenes/game_start.tscn")


func _go_back_to_career_home() -> void:
	if _started and _live_session_id > 0:
		var choice := ConfirmationDialog.new()
		choice.title = "경기 종료"
		choice.dialog_text = "현재 경기를 어떻게 할까요?\n계속 진행하면 경기는 유지됩니다. 포기하면 상대팀 3:1 승리로 기록됩니다."
		choice.get_ok_button().text = "경기 포기하기"
		choice.get_cancel_button().text = "경기 계속 진행"
		choice.confirmed.connect(_on_forfeit_match_confirmed.bind(choice))
		choice.canceled.connect(func() -> void:
			print("[MatchStart] LIVE_MATCH_CONTINUE_SELECTED fixture_id=", _fixture_id,
				" session_id=", _live_session_id)
		)
		add_child(choice)
		choice.popup_centered(Vector2i(620, 260))
		return
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")


func _on_forfeit_match_confirmed(choice: ConfirmationDialog) -> void:
	if is_instance_valid(choice):
		choice.queue_free()
	if _live_session_id <= 0:
		return
	var result := FixtureMatchRunner.forfeit_live_fixture(_fixture_id, _live_session_id)
	if not bool(result.get("success", false)):
		_status_label.text = "경기 포기 결과 저장 실패: " + str(result.get("error", "unknown"))
		push_error("[MatchStart] LIVE_MATCH_FORFEIT_FAILED " + str(result.get("error", "unknown")))
		return
	print("[MatchStart] LIVE_MATCH_FORFEIT_RECORDED fixture_id=", _fixture_id,
		" result=3-1 opponent_win=true")
	_live_session_id = 0
	_started = false
	await _simulate_remaining_matchday_results()
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

func _simulate_remaining_matchday_results() -> Dictionary:
	_status_label.text = "내 경기 결과 저장 완료 · 같은 날짜 다른 구단 경기 계산 중..."
	_start_button.text = "다른 경기 진행 중..."
	_start_button.disabled = true
	await get_tree().process_frame
	var result: Dictionary = await FixtureMatchRunner.complete_career_matchday(
		_fixture_id, Callable(self, "_on_matchday_simulation_progress"))
	if bool(result.get("success", false)):
		print("[MatchStart] POST_MATCHDAY_SIMULATION_COMPLETE fixture_id=", _fixture_id,
			" date=", result.get("target_date", ""),
			" next_date=", result.get("next_date", ""),
			" simulated=", int(result.get("processed", 0)),
			" skipped=", int(result.get("skipped", 0)),
			" all_leagues=true saves_verified=true")
		_status_label.text = "경기 종료 · 당일 다른 구단 %d경기 완료 · 다음 날짜 %s" % [
			int(result.get("processed", 0)), str(result.get("next_date", ""))]
	else:
		_status_label.text = "내 경기 결과는 저장됨 · 당일 경기 처리 실패: " + str(result.get("error", "unknown"))
		push_error("[MatchStart] POST_MATCHDAY_SIMULATION_FAILED " + str(result))
	return result


func _on_matchday_simulation_progress(completed: float, total: int, fixture_label: String) -> void:
	_status_label.text = "다른 구단 경기 진행률 %.1f / %d\n%s" % [
		completed, maxi(1, total), fixture_label]


func _on_settings_pressed() -> void:
	var popup := GAME_SETTINGS_SCENE.instantiate() as PopupPanel
	if popup == null:
		push_error("[MatchStart] GAME_SETTINGS_POPUP_INSTANTIATE_FAILED")
		return
	popup.set("balance_editable", false)
	add_child(popup)
	popup.popup_centered(Vector2i(920, 1600))
	print("[MatchStart] SHARED_SETTINGS_POPUP_OPEN balance_editable=false lock_message=true")


func _configure_screen_data() -> void:
	var home_id := str(_fixture.get("home_club_id", ""))
	var away_id := str(_fixture.get("away_club_id", ""))
	var home := TestDatabase.get_team(home_id)
	var away := TestDatabase.get_team(away_id)
	$SafeArea/Content/MatchTitle/FixtureColumn/Matchup.text = "%s  vs  %s" % [str(home.get("name", home_id)), str(away.get("name", away_id))]
	_action_buttons = {
		"pass": $SafeArea/Content/ActionRow/PassButton,
		"shoot": $SafeArea/Content/ActionRow/ShootButton,
		"dribble": $SafeArea/Content/ActionRow/DribbleButton
	}
	_ball_marker.visible = false
	_ball_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ball_marker.z_index = 10
	_ball_marker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ball_marker.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ball_marker.texture = load(BALL_TEXTURE) as Texture2D
	if _ball_marker.texture == null:
		push_warning("[MatchStart] BALL_TEXTURE_MISSING path=" + BALL_TEXTURE)
	_ball_shadow = Panel.new()
	_ball_shadow.name = "BallShadow"
	_ball_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ball_shadow.z_index = 9
	_ball_shadow.visible = false
	_pitch_stage.add_child(_ball_shadow)
	var shadow_style := StyleBoxFlat.new()
	shadow_style.bg_color = Color(0.015, 0.025, 0.018, 0.30)
	shadow_style.set_corner_radius_all(100)
	_ball_shadow.add_theme_stylebox_override("panel", shadow_style)

func _on_pass_pressed() -> void:
	_on_user_action_pressed("pass")

func _on_shoot_pressed() -> void:
	_on_user_action_pressed("shoot")

func _on_dribble_pressed() -> void:
	_on_user_action_pressed("dribble")


func _cache_preview_shirt_numbers(preview: Dictionary) -> void:
	_commentary_last_ball_owner_team_id = 0
	_commentary_penalty_pending = false
	_player_shirt_numbers.clear()
	_player_names.clear()
	_player_team_ids.clear()
	_commentary_team_names.clear()
	_commentary_team_names[1] = str(TestDatabase.get_team(str(_fixture.get("home_club_id", ""))).get("name", "홈팀"))
	_commentary_team_names[2] = str(TestDatabase.get_team(str(_fixture.get("away_club_id", ""))).get("name", "원정팀"))
	for team_key in ["home", "away"]:
		var team: Variant = preview.get(team_key, {})
		if not team is Dictionary:
			continue
		# Include substitutes too, so later substitutions and their passes can
		# still be narrated with real player names.
		var team_id := 1 if team_key == "home" else 2
		for roster_key in ["starters", "substitutes"]:
			var roster: Variant = team.get(roster_key, [])
			if not roster is Array:
				continue
			for player in roster:
				if not player is Dictionary:
					continue
				var player_id := int(player.get("native_id", 0))
				var shirt_number := int(player.get("shirt_number", 0))
				var player_name := str(player.get("name", "")).strip_edges()
				if player_id > 0:
					_player_team_ids[player_id] = team_id
					if shirt_number > 0:
						_player_shirt_numbers[player_id] = shirt_number
					if not player_name.is_empty():
						_player_names[player_id] = player_name
	var starter_count := 0
	var substitute_count := 0
	for team_key in ["home", "away"]:
		var team_for_count: Variant = preview.get(team_key, {})
		if team_for_count is Dictionary:
			var starters_for_count: Variant = team_for_count.get("starters", [])
			var substitutes_for_count: Variant = team_for_count.get("substitutes", [])
			if starters_for_count is Array:
				starter_count += starters_for_count.size()
			if substitutes_for_count is Array:
				substitute_count += substitutes_for_count.size()
	print("[MatchStart] LIVE_PLAYER_METADATA_CACHED shirt_numbers=", _player_shirt_numbers.size(),
		" names=", _player_names.size(), " starters=", starter_count,
		" substitutes=", substitute_count, " expected_roster=", starter_count + substitute_count)


func _render_pre_match_lineup(preview: Dictionary, career_team_id: int) -> void:
	var team: Variant = preview.get("home", {}) if career_team_id == 1 else preview.get("away", {})
	var starters: Variant = team.get("starters", []) if team is Dictionary else []
	if not starters is Array or starters.size() != 11:
		_status_label.text = "Open Football 선발 11명을 표시할 수 없습니다."
		_start_button.disabled = true
		return
	var slot_positions := {
		"Goalkeeper": Vector2(0.50, 0.91),
		"Sweeper": Vector2(0.50, 0.79),
		"DefenderLeft": Vector2(0.16, 0.78),
		"DefenderCenterLeft": Vector2(0.37, 0.79),
		"DefenderCenter": Vector2(0.50, 0.79),
		"DefenderCenterRight": Vector2(0.63, 0.79),
		"DefenderRight": Vector2(0.84, 0.78),
		"WingbackLeft": Vector2(0.12, 0.64),
		"WingbackRight": Vector2(0.88, 0.64),
		"DefensiveMidfielder": Vector2(0.50, 0.64),
		"MidfielderLeft": Vector2(0.15, 0.52),
		"MidfielderCenterLeft": Vector2(0.37, 0.53),
		"MidfielderCenter": Vector2(0.50, 0.53),
		"MidfielderCenterRight": Vector2(0.63, 0.53),
		"MidfielderRight": Vector2(0.85, 0.52),
		"AttackingMidfielderLeft": Vector2(0.20, 0.35),
		"AttackingMidfielderCenter": Vector2(0.50, 0.35),
		"AttackingMidfielderRight": Vector2(0.80, 0.35),
		"Striker": Vector2(0.50, 0.17),
		"ForwardLeft": Vector2(0.25, 0.18),
		"ForwardCenter": Vector2(0.50, 0.17),
		"ForwardRight": Vector2(0.75, 0.18)
	}
	for starter in starters:
		if not starter is Dictionary:
			continue
		var slot := str(starter.get("position_slot", ""))
		if not slot_positions.has(slot):
			continue
		var marker := PRE_MATCH_MARKER_SCENE.instantiate() as MatchPlayerMarker
		if marker == null:
			continue
		_pitch_stage.add_child(marker)
		marker.configure(starter, slot_positions[slot])
		marker.set_meta("pitch_normalized_position", slot_positions[slot])
		_pre_match_markers.append(marker)
	_pitch_stage.resized.connect(_position_pre_match_markers)
	call_deferred("_position_pre_match_markers")
	print("[MatchStart] PRE_MATCH_LINEUP_RENDERED formation=", str(team.get("formation", "")),
		" starters=", _pre_match_markers.size(), " simulation_started=false")


func _position_pre_match_markers() -> void:
	if _pitch_stage == null or _pre_match_markers.is_empty():
		return
	var texture := load(PITCH_TEXTURE) as Texture2D
	var fitted_rect := _fitted_pitch_rect(_pitch_stage, texture)
	MARKER_LAYOUT.apply(_pre_match_markers, fitted_rect)



func _render_live_snapshot(snapshot: Dictionary) -> void:
	_append_live_events(snapshot)
	if _pitch_stage == null:
		return
	var field_width := maxf(float(snapshot.get("field_width", 840.0)), 1.0)
	var field_height := maxf(float(snapshot.get("field_height", 545.0)), 1.0)
	var stage_size := _pitch_stage.size
	if stage_size.x <= 0.0 or stage_size.y <= 0.0:
		return
	var pitch_texture := load(PITCH_TEXTURE) as Texture2D
	var fitted_rect := _fitted_pitch_rect(_pitch_stage, pitch_texture)
	var career := CareerProfile.get_profile()
	var user_native_id := int(career.get("native_id", 0))
	var seen: Dictionary = {}
	var players: Variant = snapshot.get("players", [])
	if players is Array:
		for player in players:
			if not player is Dictionary:
				continue
			var player_id := int(player.get("player_id", 0))
			if player_id <= 0:
				continue
			seen[player_id] = true
			var marker: TextureRect = _live_markers.get(player_id) as TextureRect
			if marker == null:
				marker = LIVE_PLAYER_MARKER_SCENE.instantiate() as TextureRect
				if marker == null:
					continue
				marker.name = "LivePlayer_%d" % player_id
				_pitch_stage.add_child(marker)
				_live_markers[player_id] = marker
			var team_id := int(player.get("team_id", 0))
			var is_user := player_id == user_native_id
			# Player markers use replaceable image assets instead of code-drawn glyphs.
			var icon_path := USER_PLAYER_ICON_TEXTURE if is_user else (HOME_PLAYER_ICON_TEXTURE if team_id == 1 else AWAY_PLAYER_ICON_TEXTURE)
			if ResourceLoader.exists(icon_path):
				marker.texture = load(icon_path) as Texture2D
			else:
				marker.texture = null
				push_warning("[MatchStart] PLAYER_MARKER_TEXTURE_MISSING path=" + icon_path)
			var jersey_label := marker.get_node_or_null("JerseyNumber") as Label
			if jersey_label != null:
				var shirt_number := int(_player_shirt_numbers.get(player_id, 0))
				jersey_label.text = str(shirt_number) if shirt_number > 0 else ""
				jersey_label.visible = shirt_number > 0
			marker.tooltip_text = "내 선수" if is_user else ("홈팀" if team_id == 1 else "원정팀")
			marker.visible = bool(player.get("on_pitch", false))
			# Native coordinates are 840 (pitch length) x 545 (pitch width);
			# the portrait pitch artwork displays length vertically.
			var px := clampf(float(player.get("y", 0.0)) / field_height, 0.0, 1.0) * fitted_rect.size.x
			var py := clampf(float(player.get("x", 0.0)) / field_width, 0.0, 1.0) * fitted_rect.size.y
			marker.position = fitted_rect.position + Vector2(px - 26.0, py - 26.0)
	for marker_id in _live_markers.keys():
		if not seen.has(marker_id):
			(_live_markers[marker_id] as Control).visible = false
	var ball: Variant = snapshot.get("ball", {})
	if ball is Dictionary:
		# Open Football supplies the physical ball height in snapshot.ball.z.
		# Keep the ground projection fixed for the shadow; only the rendered
		# ball is lifted and scaled. This is presentation-only and does not
		# alter native positions, trajectories, or player interaction.
		var bx := clampf(float(ball.get("y", 0.0)) / field_height, 0.0, 1.0) * fitted_rect.size.x
		var by := clampf(float(ball.get("x", 0.0)) / field_width, 0.0, 1.0) * fitted_rect.size.y
		var ground_pos := fitted_rect.position + Vector2(bx, by)
		var height := maxf(float(ball.get("z", 0.0)), 0.0)
		var height_ratio := clampf(height / 20.0, 0.0, 1.0)
		var ball_diameter := lerpf(13.5, 39.5, height_ratio)
		var lift_pixels := clampf(height * 0.35, 0.0, 42.0)
		var shadow_width := lerpf(14.0, 22.0, height_ratio)
		var shadow_height := lerpf(7.0, 5.0, height_ratio)
		_ball_shadow.position = ground_pos - Vector2(shadow_width * 0.5, shadow_height * 0.5)
		_ball_shadow.size = Vector2(shadow_width, shadow_height)
		_ball_shadow.visible = true
		var shadow_style := _ball_shadow.get_theme_stylebox("panel") as StyleBoxFlat
		if shadow_style != null:
			shadow_style.bg_color = Color(0.015, 0.025, 0.018, lerpf(0.30, 0.12, height_ratio))
		_ball_marker.size = Vector2(ball_diameter, ball_diameter)
		_ball_marker.position = ground_pos + Vector2(-ball_diameter * 0.5, -ball_diameter * 0.5 - lift_pixels)
		_ball_marker.visible = true
	else:
		_ball_marker.visible = false
		_ball_shadow.visible = false
	_score_label.text = "%d  -  %d" % [int(snapshot.get("home_score", 0)), int(snapshot.get("away_score", 0))]
	var elapsed_seconds := maxi(0, int(int(snapshot.get("match_clock_ms", 0)) / 1000))
	var minutes := int(elapsed_seconds / 60)
	var seconds := elapsed_seconds % 60
	_clock_label.text = "%s  ·  %02d:%02d" % [str(snapshot.get("period", "경기")), minutes, seconds]
	for pre_marker in _pre_match_markers:
		pre_marker.visible = false
	_update_action_controls(snapshot)


func _append_live_events(snapshot: Dictionary) -> void:
	# Preserve the last controlled team before an out-of-play event clears the
	# ball owner. The restart award can then be narrated from the actual last
	# touch instead of relying on owner_id while the ball is dead.
	var ball: Variant = snapshot.get("ball", {})
	if ball is Dictionary:
		var owner_id := int(str(ball.get("owner_id", 0)))
		var owner_team_id := int(_player_team_ids.get(owner_id, 0))
		if owner_team_id > 0:
			_commentary_last_ball_owner_team_id = owner_team_id
	# A penalty restart must arm its outcome tracker before processing events
	# from the same snapshot. Other restarts stay after the event feed so that
	# PutOut is narrated before the resulting goal kick / corner.
	var restart_origin := str(snapshot.get("restart_origin", "")).strip_edges()
	var normalized_restart := restart_origin.to_lower().replace("_", "").replace(" ", "")
	if not _commentary_restart_initialized and normalized_restart.contains("penalty"):
		_commentary_penalty_pending = true
		_append_restart_commentary(snapshot)
	elif restart_origin != _commentary_last_restart_origin and normalized_restart.contains("penalty"):
		_append_restart_commentary(snapshot)
	var raw_events: Variant = snapshot.get("events", [])
	if raw_events is Array:
		for event in raw_events:
			if not event is Dictionary:
				continue
			var timestamp_ms := maxi(0, int(event.get("timestamp", 0)))
			var category := str(event.get("category", "event"))
			var raw_description := str(event.get("description", "")).strip_edges()
			if raw_description.is_empty():
				continue
			var event_name := _match_event_name(raw_description)
			if event_name == "PutOut" and _commentary_penalty_pending:
				_commentary_penalty_pending = false
				_append_commentary_row(
					timestamp_ms,
					"아쉽습니다. 안 들어갔습니다.",
					{"featured": true, "kind": "goal", "title": "PENALTY"}
				)
			var readable_description := _translate_match_event(category, raw_description)
			# Ordinary passes, possession changes and engine state updates are
			# deliberately omitted; the engine event cursor preserves chronology.
			if readable_description.is_empty():
				continue
			_append_commentary_row(
				timestamp_ms,
				readable_description,
				_match_event_presentation(event_name, category)
			)
	_append_restart_commentary(snapshot)
	_append_match_phase_commentary(snapshot)

func _append_restart_commentary(snapshot: Dictionary) -> void:
	# Restart origin changes only when play enters a new dead-ball restart.
	var origin := str(snapshot.get("restart_origin", "")).strip_edges()
	var normalized := origin.to_lower().replace("_", "").replace(" ", "")
	if not _commentary_restart_initialized:
		_commentary_last_restart_origin = origin
		_commentary_restart_initialized = true
		if not normalized.contains("penalty"):
			return
		_commentary_penalty_pending = true
		var initial_penalty_message := _restart_team_message(snapshot, "페널티킥")
		_append_commentary_row(
			maxi(0, int(snapshot.get("match_clock_ms", 0))),
			initial_penalty_message,
			{"featured": true, "kind": "goal", "title": "PENALTY"}
		)
		return
	if origin == _commentary_last_restart_origin:
		return
	_commentary_last_restart_origin = origin
	var message := ""
	if normalized.contains("throwin"):
		message = _restart_team_message(snapshot, "쓰로인")
	elif normalized.contains("corner"):
		message = _restart_team_message(snapshot, "코너킥")
	elif normalized.contains("goalkick"):
		if _commentary_penalty_pending:
			_commentary_penalty_pending = false
			_append_commentary_row(
				maxi(0, int(snapshot.get("match_clock_ms", 0))),
				"아쉽습니다. 안 들어갔습니다.",
				{"featured": true, "kind": "goal", "title": "PENALTY"}
			)
		message = _restart_team_message(snapshot, "골킥")
	elif normalized.contains("freekick"):
		message = _restart_team_message(snapshot, "프리킥")
	elif normalized.contains("penalty"):
		_commentary_penalty_pending = true
		message = _restart_team_message(snapshot, "페널티킥")
	if not message.is_empty():
		var is_penalty := normalized.contains("penalty")
		_append_commentary_row(
			maxi(0, int(snapshot.get("match_clock_ms", 0))),
			message,
			{"featured": is_penalty, "kind": "goal", "title": "PENALTY" if is_penalty else ""}
		)


func _restart_team_message(snapshot: Dictionary, restart_name: String) -> String:
	var ball: Variant = snapshot.get("ball", {})
	var taker_id := 0
	if ball is Dictionary:
		taker_id = int(str(ball.get("owner_id", 0)))
	var team_id := int(_player_team_ids.get(taker_id, 0))
	if team_id <= 0 and _commentary_last_ball_owner_team_id > 0:
		# A throw-in or corner is awarded against the last-touching team;
		# a goal kick is awarded to that team. This fallback is only used
		# while the dead ball has no current owner/taker in the snapshot.
		team_id = _commentary_last_ball_owner_team_id
		if restart_name == "쓰로인" or restart_name == "코너킥":
			team_id = 2 if team_id == 1 else 1
	var team_name := str(_commentary_team_names.get(team_id, ""))
	if restart_name == "골킥":
		return "골킥입니다."
	if restart_name == "페널티킥":
		return "페널티킥을 찹니다."
	if not team_name.is_empty():
		if restart_name == "쓰로인":
			return "%s 볼입니다. 쓰로인 합니다." % team_name
		return "%s %s 합니다." % [team_name, restart_name]
	return "%s입니다." % restart_name

func _commentary_player_name(player_id: int) -> String:
	if player_id <= 0:
		return ""
	var player_name := str(_player_names.get(player_id, "")).strip_edges()
	if player_name.is_empty():
		return ""
	var shirt_number := int(_player_shirt_numbers.get(player_id, 0))
	return "%s(%d번)" % [player_name, shirt_number] if shirt_number > 0 else player_name


func _append_match_phase_commentary(snapshot: Dictionary) -> void:
	var period := str(snapshot.get("period", "")).to_lower().replace("_", "")
	var timestamp_ms := maxi(0, int(snapshot.get("match_clock_ms", 0)))
	if period != _commentary_last_period:
		if period.contains("firsthalf") or period == "1h":
			_append_commentary_row(timestamp_ms, "전반전이 시작됩니다.", {"featured": false})
		elif period.contains("secondhalf") or period == "2h":
			_append_commentary_row(timestamp_ms, "후반전이 시작됩니다.", {"featured": false})
		_commentary_last_period = period

	if bool(snapshot.get("half_time_waiting", false)) and not _commentary_half_time_reported:
		_append_commentary_row(timestamp_ms, "전반전이 끝납니다.", {"featured": true, "kind": "phase", "title": "HALF TIME"})
		_commentary_half_time_reported = true

	if bool(snapshot.get("is_finished", false)) and not _commentary_full_time_reported:
		var home_name := str(TestDatabase.get_team(str(_fixture.get("home_club_id", ""))).get("name", "홈팀"))
		var away_name := str(TestDatabase.get_team(str(_fixture.get("away_club_id", ""))).get("name", "원정팀"))
		var home_score := int(snapshot.get("home_score", 0))
		var away_score := int(snapshot.get("away_score", 0))
		_append_commentary_row(
			timestamp_ms,
			"경기 종료! %s %d - %d %s" % [home_name, home_score, away_score, away_name],
			{"featured": true, "kind": "phase", "title": "FULL TIME"}
		)
		_commentary_full_time_reported = true


func _append_commentary_row(timestamp_ms: int, readable_description: String, presentation: Dictionary) -> void:
	var empty_message := _event_list.get_node_or_null("EmptyEventMessage")
	if empty_message != null:
		_event_list.remove_child(empty_message)
		empty_message.queue_free()

	var featured := bool(presentation.get("featured", false))
	var row: Control = PanelContainer.new() if featured else HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if row is PanelContainer:
		var panel_style := StyleBoxFlat.new()
		panel_style.bg_color = Color("#202a35")
		panel_style.border_color = Color("#d7b66b") if presentation.get("kind", "") == "goal" else Color("#536273")
		panel_style.set_border_width_all(1)
		panel_style.set_corner_radius_all(7)
		panel_style.content_margin_left = 9.0
		panel_style.content_margin_top = 7.0
		panel_style.content_margin_right = 9.0
		panel_style.content_margin_bottom = 7.0
		row.add_theme_stylebox_override("panel", panel_style)

	var time_label := Label.new()
	time_label.custom_minimum_size = Vector2(48, 0)
	time_label.text = "%02d'" % int(timestamp_ms / 60000.0)
	time_label.add_theme_color_override("font_color", Color("#d7b66b"))
	var detail_column := VBoxContainer.new()
	detail_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_column.add_theme_constant_override("separation", 2)
	if featured:
		var heading := Label.new()
		heading.text = str(presentation.get("title", "주요 장면"))
		heading.add_theme_font_size_override("font_size", 12)
		heading.add_theme_color_override("font_color", Color("#d7b66b"))
		detail_column.add_child(heading)
	var detail_label := Label.new()
	detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.text = readable_description
	detail_column.add_child(detail_label)

	if row is PanelContainer:
		var line := HBoxContainer.new()
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(time_label)
		line.add_child(detail_column)
		row.add_child(line)
	else:
		row.add_child(time_label)
		row.add_child(detail_column)
	_event_list.add_child(row)
	while _event_list.get_child_count() > MAX_VISIBLE_MATCH_EVENTS:
		var oldest := _event_list.get_child(0)
		_event_list.remove_child(oldest)
		oldest.queue_free()
	call_deferred("_scroll_event_feed_to_bottom")


func _match_event_name(raw_description: String) -> String:
	var delimiter := -1
	for token in ["(", "{"]:
		var candidate := raw_description.find(token)
		if candidate >= 0 and (delimiter < 0 or candidate < delimiter):
			delimiter = candidate
	return raw_description.substr(0, delimiter).strip_edges() if delimiter >= 0 else raw_description.strip_edges()


func _match_event_arguments(raw_description: String) -> Array[int]:
	var values: Array[int] = []
	var open_index := -1
	var close_index := -1
	for token_pair in [["(", ")"], ["{", "}"]]:
		var candidate_open := raw_description.find(token_pair[0])
		var candidate_close := raw_description.find(token_pair[1])
		if candidate_open >= 0 and candidate_close > candidate_open and (open_index < 0 or candidate_open < open_index):
			open_index = candidate_open
			close_index = candidate_close
	if open_index < 0 or close_index <= open_index:
		return values
	var argument_text := raw_description.substr(open_index + 1, close_index - open_index - 1)
	for argument in argument_text.split(",", false):
		var value := _extract_first_integer(str(argument))
		if value > 0:
			values.append(value)
	return values


func _extract_first_integer(source: String) -> int:
	var digits := ""
	for character in source:
		if character.is_valid_int():
			digits += character
		elif not digits.is_empty():
			break
	return int(digits) if not digits.is_empty() else 0


func _match_event_presentation(event_name: String, category: String) -> Dictionary:
	match event_name:
		"Goal":
			return {"featured": true, "kind": "goal", "title": "GOAL"}
		"Substitution":
			return {"featured": true, "kind": "substitution", "title": "선수 교체"}
		"Caution", "YellowCard":
			return {"featured": true, "kind": "card", "title": "YELLOW CARD"}
		"RedCard":
			return {"featured": true, "kind": "card", "title": "RED CARD"}
		"Penalty":
			return {"featured": true, "kind": "goal", "title": "PENALTY"}
		_:
			return {"featured": false, "kind": category, "title": ""}


func _translate_match_event(category: String, raw_description: String) -> String:
	# Render only events a viewer would expect in a live text relay.
	# The engine's event description remains the source of truth; never infer
	# shot location, body part or outcome when Open Football did not provide it.
	var event_name := _match_event_name(raw_description)
	var arguments := _match_event_arguments(raw_description)
	var player_id := 0
	if event_name == "Goal" and raw_description.contains("goalscorer_player_id:"):
		var goal_id_fragment := raw_description.split("goalscorer_player_id:", false, 1)[1]
		player_id = _extract_first_integer(goal_id_fragment)
	elif not arguments.is_empty():
		player_id = arguments[0]

	var player_name := _commentary_player_name(player_id)
	match event_name:
		"Goal":
			_commentary_penalty_pending = false
			if player_name.is_empty():
				return ""
			if raw_description.contains("auto_goal: true"):
				return "%s의 자책골!" % player_name
			return "골! %s의 득점입니다." % player_name
		"Assist":
			return "%s의 도움으로 기록됩니다." % player_name if not player_name.is_empty() else ""
		"PassCompleted":
			# Open Football emits PassCompleted(receiver_id, passer_id).
			# Keep the actual direction; do not reverse the two player names.
			if arguments.size() < 2:
				return ""
			var receiver_id := arguments[0]
			var passer_id := arguments[1]
			var passer_name := _commentary_player_name(passer_id)
			var receiver_name := _commentary_player_name(receiver_id)
			if passer_name.is_empty() or receiver_name.is_empty() or passer_id == receiver_id:
				return ""
			return "%s의 패스를 %s가 받습니다." % [passer_name, receiver_name]
		"Intercepted":
			return "%s, 패스를 차단합니다." % player_name if not player_name.is_empty() else ""
		"Blocked":
			return "%s, 슈팅을 막아냅니다." % player_name if not player_name.is_empty() else ""
		"HeadedClear":
			return "%s, 헤더로 걷어냅니다." % player_name if not player_name.is_empty() else ""
		"Offside":
			return "오프사이드, %s." % player_name if not player_name.is_empty() else ""
		"FirstTouchFailed":
			return "%s, 첫 터치가 길어집니다." % player_name if not player_name.is_empty() else ""
		"HitFrame":
			return "슈팅이 골대를 강타합니다!"
		"Handball":
			return "%s의 핸드볼 반칙입니다." % player_name if not player_name.is_empty() else ""
		"Caution", "YellowCard":
			return "%s, 옐로카드를 받습니다." % player_name if not player_name.is_empty() else ""
		"Foul", "CommitFoul":
			return "%s의 파울입니다." % player_name if not player_name.is_empty() else "파울이 선언됩니다."
		"PutOut":
			return "공이 나갔습니다."
		"Tackle":
			return "%s, 태클로 공을 따냅니다." % player_name if not player_name.is_empty() else ""
		"Save", "Saved", "CaughtBall":
			if _commentary_penalty_pending:
				_commentary_penalty_pending = false
				return "골키퍼의 선방 대단합니다."
			return "%s, 선방합니다." % player_name if not player_name.is_empty() else "골키퍼의 선방!"
		"Howler":
			return "%s, 골키퍼의 실수입니다." % player_name if not player_name.is_empty() else "골키퍼의 실수입니다."
		"ShotOffTarget":
			if _commentary_penalty_pending:
				_commentary_penalty_pending = false
				return "아쉽습니다. 안 들어갔습니다."
			return "%s의 슈팅입니다." % player_name if not player_name.is_empty() else "슈팅입니다."
		"Shot", "Shoot", "ShotOnTarget":
			# The penalty restart already narrated the kick. Avoid a second
			# generic shot line until the penalty outcome is known.
			if _commentary_penalty_pending:
				return ""
			return "%s의 슈팅입니다." % player_name if not player_name.is_empty() else "슈팅입니다."
		"Corner", "CornerKick":
			return "코너킥이 선언됩니다."
		"FreeKick", "DirectFreeKick":
			return "프리킥이 선언됩니다."
		"GoalKick":
			# The restart-origin transition below emits the single restart line.
			return ""
		"ThrowIn":
			# The restart-origin transition emits the team-specific throw-in line.
			# Suppress this generic event to avoid duplicate commentary.
			return ""
		"Penalty":
			# The restart-origin transition prints the penalty kick once.
			return ""
		"RedCard":
			return "%s, 레드카드 퇴장입니다." % player_name if not player_name.is_empty() else ""
		"Substitution":
			var named_ids: Array[int] = []
			for value in arguments:
				if _player_names.has(value) and not named_ids.has(value):
					named_ids.append(value)
			if named_ids.size() >= 2:
				var player_out := _commentary_player_name(named_ids[named_ids.size() - 2])
				var player_in := _commentary_player_name(named_ids[named_ids.size() - 1])
				return "%s 대신 %s가 투입됩니다." % [player_out, player_in]
			return "선수 교체가 이루어집니다."
		_:
			# Period transitions and generic engine bookkeeping are omitted until
			# they have dedicated structured fields from the native event API.
			return ""


func _scroll_event_feed_to_bottom() -> void:
	if _event_scroll == null or not is_instance_valid(_event_scroll):
		return
	# Wait until the VBoxContainer and ScrollContainer have recalculated their
	# minimum sizes; otherwise the scrollbar max_value can still be stale.
	await get_tree().process_frame
	if _event_scroll == null or not is_instance_valid(_event_scroll):
		return
	var scroll_bar := _event_scroll.get_v_scroll_bar()
	if scroll_bar != null:
		_event_scroll.scroll_vertical = int(ceil(scroll_bar.max_value))


func _update_action_controls(snapshot: Dictionary) -> void:
	var ball: Variant = snapshot.get("ball", {})
	var owner_id: Variant = ball.get("owner_id", 0) if ball is Dictionary else 0
	# JSON may expose the native u32 player ID as an integer or decimal.
	# Compare as floating-point numbers to avoid calling a Variant constructor.
	var owner_native_id: float = str(owner_id).to_float()
	var has_possession: bool = _started and _user_native_id > 0 and owner_native_id == float(_user_native_id)
	var profile := CareerProfile.get_profile()
	var position := str(profile.get("position", "FW"))
	var can_outfield := position == "DF" or position == "MF" or position == "FW"
	var can_dribble := position == "MF" or position == "FW"
	for action_key in _action_buttons.keys():
		var action_name: String = str(action_key)
		var allowed: bool = can_outfield and (action_name != "dribble" or can_dribble)
		var button: Button = _action_buttons[action_key] as Button
		button.disabled = not has_possession or not allowed
	# Possession is communicated by enabling the action buttons; commentary
	# belongs exclusively to the live engine event feed below.


func _on_user_action_pressed(action: String) -> void:
	if not _started or _live_session_id <= 0 or _runtime == null or _user_native_id <= 0:
		return
	if not _runtime.has_method("queue_live_player_action"):
		push_warning("[MatchStart] USER_ACTION_API_MISSING")
		return
	var action_result := FixtureMatchRunner.queue_live_player_action(_live_session_id, _user_native_id, action)
	if bool(action_result.get("success", false)):
		for button in _action_buttons.values():
			(button as Button).disabled = true
		var labels := {"pass": "패스", "shoot": "슛", "dribble": "드리블"}
		print("[MatchStart] USER_ACTION_QUEUED action=", str(labels.get(action, action)))
	else:
		var reason := str(action_result.get("error", "unknown"))
		push_warning("[MatchStart] USER_ACTION_REJECTED " + reason)



func _configure_runtime() -> void:
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_status_label.text = "네이티브 경기 엔진을 찾을 수 없습니다."
		return
	_runtime = ClassDB.instantiate("OpenFootballRuntime")
	if _runtime == null:
		_status_label.text = "네이티브 경기 엔진 생성에 실패했습니다."
		return
	if not FixtureMatchRunner.configure(_runtime):
		_status_label.text = "경기 엔진 연결에 실패했습니다."
		return
	var missing_api: Array[String] = []
	for method_name in REQUIRED_LIVE_API:
		if not _runtime.has_method(method_name):
			missing_api.append(method_name)
	if not missing_api.is_empty():
		_status_label.text = "실시간 경기 세션 API가 아직 준비되지 않았습니다.\n현재 엔진은 경기를 한 번에 끝까지 처리하므로, 리플레이 방식의 경기는 시작하지 않습니다.\n미구현 API: " + ", ".join(PackedStringArray(missing_api))
		_start_button.text = "실시간 경기 준비 중"
		_start_button.disabled = true
		print("[MatchStart] LIVE_MATCH_LOCKED missing_api=", ",".join(PackedStringArray(missing_api)))
		return
	var preview_result := FixtureMatchRunner.preview_fixture_lineup(_fixture_id)
	if bool(preview_result.get("success", false)):
		var lineup_preview: Dictionary = preview_result.get("preview", {})
		_cache_preview_shirt_numbers(lineup_preview)
		_render_pre_match_lineup(lineup_preview, int(preview_result.get("career_team_id", 0)))
	else:
		_status_label.text = "선발 배치 미리보기 실패: " + str(preview_result.get("error", "unknown"))
		_start_button.disabled = true
		return
	_status_label.text = "실시간 경기 준비 완료 · 시작 버튼을 누르면 경기가 진행됩니다."
	_start_button.text = "경기 시작"
	_start_button.disabled = false


func _begin_half_time_ui() -> void:
	if _half_time_waiting_ui:
		return
	_half_time_waiting_ui = true
	print("[FC_SIM_LOG_PHASE] phase=HALF_TIME_UI_ENTER match_phase=HALF_TIME first_half_complete=true second_half_started=false")
	_start_button.text = "선수 이동 중..."
	_start_button.disabled = true
	_status_label.text = "하프타임 · 선수들이 후반 진형으로 이동합니다."
	var dialog := AcceptDialog.new()
	dialog.name = "HalfTimeDialog"
	dialog.title = "하프타임"
	dialog.dialog_text = "전반전이 종료되었습니다. 선수들이 진영을 교체하고 후반 위치로 이동합니다."
	add_child(dialog)
	dialog.confirmed.connect(func() -> void: dialog.queue_free())
	dialog.popup_centered(Vector2i(620, 260))
	# Presentation setup is kept separate from the native engine operation.
	# The live-snapshot handler invokes relocation after creating the dialog.


func _advance_half_time_relocation() -> void:
	if _live_session_id <= 0:
		_status_label.text = "하프타임 선수 이동 대기 · 유효한 경기 세션이 없습니다."
		_start_button.disabled = true
		push_error("[MatchStart] HALF_TIME_MOVEMENT_BLOCKED reason=invalid_live_session_id")
		return
	if _runtime == null or not _runtime.has_method("advance_half_time_movement"):
		_status_label.text = "하프타임 선수 이동 API를 찾을 수 없습니다."
		_start_button.disabled = true
		push_error("[MatchStart] HALF_TIME_MOVEMENT_BLOCKED reason=api_unavailable")
		return
	var movement_result := FixtureMatchRunner.advance_half_time_movement(_live_session_id, 10)
	if not bool(movement_result.get("success", false)):
		var reason := str(movement_result.get("error", "unknown"))
		_status_label.text = "하프타임 선수 이동 실패: " + reason
		_start_button.disabled = true
		push_error("[MatchStart] HALF_TIME_MOVEMENT_FAILED " + reason)
		return
	var snapshot: Dictionary = movement_result.get("snapshot", {})
	_render_live_snapshot(snapshot)
	if bool(snapshot.get("half_time_movement_complete", false)):
		_start_button.text = "후반 시작"
		_start_button.disabled = false
		_status_label.text = "모든 선수가 후반 위치에 도착했습니다. 후반 시작을 누르세요."
	else:
		_start_button.text = "선수 이동 중..."
		_start_button.disabled = true
		_status_label.text = "하프타임 · 선수들이 후반 진형으로 이동 중입니다."


func _start_second_half_from_ui() -> void:
	if not _half_time_waiting_ui or _start_button.disabled:
		return
	if _live_session_id <= 0 or _runtime == null or not _runtime.has_method("start_second_half"):
		_status_label.text = "후반 시작 실패: 유효한 경기 세션 또는 후반 시작 API가 없습니다."
		_start_button.disabled = true
		push_error("[MatchStart] SECOND_HALF_START_BLOCKED session_id=%d api_available=%s" % [
			_live_session_id, str(_runtime != null and _runtime.has_method("start_second_half"))
		])
		return
	var second_half_result := FixtureMatchRunner.start_live_second_half(_live_session_id)
	if not bool(second_half_result.get("success", false)):
		var reason := str(second_half_result.get("error", "unknown"))
		_status_label.text = "후반 시작 실패: " + reason
		push_error("[MatchStart] SECOND_HALF_START_FAILED " + reason)
		return
	_half_time_waiting_ui = false
	print("[FC_SIM_LOG_PHASE] phase=SECOND_HALF_UI_START match_phase=SECOND_HALF started=true")
	_start_button.text = "후반 진행 중..."
	_start_button.disabled = true
	_live_accumulator = 0.0
	_render_live_snapshot(second_half_result.get("snapshot", {}))
	_status_label.text = "후반전이 시작되었습니다."


func _handle_live_snapshot(snapshot: Dictionary) -> void:
	if bool(snapshot.get("half_time_waiting", false)) and not _half_time_waiting_ui:
		# Create the halftime presentation first, then request the native
		# relocation using the active live-session ID.
		_begin_half_time_ui()
		if _live_session_id > 0:
			_advance_half_time_relocation()
		else:
			# UI-only verification and defensive handling must never call the
			# native engine with an absent live session.
			_status_label.text = "하프타임 · 경기 세션 확인 후 선수 이동을 시작합니다."
			print("[MatchStart] HALF_TIME_RELOCATION_DEFERRED reason=invalid_live_session_id")
		_log_live_motion_diagnostics(snapshot)
		return
	_render_live_snapshot(snapshot)
	_log_live_motion_diagnostics(snapshot)


func _process(delta: float) -> void:
	if not _started or _live_session_id <= 0:
		return
	var accepted_delta := minf(maxf(delta, 0.0), MAX_SIMULATION_FRAME_DELTA)
	if delta > MAX_SIMULATION_FRAME_DELTA:
		print("[MatchFrameDeltaClamped] raw_frame_delta=%.4f accepted_delta=%.4f discarded_wall_time=%.4f reason=prevent_unbounded_match_catchup" % [
			delta, accepted_delta, delta - accepted_delta
		])
	_live_accumulator += accepted_delta
	# Run ten 10 ms engine iterations for each 100 ms of accumulated wall time.
	# The engine match clock advances 180 ms per iteration (1.8 s per batch),
	# giving 18 match-seconds per wall-second at the intended steady-state rate.
	# Bound work per rendered frame so a delayed frame cannot monopolize the
	# main thread while trying to replay minutes of missed wall time.
	var advance_batches_this_frame := 0
	for _batch_index in range(MAX_ADVANCE_BATCHES_PER_FRAME):
		if _live_accumulator < 0.10 or not _started or _live_session_id <= 0:
			break
		_live_accumulator -= 0.10
		advance_batches_this_frame += 1
		if _half_time_waiting_ui:
			if _start_button.disabled:
				_advance_half_time_relocation()
			continue
		var advance_started_usec := Time.get_ticks_usec()
		var advanced := FixtureMatchRunner.advance_live_fixture(_live_session_id, 10)
		var advance_elapsed_ms := float(Time.get_ticks_usec() - advance_started_usec) / 1000.0
		_motion_diag_advance_total_ms += advance_elapsed_ms
		_motion_diag_advance_max_ms = maxf(_motion_diag_advance_max_ms, advance_elapsed_ms)
		_motion_diag_advance_batches += 1
		if advance_elapsed_ms >= 100.0:
			var slow_snapshot: Dictionary = advanced.get("snapshot", {})
			print("[MatchAdvanceSlowCall] elapsed_ms=%.2f tick_budget=10 frame_delta=%.4f accumulator=%.4f match_clock_ms=%d period=%s status=%s playing_phase=%s" % [
				advance_elapsed_ms, delta, _live_accumulator,
				int(slow_snapshot.get("match_clock_ms", 0)),
				str(slow_snapshot.get("period", "unknown")),
				str(slow_snapshot.get("status", "unknown")),
				str(slow_snapshot.get("playing_phase", "unknown"))
			])
		if not bool(advanced.get("success", false)):
			var failure_reason := str(advanced.get("error", "unknown"))
			_started = false
			_live_accumulator = 0.0
			_status_label.text = "경기 진행 중단: " + failure_reason
			_start_button.disabled = true
			push_error("[MatchStart] LIVE_ADVANCE_FAILED session=" + str(_live_session_id) + " reason=" + failure_reason)
			return
		var snapshot: Dictionary = advanced.get("snapshot", {})
		_handle_live_snapshot(snapshot)
		if bool(snapshot.get("is_finished", false)):
			var finished := FixtureMatchRunner.finish_live_fixture(_fixture_id, _live_session_id)
			_started = false
			if bool(finished.get("success", false)):
				print("[FC_SIM_LOG_PHASE] phase=FULL_TIME_RESULT_SAVED match_phase=FULL_TIME result_saved=true")
				_live_session_id = 0
				_clock_label.text = "경기 종료"
				await _simulate_remaining_matchday_results()
				_start_button.text = "커리어 홈으로"
				_start_button.disabled = false
				_start_button.pressed.disconnect(_on_start_pressed)
				_start_button.pressed.connect(func() -> void:
					get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
				)
			else:
				_status_label.text = "경기 결과 저장 실패: " + str(finished.get("error", "unknown"))
				push_error("[MatchStart] LIVE_FINISH_FAILED " + str(finished.get("error", "unknown")))
			return
	if _live_accumulator >= 0.10:
		print("[MatchFrameAdvanceBacklog] batches=%d pending_accumulator=%.4f frame_delta=%.4f cap=%d" % [
			advance_batches_this_frame, _live_accumulator, delta, MAX_ADVANCE_BATCHES_PER_FRAME
		])


func _get_match_phase(snapshot: Dictionary) -> String:
	var explicit_phase := str(snapshot.get("match_phase", "")).strip_edges().to_upper()
	if not explicit_phase.is_empty():
		return explicit_phase
	if bool(snapshot.get("is_finished", false)):
		return "FULL_TIME"
	if bool(snapshot.get("half_time_waiting", false)):
		return "HALF_TIME"
	var period := str(snapshot.get("period", "")).to_lower().replace("_", "")
	if period.contains("firsthalf") or period == "1h":
		return "FIRST_HALF"
	if period.contains("secondhalf") or period == "2h":
		return "SECOND_HALF"
	return "INTERVAL"


func _reset_motion_diagnostics_for_non_play_phase() -> void:
	_motion_diag_last_all_positions.clear()
	_motion_diag_last_all_positions_valid = false
	_motion_diag_last_all_ball_position_valid = false
	_motion_diag_full_freeze_since_ms = 0
	_motion_diag_full_freeze_logged = false
	_motion_diag_full_freeze_classification = ""
	_motion_diag_ball_stall_since_ms = 0
	_motion_diag_ball_stall_logged = false
	_motion_diag_user_stall_since_ms = 0
	_motion_diag_user_stall_logged = false
	_motion_diag_last_user_position_valid = false
	_motion_diag_last_player_valid = false
	_motion_diag_last_ball_valid = false
	_motion_diag_last_match_clock_ms = -1


func _detect_full_pitch_freeze(snapshot: Dictionary, now_ms: int) -> void:
	var match_phase := _get_match_phase(snapshot)
	if match_phase != "FIRST_HALF" and match_phase != "SECOND_HALF":
		_reset_motion_diagnostics_for_non_play_phase()
		return
	var raw_players: Variant = snapshot.get("players", [])
	var ball: Variant = snapshot.get("ball", {})
	if not raw_players is Array or not ball is Dictionary or ball.is_empty():
		_motion_diag_last_all_positions_valid = false
		_motion_diag_last_all_positions.clear()
		_motion_diag_last_all_ball_position_valid = false
		_motion_diag_full_freeze_since_ms = 0
		_motion_diag_full_freeze_logged = false
		_motion_diag_ball_stall_since_ms = 0
		_motion_diag_ball_stall_logged = false
		_motion_diag_user_stall_since_ms = 0
		_motion_diag_user_stall_logged = false
		_motion_diag_last_user_position_valid = false
		return

	var current_positions: Dictionary = {}
	var player_states: Dictionary = {}
	var player_count := 0
	for player in raw_players:
		if not player is Dictionary or not bool(player.get("on_pitch", false)):
			continue
		var player_id := int(player.get("player_id", 0))
		if player_id <= 0:
			continue
		player_count += 1
		current_positions[player_id] = Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
		player_states[player_id] = str(player.get("state", "unknown"))

	var ball_position := Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))
	var ball_still := _motion_diag_last_all_ball_position_valid and ball_position.distance_to(_motion_diag_last_all_ball_position) <= FULL_FREEZE_POSITION_EPSILON
	var dead_time_reason := str(snapshot.get("dead_time_reason", ""))
	var playing_phase := str(snapshot.get("playing_phase", "unknown"))
	var restart_origin := str(snapshot.get("restart_origin", "none"))
	var expected_stoppage := playing_phase.begins_with("Dead")
	if playing_phase == "unknown" and not dead_time_reason.is_empty():
		expected_stoppage = true
	var freeze_classification := "EXPECTED_STOPPAGE" if expected_stoppage else ("BALL_STATIONARY_DURING_LIVE_PLAY" if playing_phase == "Live" else "UNEXPECTED_LIVE_FREEZE")

	var moved_player_ids: Array[String] = []
	var same_player_set := _motion_diag_last_all_positions_valid and current_positions.size() == _motion_diag_last_all_positions.size()
	if same_player_set:
		for player_id in current_positions:
			var previous: Variant = _motion_diag_last_all_positions.get(player_id)
			var current_position: Vector2 = current_positions[player_id]
			if not previous is Vector2 or current_position.distance_to(previous) > FULL_FREEZE_POSITION_EPSILON:
				moved_player_ids.append(str(player_id))
	else:
		for player_id in current_positions:
			moved_player_ids.append(str(player_id))

	var user_found := current_positions.has(_user_native_id)
	var user_position: Vector2 = current_positions.get(_user_native_id, Vector2.ZERO)
	var user_stationary := user_found and _motion_diag_last_user_position_valid and user_position.distance_to(_motion_diag_last_user_position) <= FULL_FREEZE_POSITION_EPSILON

	# Track a stationary ball independently from whole-team movement.
	if ball_still:
		if _motion_diag_ball_stall_since_ms <= 0:
			_motion_diag_ball_stall_since_ms = now_ms
		elif not _motion_diag_ball_stall_logged and now_ms - _motion_diag_ball_stall_since_ms >= BALL_STALL_LOG_AFTER_MS:
			_motion_diag_ball_stall_logged = true
			print("[MatchBallStallCandidate] duration_ms=%d classification=%s match_phase=%s match_clock_ms=%d period=%s status=%s playing_phase=%s restart_origin=%s dead_time_reason=%s on_pitch_count=%d ball_xy=%s owner_id=%s moved_player_count=%d moved_player_ids=%s user_on_pitch=%s user_stationary=%s" % [
				now_ms - _motion_diag_ball_stall_since_ms,
				freeze_classification,
				match_phase,
				int(snapshot.get("match_clock_ms", 0)),
				str(snapshot.get("period", "unknown")),
				str(snapshot.get("status", "unknown")),
				playing_phase,
				restart_origin,
				dead_time_reason,
				player_count,
				str(ball_position),
				str(ball.get("owner_id", "none")),
				moved_player_ids.size(),
				",".join(moved_player_ids),
				current_positions.has(_user_native_id),
				user_stationary
			])
	else:
		if _motion_diag_ball_stall_logged:
			print("[MatchBallStallRecovered] duration_ms=%d match_clock_ms=%d ball_xy=%s" % [
				now_ms - _motion_diag_ball_stall_since_ms,
				int(snapshot.get("match_clock_ms", 0)),
				str(ball_position)
			])
		_motion_diag_ball_stall_since_ms = 0
		_motion_diag_ball_stall_logged = false

	# Track the career player's movement separately for correlation with ball stalls.
	if user_stationary:
		if _motion_diag_user_stall_since_ms <= 0:
			_motion_diag_user_stall_since_ms = now_ms
		elif not _motion_diag_user_stall_logged and now_ms - _motion_diag_user_stall_since_ms >= USER_STALL_LOG_AFTER_MS:
			_motion_diag_user_stall_logged = true
			print("[MatchUserPlayerStallCandidate] duration_ms=%d player_id=%d state=%s match_phase=%s match_clock_ms=%d ball_owner_id=%s ball_xy=%s playing_phase=%s restart_origin=%s dead_time_reason=%s" % [
				now_ms - _motion_diag_user_stall_since_ms,
				_user_native_id,
				str(player_states.get(_user_native_id, "unknown")),
				match_phase,
				int(snapshot.get("match_clock_ms", 0)),
				str(ball.get("owner_id", "none")),
				str(ball_position),
				playing_phase,
				restart_origin,
				dead_time_reason
			])
	else:
		if _motion_diag_user_stall_logged:
			print("[MatchUserPlayerStallRecovered] duration_ms=%d player_id=%d match_clock_ms=%d" % [
				now_ms - _motion_diag_user_stall_since_ms,
				_user_native_id,
				int(snapshot.get("match_clock_ms", 0))
			])
		_motion_diag_user_stall_since_ms = 0
		_motion_diag_user_stall_logged = false

	var all_stationary := same_player_set and player_count >= 20 and moved_player_ids.is_empty() and ball_still
	if all_stationary:
		if _motion_diag_full_freeze_since_ms <= 0:
			_motion_diag_full_freeze_since_ms = now_ms
			_motion_diag_full_freeze_classification = freeze_classification
		elif not _motion_diag_full_freeze_logged and now_ms - _motion_diag_full_freeze_since_ms >= FULL_FREEZE_LOG_AFTER_MS:
			_motion_diag_full_freeze_logged = true
			var log_tag := "[MatchExpectedStoppageFreeze]" if expected_stoppage else "[MatchFullFreezeCandidate]"
			print("%s duration_ms=%d classification=%s match_phase=%s match_clock_ms=%d period=%s status=%s playing_phase=%s restart_origin=%s dead_time_reason=%s player_count=%d ball_xy=%s ball_owner_id=%s" % [
				log_tag,
				now_ms - _motion_diag_full_freeze_since_ms,
				freeze_classification,
				match_phase,
				int(snapshot.get("match_clock_ms", 0)),
				str(snapshot.get("period", "unknown")),
				str(snapshot.get("status", "unknown")),
				playing_phase,
				restart_origin,
				dead_time_reason,
				player_count,
				str(ball_position),
				str(ball.get("owner_id", "none"))
			])
	else:
		if _motion_diag_full_freeze_logged:
			var recovered_tag := "[MatchExpectedStoppageEnded]" if _motion_diag_full_freeze_classification == "EXPECTED_STOPPAGE" else "[MatchFullFreezeRecovered]"
			print("%s duration_ms=%d match_clock_ms=%d" % [
				recovered_tag,
				now_ms - _motion_diag_full_freeze_since_ms,
				int(snapshot.get("match_clock_ms", 0))
			])
		_motion_diag_full_freeze_since_ms = 0
		_motion_diag_full_freeze_logged = false
		_motion_diag_full_freeze_classification = ""

	_motion_diag_last_all_positions = current_positions
	_motion_diag_last_all_ball_position = ball_position
	_motion_diag_last_all_ball_position_valid = true
	_motion_diag_last_all_positions_valid = player_count >= 20
	_motion_diag_last_user_position = user_position
	_motion_diag_last_user_position_valid = user_found

func _log_live_motion_diagnostics(snapshot: Dictionary) -> void:
	# Open Football field coordinates use 0.125 metres per horizontal unit.
	# The full-pitch freeze detector runs on every 100 ms snapshot; the
	# detailed speed line remains limited to once per wall second.
	var native_meters_per_unit := 0.125
	var now_ms := Time.get_ticks_msec()
	var match_phase := _get_match_phase(snapshot)
	if match_phase != "FIRST_HALF" and match_phase != "SECOND_HALF":
		_reset_motion_diagnostics_for_non_play_phase()
		_motion_diag_last_wall_ms = 0
		return
	_detect_full_pitch_freeze(snapshot, now_ms)
	if _motion_diag_last_wall_ms > 0 and now_ms - _motion_diag_last_wall_ms < 1000:
		return

	var elapsed_seconds := 0.0
	if _motion_diag_last_wall_ms > 0:
		elapsed_seconds = float(now_ms - _motion_diag_last_wall_ms) / 1000.0

	var current_match_clock_ms := int(snapshot.get("match_clock_ms", 0))
	var player_found := false
	var player_position := Vector2.ZERO
	var player_state := "unavailable"
	var player_on_pitch := false
	var players: Variant = snapshot.get("players", [])
	if players is Array:
		for player in players:
			if player is Dictionary and int(player.get("player_id", 0)) == _user_native_id:
				player_position = Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
				player_state = str(player.get("state", "unknown"))
				player_on_pitch = bool(player.get("on_pitch", false))
				player_found = true
				break

	var ball_found := false
	var ball_position := Vector2.ZERO
	var ball_owner_id := "none"
	var ball: Variant = snapshot.get("ball", {})
	if ball is Dictionary and not ball.is_empty():
		ball_position = Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))
		ball_owner_id = str(ball.get("owner_id", "none"))
		ball_found = true

	var player_native_speed := -1.0
	var player_meters_per_second := -1.0
	var player_kmh := -1.0
	if elapsed_seconds > 0.0 and player_found and _motion_diag_last_player_valid:
		player_native_speed = player_position.distance_to(_motion_diag_last_player_position) / elapsed_seconds
		player_meters_per_second = player_native_speed * native_meters_per_unit
		player_kmh = player_meters_per_second * 3.6

	var ball_native_speed := -1.0
	var ball_meters_per_second := -1.0
	var ball_kmh := -1.0
	if elapsed_seconds > 0.0 and ball_found and _motion_diag_last_ball_valid:
		ball_native_speed = ball_position.distance_to(_motion_diag_last_ball_position) / elapsed_seconds
		ball_meters_per_second = ball_native_speed * native_meters_per_unit
		ball_kmh = ball_meters_per_second * 3.6

	var match_clock_rate_text := "n/a"
	if elapsed_seconds > 0.0 and _motion_diag_last_match_clock_ms >= 0:
		match_clock_rate_text = "%.1f" % (float(current_match_clock_ms - _motion_diag_last_match_clock_ms) / elapsed_seconds)

	var average_advance_ms := 0.0
	if _motion_diag_advance_batches > 0:
		average_advance_ms = _motion_diag_advance_total_ms / float(_motion_diag_advance_batches)
	print("[MatchMotionDiag] wall_elapsed_s=%.2f match_phase=%s match_clock_ms=%d match_clock_ms_per_wall_s=%s period=%s status=%s field_units=%sx%s player_id=%d player_xy=%s player_state=%s player_on_pitch=%s player_native_units_per_s=%.2f player_mps=%.2f player_kmh=%.2f ball_xy=%s ball_owner_id=%s ball_native_units_per_s=%.2f ball_mps=%.2f ball_kmh=%.2f advance_batches=%d advance_avg_ms=%.2f advance_max_ms=%.2f" % [
		elapsed_seconds,
		_get_match_phase(snapshot),
		current_match_clock_ms,
		match_clock_rate_text,
		str(snapshot.get("period", "unknown")),
		str(snapshot.get("status", "unknown")),
		str(snapshot.get("field_width", "?")),
		str(snapshot.get("field_height", "?")),
		_user_native_id,
		str(player_position) if player_found else "unavailable",
		player_state,
		str(player_on_pitch),
		player_native_speed,
		player_meters_per_second,
		player_kmh,
		str(ball_position) if ball_found else "unavailable",
		ball_owner_id,
		ball_native_speed,
		ball_meters_per_second,
		ball_kmh,
		_motion_diag_advance_batches,
		average_advance_ms,
		_motion_diag_advance_max_ms
	])

	_motion_diag_last_wall_ms = now_ms
	_motion_diag_last_match_clock_ms = current_match_clock_ms
	_motion_diag_last_player_position = player_position
	_motion_diag_last_ball_position = ball_position
	_motion_diag_last_player_valid = player_found
	_motion_diag_last_ball_valid = ball_found
	_motion_diag_advance_total_ms = 0.0
	_motion_diag_advance_max_ms = 0.0
	_motion_diag_advance_batches = 0


func _on_start_pressed() -> void:
	if FixtureMatchRunner.has_pending_live_recovery() and _live_session_id <= 0:
		_status_label.text = "미완료 경기의 복구 선택을 먼저 완료해야 합니다."
		return
	if OS.get_environment("FC_SIM_MATCH_SCREEN_ENTRY_VERIFY") == "1":
		push_warning("[MatchStart] ENTRY_VERIFY_KICKOFF_BLOCKED fixture_id=" + _fixture_id)
		return
	if _half_time_waiting_ui:
		_start_second_half_from_ui()
		return
	if _started or _start_button.disabled or _fixture_id.is_empty():
		return
	for method_name in REQUIRED_LIVE_API:
		if _runtime == null or not _runtime.has_method(method_name):
			_status_label.text = "실시간 경기 API가 준비되지 않아 경기를 시작할 수 없습니다."
			_start_button.disabled = true
			return
	var started := FixtureMatchRunner.begin_live_fixture(_fixture_id)
	if not bool(started.get("success", false)):
		_status_label.text = "경기 시작 실패: " + str(started.get("error", "unknown"))
		push_error("[MatchStart] LIVE_BEGIN_FAILED " + str(started.get("error", "unknown")))
		return
	var snapshot: Dictionary = started.get("snapshot", {})
	_live_session_id = int(snapshot.get("session_id", 0))
	if _live_session_id <= 0:
		_status_label.text = "실시간 세션 ID를 받지 못했습니다."
		return
	_started = true
	_start_button.disabled = true
	_start_button.text = "경기 진행 중..."
	_status_label.text = "실시간 경기 진행 중 · 선수 위치가 갱신됩니다."
	_render_live_snapshot(snapshot)
	print("[MatchStart] LIVE_MATCH_STARTED fixture_id=", _fixture_id,
		" session_id=", _live_session_id,
		" seed=", str(snapshot.get("seed", "missing")),
		" native_thread=", str(snapshot.get("native_thread_id", "unreported")))


func _exit_tree() -> void:
	if _live_session_id > 0 and _runtime != null and _runtime.has_method("cancel_live_fixture"):
		var raw := str(_runtime.call("cancel_live_fixture", _live_session_id))
		print("[MatchStart] LIVE_MATCH_SCENE_EXIT_CANCEL session=", _live_session_id, " response=", raw)
		_live_session_id = 0


func _position_name(position: String) -> String:
	match position:
		"GK":
			return "골키퍼"
		"DF":
			return "수비수"
		"MF":
			return "미드필더"
		"FW":
			return "공격수"
		_:
			return position


func _show_error(message: String) -> void:
	_error_label.text = message
	_error_label.visible = true
	$SafeArea.visible = false
	push_error("[MatchStart] " + message)


func _fitted_pitch_rect(container: Control, texture: Texture2D) -> Rect2:
	if texture == null:
		return Rect2(Vector2.ZERO, container.size)
	var source_size := texture.get_size()
	if source_size.x <= 0.0 or source_size.y <= 0.0:
		return Rect2(Vector2.ZERO, container.size)
	var scale_factor := minf(container.size.x / source_size.x, container.size.y / source_size.y)
	var fitted_size := source_size * scale_factor
	return Rect2((container.size - fitted_size) * 0.5, fitted_size)

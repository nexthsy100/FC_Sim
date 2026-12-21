extends "res://scripts/training3d/touch_training_screen.gd"

const GOLD := Color("#D8B76A")


func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 프리킥 3D 훈련 화면 v2. 터치 조작/레이아웃은 공용 화면(touch_training_screen.gd)이 처리하고,
## 이 화면은 프리킥 전용 값만 담당한다. 공을 차는 위치(거리/각도/수비벽)는 훈련(FreeKickTraining25D)이
## 위치 목록 SET_PIECE_SPOTS 를 순서대로 돌며 바꾸고, 이 화면은 "위치 N / 12" 만 보여준다.

const WORLD_SCENE = preload("res://scenes/training3d/worlds/free_kick_training_3d_world_v2.tscn")
const WALL_PLAYER_HEIGHT := 1.86

var spot_label: Label

## v2는 골 결정력과 동일하게 ImpactPad와 ShootButton을 루트에서 직접 연결한다.
func _build_pads(overlay: Control) -> void:
	pads_root = preload("res://scenes/training3d/ui/free_kick_touch_controls.tscn").instantiate() as Control
	pads_root.name = "Pads"
	overlay.add_child(pads_root)

	impact_pad = pads_root.get_node_or_null("ImpactPad") as Control
	charge_button = pads_root.get_node_or_null("ShootButton") as Control

	if not is_instance_valid(impact_pad) or not is_instance_valid(charge_button):
		push_error("[FREEKICK-UI-V2] ImpactPad 또는 ShootButton 노드를 찾을 수 없습니다.")
		return

	impact_pad.contact_changed.connect(_on_impact_changed)
	charge_button.pressed_down.connect(_on_charge_down)
	charge_button.released.connect(_on_charge_up)

## v2 씬 전용 UI 진단 로그
func build_screen() -> void:
	print("[FREEKICK-UI-V2] build_screen 시작 | viewport=", get_viewport_rect().size)
	super.build_screen()
	print("[FREEKICK-UI-V2] build_screen 종료 | stage=", is_instance_valid(stage))
	call_deferred("_debug_free_kick_ui_layout")

func _debug_free_kick_ui_layout() -> void:
	await get_tree().process_frame
	var safe := get_node_or_null("Stage/SafeOverlay") as Control
	var overlay := safe.get_node_or_null("Overlay") as Control if safe else null
	print("[FREEKICK-UI-V2] 레이아웃 | screen=", get_viewport_rect().size,
		" stage=", stage.size if is_instance_valid(stage) else Vector2.ZERO,
		" safe=", safe.size if is_instance_valid(safe) else Vector2.ZERO,
		" overlay=", overlay.size if is_instance_valid(overlay) else Vector2.ZERO,
		" overlay_visible=", overlay.visible if is_instance_valid(overlay) else false)
	print("[FREEKICK-UI-V2] 패드 | root=", _debug_control(pads_root),
		" impact=", _debug_control(impact_pad),
		" shoot=", _debug_control(charge_button),
		" score=", _debug_control(score_label),
		" time=", _debug_control(time_label))
	if not is_instance_valid(pads_root) or not is_instance_valid(impact_pad) or not is_instance_valid(charge_button):
		push_error("[FREEKICK-UI-V2] 조작 UI 노드가 생성되지 않았습니다.")
	elif pads_root.size == Vector2.ZERO or impact_pad.size == Vector2.ZERO or charge_button.size == Vector2.ZERO:
		push_error("[FREEKICK-UI-V2] 조작 UI 크기가 0입니다.")

func _debug_control(control: Control) -> String:
	if not is_instance_valid(control):
		return "INVALID"
	return "%s visible=%s size=%s global=%s parent=%s" % [
		control.name, str(control.is_visible_in_tree()), str(control.size),
		str(control.global_position), control.get_parent().name if control.get_parent() else "NONE"
	]

func _set_pads_visible(value: bool) -> void:
	print("[FREEKICK-UI-V2] _set_pads_visible(", value, ") | result_shown=", result_shown,
		" event_popup_visible=", event_overlay.visible if is_instance_valid(event_overlay) else false)
	super._set_pads_visible(value)
	print("[FREEKICK-UI-V2] 적용 후 pads_root=", _debug_control(pads_root))


func _world_scene() -> PackedScene:
	return WORLD_SCENE

func _title_text() -> String:
	return "프리킥 훈련"

func _subtitle_text() -> String:
	return "FC 스타일 세트피스 · 수비벽 · 조준 · 회전 · 파워 · 실시간 궤적"

func _history_name() -> String:
	return "프리킥"

## 프리킥은 정확도를 주 능력치로, 커브·슛 파워·슈팅을 함께 성장시킨다.
func _secondary_growth_stat_key() -> String:
	return "curve"

func _uses_combo() -> bool:
	return false

## 시작 접촉점. 인사이드 감아차기(0.65, -0.20)는 기본 세기 65 가 이상적인 구간에 들어간다.
## (예전 슬라이더 기본값 y=-0.70 은 공을 크게 띄워서 새 세기 모델에서는 기본 세기가 너무 세다)
func _initial_contact() -> Variant:
	return Vector2(0.65, -0.20)

func _kicker_attributes(stats: Dictionary) -> Dictionary:
	return {
		"long_shooting": int(stats.get("long_shooting", 60)),
		"shooting": int(stats.get("shooting", 60)),
		"free_kick_accuracy": int(stats.get("free_kick_accuracy", stats.get("long_shooting", 60))),
		"curve": int(stats.get("curve", stats.get("ball_control", 60))),
		"shot_power": int(stats.get("shot_power", stats.get("long_shooting", 60)))
	}

func _bind_hud() -> void:
	var training := active_training as FreeKickTraining25D
	hud.bind(training.ball, training.player.kick_handler, training.camera, training.goalkeeper, training.wall_z + 0.27 + BallSim25D.REAL_BALL_RADIUS, training.wall_half_width, WALL_PLAYER_HEIGHT, training.wall_center_x)

## 상단 바 아래에 현재 프리킥 위치 번호("프리킥 위치 3 / 12")를 보여준다. 거리/각도/벽은 아래 상태 줄에 나온다.
func _build_setup_controls(top: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.name = "SpotInfo"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _overlay_box(0.6))
	top.add_child(panel)
	spot_label = add_label(panel, "프리킥 위치", 17, GOLD)
	spot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	extra_controls.append(panel)

func _after_stage_built() -> void:
	var training := active_training as FreeKickTraining25D
	training.spot_changed.connect(_on_spot_changed)
	_on_spot_changed(training.spot_index, training.get_spot_count())

## 위치가 바뀌면(결과 처리 뒤 다음 위치, 시작/재시도) 번호와 HUD 의 수비벽 미리보기를 갱신한다.
func _on_spot_changed(index: int, count: int) -> void:
	if is_instance_valid(spot_label):
		spot_label.text = "프리킥 위치 %d / %d" % [index + 1, count]
	var training := active_training as FreeKickTraining25D
	if training and is_instance_valid(hud):
		hud.set_wall_preview(training.wall_z + 0.27 + BallSim25D.REAL_BALL_RADIUS, training.wall_half_width, WALL_PLAYER_HEIGHT, training.wall_center_x)

func _result_text(grade: String, final_score: int, xp: int, result_data: Dictionary) -> String:
	return "등급 %s · 점수 %d · 경험치 +%d\n골 %d회 / 시도 %d회 · 성공률 %.1f%%\n선방 %d회 · 실패 %d회 · 근접 %d회\n프리킥 훈련 결과가 커리어에 저장되었습니다." % [grade, final_score, xp, int(result_data.get("goals", 0)), int(result_data.get("attempts", result_data.get("shots_taken", 0))), _as_float(result_data.get("accuracy_percent", 0.0)), int(result_data.get("saves", 0)), int(result_data.get("misses", 0)), int(result_data.get("near_misses", 0))]

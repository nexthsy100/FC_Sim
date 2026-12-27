extends "res://scripts/ui_base.gd"

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 3D 훈련 공용 터치 화면(골 결정력 / 프리킥 등). 3D 화면이 전체를 차지하고, 조작은 그 위에 겹친 터치 패드로 한다.
##  - 화면 좌우 드래그: 슈팅 방향 / 임팩트 패드: 접촉점(=발 종류)
##  - 슈팅 버튼: 꾹 눌러 충전, 떼면 발사
## 공의 높이는 따로 정하지 않는다. FC 프리킥처럼 슈팅 세기(충전량)와 접촉점으로 결정된다.
## 선수는 제자리에서 슈팅하므로 이동 조작은 없다.
## 훈련마다 다른 부분은 아래 "하위 화면이 채우는 부분"의 함수를 오버라이드한다.

const HUD_SCRIPT = preload("res://scripts/training3d/ui/FC26FreeKickHUD.gd")
const MOBILE_LAYOUT = preload("res://scripts/ui/mobile_layout.gd")
const SAFE_AREA_SCRIPT = preload("res://scripts/ui/mobile_safe_area_margin.gd")
const IMPACT_PAD_SCENE = preload("res://scenes/training3d/ui/touch_impact_pad.tscn")
const CHARGE_BUTTON_SCENE = preload("res://scenes/training3d/ui/touch_charge_button.tscn")
const TOUCH_CONTROLS_SCENE = preload("res://scenes/training3d/ui/free_kick_touch_controls.tscn")
const TRAINING_TOP_HUD_SCENE: PackedScene = preload("res://scenes/training3d/ui/training_top_hud.tscn")
const TRAINING_EVENT_POPUP_SCENE: PackedScene = preload("res://scenes/training3d/ui/training_event_popup.tscn")
const AIM_LAYER_SCRIPT = preload("res://scripts/training3d/ui/touch_aim_layer.gd")

const FITNESS_COST := 5
const TOUCH_HINT := "화면을 좌우로 드래그해 슈팅 방향을 조절하고, 임팩트 위치와 슈팅 강도를 설정하세요."

## 화면 1px 드래그 당 조준 회전각(라디안). 조준은 모든 방향(360°)으로 돌릴 수 있다.
const AIM_RADIANS_PER_PIXEL := 0.0022

## 3D 렌더링 해상도 축소 배율(1 = 화면 해상도 그대로, 2 = 가로/세로 절반). 기기 성능이 부족하면 올린다.
const RENDER_SHRINK := 1
## 카메라가 선수 뒤에 있어 공이 가려지므로 선수 모델을 반투명하게 보여준다(1 = 불투명).
const PLAYER_ALPHA := 0.38

const PAD_MARGIN := 28.0
const IMPACT_PAD_SIZE := Vector2(340, 400)
const CHARGE_SIZE := Vector2(300, 300)

var active_training: BaseTraining25D
var viewport_container: SubViewportContainer
var viewport_3d: SubViewport
var viewport_frame: Control
var hud: FC26FreeKickHUD
var stage: Control
var pads_root: Control
var impact_pad: Control
var charge_button: Control
var aim_layer: Control
var result_panel: Control
var result_label: Label
var retry_button: Button
var last_growth_summary: Dictionary = {}

var score_label: Label
var combo_label: Label
var time_label: Label
var status_label: Label
var event_popup_layer: CanvasLayer
var event_overlay: ColorRect
var event_title_label: Label
var event_message_label: Label
var event_confirm_button: Button
var result_shown: bool = false
var charge_active: bool = false
## 훈련마다 추가하는 컨트롤(예: 프리킥 설정 칩). 패드와 함께 숨겨지고 다시 나타난다.
var extra_controls: Array = []

# ── 하위 화면이 채우는 부분 ────────────────────────────────────────
func _world_scene() -> PackedScene:
	return null

func _title_text() -> String:
	return "3D 훈련"

func _subtitle_text() -> String:
	return ""

## 세로 화면용 카메라. 가로 화면 기준 값보다 높이 올리고 더 아래를 보게 하면 위쪽 빈 하늘이 줄어든다.
func _camera_offset() -> Vector3:
	# x 는 공→골대 직선에서 옆으로 벗어나는 양이다. 0 이면 카메라가 정확히 골대를 향하고 공이 화면 가로 중앙에 온다.
	return Vector3(0.0, 3.5, 7.4)

func _camera_focus_height() -> float:
	return 0.1

func _configure_camera(training: BaseTraining25D) -> void:
	training.camera_follow_offset = _camera_offset()
	training.camera_focus_height = _camera_focus_height()
	# 카메라는 공 뒤에서 골대를 바라본다. 화면 드래그 조준은 현재 슈팅 방향을 기준으로 적용한다.
	training.camera_align_to_goal = true

func _kicker_attributes(_stats: Dictionary) -> Dictionary:
	return {}

## 훈련 종류에 맞는 장착 스킬만 실제 킥 물리 입력값에 반영한다.
func _apply_training_skill_attributes(attributes: Dictionary, player_data: Dictionary) -> void:
	var training := _history_name()
	var power := GameData.get_equipped_skill_level(player_data, "power_shot")
	var finesse := GameData.get_equipped_skill_level(player_data, "finesse_shot")
	var first_touch := GameData.get_equipped_skill_level(player_data, "first_touch")
	var gamechanger := GameData.get_equipped_skill_level(player_data, "gamechanger")
	match training:
		"골 결정력 3D", "중거리 슛 3D":
			attributes["shot_power"] = clampi(int(attributes.get("shot_power", 60)) + power * 4, 0, 100)
			attributes["curve"] = clampi(int(attributes.get("curve", 60)) + finesse * 4, 0, 100)
			attributes["shooting"] = clampi(int(attributes.get("shooting", 60)) + first_touch * 2 + gamechanger * 2, 0, 100)
			attributes["long_shooting"] = clampi(int(attributes.get("long_shooting", 60)) + gamechanger * 2, 0, 100)
		"프리킥":
			var dead_ball := GameData.get_equipped_skill_level(player_data, "dead_ball")
			attributes["free_kick_accuracy"] = clampi(int(attributes.get("free_kick_accuracy", 60)) + dead_ball * 6 + gamechanger * 2, 0, 100)
			attributes["shot_power"] = clampi(int(attributes.get("shot_power", 60)) + power * 4, 0, 100)
			attributes["curve"] = clampi(int(attributes.get("curve", 60)) + finesse * 4, 0, 100)
		"크로스 3D":
			var whipped := GameData.get_equipped_skill_level(player_data, "whipped_pass")
			var pinged := GameData.get_equipped_skill_level(player_data, "pinged_pass")
			var long_ball := GameData.get_equipped_skill_level(player_data, "long_ball_pass")
			var inventive := GameData.get_equipped_skill_level(player_data, "inventive")
			var incisive := GameData.get_equipped_skill_level(player_data, "incisive_pass")
			var tiki := GameData.get_equipped_skill_level(player_data, "tiki_taka")
			var pass_bonus := whipped * 4 + pinged * 3 + long_ball * 2 + inventive * 2 + incisive * 2 + tiki
			attributes["passing"] = clampi(int(attributes.get("passing", 60)) + pass_bonus, 0, 100)
			attributes["free_kick_accuracy"] = clampi(int(attributes.get("free_kick_accuracy", 60)) + pass_bonus, 0, 100)
			attributes["long_passing"] = clampi(int(attributes.get("long_passing", 60)) + long_ball * 5 + whipped * 3, 0, 100)
			attributes["curve"] = clampi(int(attributes.get("curve", 60)) + whipped * 3, 0, 100)
			attributes["vision"] = clampi(int(attributes.get("vision", 60)) + inventive * 3, 0, 100)
			attributes["shooting"] = clampi(int(attributes.get("shooting", 60)) + first_touch * 2, 0, 100)

func _bind_hud() -> void:
	hud.bind(active_training.ball, active_training.player.kick_handler, active_training.camera, active_training.goalkeeper)

func _uses_combo() -> bool:
	return true

## 상단 바 아래에 훈련별 설정 컨트롤을 넣는다.
func _build_setup_controls(_top: VBoxContainer) -> void:
	pass

## 화면이 모두 만들어진 뒤 호출된다(초기값 설정 등).
func _after_stage_built() -> void:
	pass

## 톡 치기(짧게 누르기)로 나가는 기본 세기. 음수면 바꾸지 않는다.
func _quick_kick_power() -> float:
	return -1.0

## 시작할 때의 접촉 위치. null 이면 입력 처리기 기본값을 쓴다.
func _initial_contact() -> Variant:
	return null

## 훈련 기록에 남는 이름
func _history_name() -> String:
	return "3D 훈련"

## GameState.can_train()에 전달할 정식 훈련 목록 이름.
## 화면/기록용 _history_name()과 달라도 되도록 분리한다.
func _training_name() -> String:
	return _history_name()

func _history_category() -> String:
	return "훈련"

## 종목별 보조 성장 능력치. 각 훈련 화면에서 필요하면 재정의한다.
func _secondary_growth_stat_key() -> String:
	match _history_name():
		"드리블 3D":
			return "ball_control"
		"크로스 3D":
			return "passing"
		"근력(스테미너)":
			return "jumping"
	return "shooting"

## 종목별 추가 성장 능력치. ratio는 주 능력치 성장 XP 대비 비율이다.
func _additional_growth_plan() -> Array:
	match _history_name():
		"골 결정력 3D":
			return [{"key": "positioning", "ratio": 0.35}, {"key": "heading", "ratio": 0.20}]
		"프리킥":
			return [{"key": "shot_power", "ratio": 0.35}, {"key": "shooting", "ratio": 0.20}]
		"중거리 슛 3D":
			return [{"key": "shot_power", "ratio": 0.35}, {"key": "finishing", "ratio": 0.20}]
		"드리블 3D":
			return [{"key": "passing", "ratio": 0.35}, {"key": "short_passing", "ratio": 0.20}, {"key": "long_passing", "ratio": 0.15}, {"key": "agility", "ratio": 0.15}]
		"크로스 3D":
			return [{"key": "short_passing", "ratio": 0.35}, {"key": "long_passing", "ratio": 0.30}, {"key": "vision", "ratio": 0.20}, {"key": "curve", "ratio": 0.15}]
		"근력(스테미너)":
			return [{"key": "stamina", "ratio": 0.35}]
		_:
			return []

## 훈련별 주/부/추가 능력치에 성장 XP를 적립하고 공통 저장 절차를 사용한다.
func _apply_career_reward(grade: String, score: int, xp: int, stat_key: String, result_data: Dictionary) -> bool:
	var primary_xp := roundi(_as_float(xp) * 0.25)
	var secondary_key := _secondary_growth_stat_key()
	var secondary_xp := roundi(_as_float(primary_xp) * 0.60) if not secondary_key.is_empty() and secondary_key != stat_key else 0
	var additional_growths: Array = []
	for item in _additional_growth_plan():
		var extra_key := str(item.get("key", ""))
		var extra_xp := roundi(_as_float(primary_xp) * _as_float(item.get("ratio", 0.0)))
		if not extra_key.is_empty() and extra_xp > 0:
			additional_growths.append({"key": extra_key, "xp": extra_xp})
	var reward := GameState.complete_training_reward(
		xp, stat_key, primary_xp, secondary_key, secondary_xp, FITNESS_COST,
		{
			"category": _history_category(),
			"training": _history_name(),
			"training_id": str(result_data.get("training_id", "")),
			"stat_key": stat_key,
			"score": score,
			"grade": grade,
			"xp": xp,
			"attempts": int(result_data.get("attempts", result_data.get("shots", 0))),
			"goals": int(result_data.get("goals", 0)),
			"successes": int(result_data.get("successes", result_data.get("goals", result_data.get("hits", 0)))),
			"misses": int(result_data.get("misses", 0)),
			"accuracy_percent": _as_float(result_data.get("accuracy_percent", 0.0)),
			"result_data": result_data.duplicate(true)
		},
		additional_growths
	)
	if not bool(reward.get("success", false)):
		push_error("훈련 보상 처리 실패: " + str(reward.get("reason", "알 수 없는 오류")))
		last_growth_summary = {}
		return false
	last_growth_summary = reward.get("growth", {})
	return true

func _result_text(_grade: String, _final_score: int, _xp: int, _result_data: Dictionary) -> String:
	return "훈련 결과"

# ── 화면 구성 ──────────────────────────────────────────────────────
func build_screen() -> void:
	var player: Dictionary = GameState.get_player()
	var availability := GameState.can_train(_training_name())
	if not bool(availability.get("success", false)):
		_build_blocked_screen(str(availability.get("reason", "훈련할 수 없습니다.")))
		return
	if GameState.get_training_points() < FITNESS_COST:
		_build_blocked_screen("훈련 포인트가 부족합니다. 훈련에는 5P가 필요합니다.")
		return
	# 훈련 중에는 공용 화면 틀(제목/여백)을 쓰지 않고 3D 화면을 전체에 채운다.
	var shell := get_node_or_null("ScreenShell") as Control
	if shell:
		shell.visible = false
	_build_stage()

func _exit_tree() -> void:
	# 훈련 화면을 벗어나면 다른 씬에서 전역 설정 버튼을 다시 표시한다.
	AudioSettings.install_settings_button()

func _build_blocked_screen(message: String) -> void:
	var root := make_root()
	add_title(root, _title_text(), _subtitle_text())
	add_label(root, message, 18, GOLD)
	add_button(root, "훈련 목록으로", func(): SceneRouter.go("res://scenes/training.tscn"), true)

func _build_stage() -> void:
	# 훈련 상단 HUD 안에 설정 버튼이 있으므로 전역 버튼은 숨긴다.
	AudioSettings.hide_settings_button()
	stage = Control.new()
	stage.name = "Stage"
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.04, 0.07, 0.09, 1.0)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(backdrop)

	# 3D 화면: 화면 전체
	viewport_frame = Control.new()
	viewport_frame.name = "ViewportFrame"
	viewport_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(viewport_frame)
	viewport_container = SubViewportContainer.new()
	viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_container.stretch = true
	viewport_container.stretch_shrink = RENDER_SHRINK
	viewport_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport_frame.add_child(viewport_container)
	viewport_3d = SubViewport.new()
	viewport_3d.size = Vector2i(roundi(get_viewport_rect().size.x), roundi(get_viewport_rect().size.y))
	viewport_3d.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport_container.add_child(viewport_3d)
	viewport_frame.resized.connect(_sync_training_viewport_size)
	call_deferred("_sync_training_viewport_size")

	active_training = _world_scene().instantiate() as BaseTraining25D
	_configure_camera(active_training)
	active_training.training_ended.connect(_on_training_ended)
	active_training.hud_updated.connect(_on_hud_updated)
	active_training.event_popup_requested.connect(_on_event_popup_requested)
	active_training.event_popup_closed.connect(_on_event_popup_closed)
	viewport_3d.add_child(active_training)
	var active_player: Dictionary = GameState.get_player()
	var active_stats: Dictionary = active_player.get("stats", {})
	var training_attributes: Dictionary = _kicker_attributes(active_stats).duplicate(true)
	_apply_training_skill_attributes(training_attributes, active_player)
	active_training.player.kick_handler.set_kicker_attributes(training_attributes)

	_apply_sky()
	_make_player_translucent()

	hud = HUD_SCRIPT.new() as FC26FreeKickHUD
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_frame.add_child(hud)
	hud.compact_mode = true
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bind_hud()

	# 빈 화면 드래그 = 조준 (패드/버튼보다 아래 레이어)
	aim_layer = AIM_LAYER_SCRIPT.new()
	aim_layer.name = "AimLayer"
	aim_layer.dragged.connect(_on_aim_dragged)
	stage.add_child(aim_layer)

	# 패드/상단 정보: 노치·제스처 영역을 피하도록 안전 영역 안에 둔다.
	var safe := MarginContainer.new()
	safe.name = "SafeOverlay"
	safe.set_script(SAFE_AREA_SCRIPT)
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(safe)
	var overlay := Control.new()
	overlay.name = "Overlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# MarginContainer 자식은 EXPAND 플래그가 없으면 최소 크기(0x0)로 배치될 수 있다.
	# 이 경우 상단 점수/상태와 하단 조작 패드가 모두 화면 밖이 아닌 0 크기 영역에 생성된다.
	overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
	safe.add_child(overlay)

	_build_top_bar(overlay)
	_build_pads(overlay)
	_build_result_panel(overlay)
	_build_event_popup()
	_connect_handler_signals()
	_after_stage_built()

func _make_player_translucent() -> void:
	var body_mesh := active_training.player.get_node_or_null("BodyMesh") as MeshInstance3D
	if body_mesh == null:
		return
	var material := body_mesh.get_active_material(0)
	if material is BaseMaterial3D:
		# 공용 재질을 건드리지 않도록 복제해서 이 선수에게만 적용한다.
		var ghost := (material as BaseMaterial3D).duplicate() as BaseMaterial3D
		ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var color := ghost.albedo_color
		color.a = PLAYER_ALPHA
		ghost.albedo_color = color
		body_mesh.material_override = ghost

## 공용 월드의 단색 배경을 하늘 그라데이션으로 바꾼다. 환경 리소스는 다른 훈련과 공유되므로 복제해서 쓴다.
func _apply_sky() -> void:
	var world_env := active_training.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env == null or world_env.environment == null:
		return
	var env := world_env.environment.duplicate() as Environment
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.36, 0.70)
	sky_material.sky_horizon_color = Color(0.64, 0.82, 0.96)
	sky_material.ground_horizon_color = Color(0.20, 0.56, 0.34)
	sky_material.ground_bottom_color = Color(0.16, 0.46, 0.28)
	var sky := Sky.new()
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	world_env.environment = env

func _sync_training_viewport_size() -> void:
	MOBILE_LAYOUT.sync_subviewport(viewport_frame, viewport_3d)

func _overlay_box(alpha: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.06, 0.08, alpha)
	box.set_corner_radius_all(22)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	return box

func _outline(label: Label) -> void:
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("outline_size", 8)

func _build_top_bar(overlay: Control) -> void:
	var top := TRAINING_TOP_HUD_SCENE.instantiate() as VBoxContainer
	top.name = "TopBox"
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(top)

	var back: Button = top.get_node("Bar/Row/BackButton")
	back.text = "훈련 포기"
	back.pressed.connect(request_training_abandon)
	score_label = top.get_node("Bar/Row/ScoreLabel") as Label
	combo_label = top.get_node("Bar/Row/ComboLabel") as Label
	combo_label.visible = _uses_combo()
	time_label = top.get_node("Bar/Row/TimeLabel") as Label
	var settings_button := top.get_node("Bar/Row/SettingsButton") as Button
	settings_button.pressed.connect(func(): AudioSettings.open_settings())
	status_label = top.get_node("StatusLabel") as Label

	_build_setup_controls(top.get_node("SetupControls") as VBoxContainer)
	_outline(status_label)


func _stat_label(parent: Node, text: String, color: Color) -> Label:
	var label := add_label(parent, text, 17, color)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

## 컨트롤을 아래쪽 모서리에 붙인다(크기는 자식의 최소 크기로 결정, 위/안쪽으로 자란다).
func _pin_bottom(control: Control, right_side: bool) -> void:
	var anchor_x := 1.0 if right_side else 0.0
	control.anchor_left = anchor_x
	control.anchor_right = anchor_x
	control.anchor_top = 1.0
	control.anchor_bottom = 1.0
	control.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right_side else Control.GROW_DIRECTION_END
	control.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var x := -PAD_MARGIN if right_side else PAD_MARGIN
	control.offset_left = x
	control.offset_right = x
	control.offset_top = -PAD_MARGIN
	control.offset_bottom = -PAD_MARGIN

func _build_pads(overlay: Control) -> void:
	# 프리킥 조작부는 별도 PackedScene으로 관리해 에디터에서 위치·크기·이미지를 조정한다.
	pads_root = TOUCH_CONTROLS_SCENE.instantiate() as Control
	pads_root.name = "Pads"
	overlay.add_child(pads_root)

	impact_pad = pads_root.get_node_or_null("ImpactPad") as Control
	# 새 UI는 ShootButton이 루트에 있고, 구형 UI는 RightPads 아래에 있을 수 있다.
	charge_button = pads_root.get_node_or_null("ShootButton") as Control
	if not is_instance_valid(charge_button):
		charge_button = pads_root.get_node_or_null("RightPads/ShootButton") as Control

	if not is_instance_valid(impact_pad):
		push_error("[TOUCH-UI] ImpactPad 노드를 찾을 수 없습니다: " + str(pads_root.get_path()))
		return
	if not is_instance_valid(charge_button):
		push_error("[TOUCH-UI] ShootButton 노드를 찾을 수 없습니다: " + str(pads_root.get_path()))
		return

	impact_pad.contact_changed.connect(_on_impact_changed)
	charge_button.pressed_down.connect(_on_charge_down)
	charge_button.released.connect(_on_charge_up)

func _build_result_panel(overlay: Control) -> void:
	var holder := CenterContainer.new()
	holder.name = "ResultHolder"
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(holder)
	var panel := PanelContainer.new()
	panel.visible = false
	panel.custom_minimum_size = Vector2(880, 0)
	panel.add_theme_stylebox_override("panel", _overlay_box(0.9))
	holder.add_child(panel)
	result_panel = panel
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	panel.add_child(content)
	result_label = add_label(content, "훈련 결과", 20, GOLD)
	retry_button = add_button(content, "다시 훈련", _retry_training, true)
	add_button(content, "훈련 목록으로", func(): SceneRouter.go("res://scenes/training.tscn"))

func _connect_handler_signals() -> void:
	var handler: KickInput25D = active_training.player.kick_handler
	# 공은 항상 땅에 놓고 찬다. 높이는 슈팅 세기(충전량)와 접촉점으로만 정해진다.
	handler.set_ball_height_mode("ground")
	handler.charging_updated.connect(_on_charging_updated)
	if _quick_kick_power() > 0.0:
		handler.quick_kick_power = _quick_kick_power()
	var initial: Variant = _initial_contact()
	if initial is Vector2:
		hud.set_contact_point((initial as Vector2).x, (initial as Vector2).y)
	impact_pad.set_contact(Vector2(handler.spin_sign, handler.contact_y_norm))
	
# ── 패드 입력 처리 ─────────────────────────────────────────────────
## 현재 조준의 월드 각도(0 = -z 방향).
func _aim_world_angle(handler: KickInput25D) -> float:
	var dir := handler.compute_aim_direction_xz()
	return atan2(dir.x, -dir.z)

func _handler() -> KickInput25D:
	if is_instance_valid(active_training) and active_training.player:
		return active_training.player.kick_handler
	return null

func _on_impact_changed(x: float, y: float) -> void:
	# 노란색 점의 현재 좌표를 HUD/킥 입력기에 반영한 직후 같은 좌표로 구질 문구도 갱신한다.
	if is_instance_valid(hud):
		hud.set_contact_point(x, y)

## 빈 화면을 좌우로 끄는 만큼 조준 방향을 돌린다(모든 방향, 한 바퀴를 넘으면 이어진다).
func _on_aim_dragged(delta_x: float) -> void:
	var handler := _handler()
	if handler == null:
		return
	var angle := wrapf(_aim_world_angle(handler) + delta_x * AIM_RADIANS_PER_PIXEL, -PI, PI)
	handler.set_aim_direction(Vector3(sin(angle), 0.0, -cos(angle)))

## 슈팅 버튼: 누르는 동안 "kick" 입력을 유지한다. 충전/발사 판정은 KickInput25D 가 키보드와 똑같이 처리한다.
func _on_charge_down() -> void:
	if is_instance_valid(active_training) and active_training.is_running and not result_shown:
		charge_active = true
		Input.action_press("kick")

func _on_charge_up() -> void:
	if charge_active:
		charge_active = false
		Input.action_release("kick")
		_ensure_shot_after_release.call_deferred()

## KickInput25D 는 "이번 프레임에 막 뗐는가"로 발사를 판정한다. 프레임 순서 차이로 그 신호를 놓쳐
## 충전 상태가 남았다면(손가락은 이미 뗌) 다음 프레임 시작에 같은 규칙으로 직접 발사한다.
func _ensure_shot_after_release() -> void:
	await get_tree().process_frame
	var handler := _handler()
	if handler == null or not handler.is_charging or Input.is_action_pressed("kick"):
		return
	handler.fire_quick_kick(handler.current_power)

func _on_charging_updated(power: float, _foot: String, _spin: float, _height: String, _preview: String) -> void:
	if is_instance_valid(charge_button):
		charge_button.set_power(power)

func _process(_delta: float) -> void:
	var handler := _handler()
	if handler == null or not is_instance_valid(impact_pad):
		return
	# 키보드 등 다른 경로로 바뀐 값도 공 주변 임팩트 UI에 표시한다.
	impact_pad.set_contact(Vector2(handler.spin_sign, handler.contact_y_norm))

func _set_pads_visible(value: bool) -> void:
	if not is_instance_valid(pads_root):
		return
	if not value:
		for pad in [impact_pad, charge_button]:
			if is_instance_valid(pad):
				pad.release_pad()
	pads_root.visible = value
	for control in extra_controls:
		if is_instance_valid(control):
			control.visible = value
	if is_instance_valid(aim_layer):
		aim_layer.pad_enabled = value

func _build_event_popup() -> void:
	# CanvasLayer와 모달 팝업 배치는 전용 씬에서 관리한다.
	event_popup_layer = TRAINING_EVENT_POPUP_SCENE.instantiate() as CanvasLayer
	event_popup_layer.name = "TrainingEventPopupLayer"
	add_child(event_popup_layer)
	event_overlay = event_popup_layer.get_node("TrainingEventPopupOverlay") as ColorRect
	event_title_label = event_popup_layer.get_node("TrainingEventPopupOverlay/Center/Panel/Content/Title") as Label
	event_message_label = event_popup_layer.get_node("TrainingEventPopupOverlay/Center/Panel/Content/Message") as Label
	event_confirm_button = event_popup_layer.get_node("TrainingEventPopupOverlay/Center/Panel/Content/ConfirmButton") as Button
	var panel := event_popup_layer.get_node("TrainingEventPopupOverlay/Center/Panel") as PanelContainer
	panel.custom_minimum_size.x = minf(560.0, get_viewport_rect().size.x * 0.88)
	event_confirm_button.pressed.connect(_close_event_popup)


func _on_event_popup_requested(title_text: String, message_text: String, duration: float) -> void:
	if not is_instance_valid(event_overlay) or not is_instance_valid(event_title_label) or not is_instance_valid(event_message_label):
		push_error("훈련 이벤트 팝업 UI가 생성되지 않았습니다.")
		return
	event_title_label.text = title_text
	event_message_label.text = "%s\n\n%d초 후 자동으로 다음 훈련을 진행합니다." % [message_text, ceili(duration)]
	event_overlay.visible = true
	event_overlay.show()
	event_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	event_overlay.queue_redraw()
	# UI 레이아웃이 끝난 프레임에 최상위 모달을 다시 보장한다.
	event_overlay.move_to_front()
	event_confirm_button.call_deferred("grab_focus")
	_set_pads_visible(false)

func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(event_overlay) and event_overlay.visible:
		get_viewport().set_input_as_handled()

func _close_event_popup() -> void:
	if is_instance_valid(active_training):
		active_training.close_training_event()

func _on_event_popup_closed() -> void:
	if is_instance_valid(event_overlay):
		event_overlay.visible = false
	if not result_shown:
		_set_pads_visible(true)

func _on_hud_updated(score: int, combo: int, time_left: float, _info_text: String) -> void:
	if score_label:
		score_label.text = "총 누적 점수  %d" % score
	if combo_label:
		combo_label.text = "콤보 x%d" % combo
	if time_label:
		time_label.text = "%.1f초" % time_left
	# 훈련별 성공/실패/조작 안내 문구는 공통 상단 HUD에서 숨기고 누적 점수를 중심으로 표시한다.
	if status_label:
		status_label.visible = false

func _on_training_ended(grade: String, final_score: int, xp: int, stat_key: String, result_data: Dictionary) -> void:
	if result_shown:
		return
	result_shown = true
	if not _apply_career_reward(grade, final_score, xp, stat_key, result_data):
		_set_pads_visible(false)
		result_panel.visible = true
		result_label.text = "보상 저장에 실패했습니다.\n커리어 데이터가 변경되지 않았습니다.\n훈련 목록으로 돌아가 다시 확인해 주세요."
		return
	_set_pads_visible(false)
	if is_instance_valid(retry_button):
		retry_button.disabled = true
		retry_button.text = "이번 주 동일 훈련 완료"
	result_panel.visible = true
	var growth_lines: Array[String] = []
	for gain in last_growth_summary.get("gains", []):
		growth_lines.append("%s +%.2f (현재 %.2f)" % [
			str(gain.get("label", gain.get("key", "능력치"))),
			float(gain.get("amount", 0.0)),
			float(gain.get("value", 0.0))
		])
	var growth_text := "능력치 상승: " + (" / ".join(PackedStringArray(growth_lines)) if not growth_lines.is_empty() else "아직 수치 상승 전")
	var progress_lines: Array[String] = []
	for entry in last_growth_summary.get("growth_entries", []):
		var entry_key := str(entry.get("key", ""))
		progress_lines.append("%s EXP +%d" % [str(GameData.STAT_LABELS.get(entry_key, entry_key)), int(entry.get("xp", 0))])
	if not progress_lines.is_empty():
		growth_text += "\n성장 EXP 적립: " + " / ".join(PackedStringArray(progress_lines))
	growth_text += "\n성장 EXP 총합 +%d" % int(last_growth_summary.get("stat_xp_earned", 0))
	result_label.text = _result_text(grade, final_score, xp, result_data) + "\n" + growth_text

func _retry_training() -> void:
	var availability := GameState.can_train(_training_name())
	var player: Dictionary = GameState.get_player()
	if not bool(availability.get("success", false)):
		result_label.text = str(availability.get("reason", "훈련할 수 없습니다."))
		return
	if int(player.get("training_points", GameState.TRAINING_POINTS_START)) < FITNESS_COST:
		result_label.text = "훈련 포인트가 부족합니다.\n훈련 목록으로 돌아가세요."
		return
	# 종료 직전의 터치/충전 입력 상태가 남아 있으면 새 세션의 패드가
	# 화면에는 보여도 입력을 받지 못할 수 있으므로, 먼저 모든 입력을 해제한다.
	charge_active = false
	Input.action_release("kick")
	if is_instance_valid(impact_pad):
		impact_pad.release_pad()
		impact_pad.pad_enabled = true
	if is_instance_valid(charge_button):
		charge_button.release_pad()
		charge_button.pad_enabled = true

	result_shown = false
	result_panel.visible = false

	# 훈련 월드와 KickInput25D를 먼저 재시작한 뒤 조작 UI를 다시 활성화한다.
	active_training.start_training()
	var handler := _handler()
	if handler:
		handler.set_input_blocked(false)
		handler.is_charging = false
		handler.current_power = 0.0
	_set_pads_visible(true)

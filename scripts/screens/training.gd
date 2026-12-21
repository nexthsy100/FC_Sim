extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

# Names and targets are checked against FC's TrainingManager and FC_Sim's
# frozen CareerProfile attribute contract. Volley training is intentionally absent.
const TRAINING_CATALOG: Array[Dictionary] = [
	{"name":"골 결정력", "description":"골문 앞에서 마무리하는 슈팅 훈련", "targets":[{"key":"finishing","label":"골 결정력"},{"key":"positioning","label":"위치 선정"},{"key":"heading","label":"헤더"}]},
	{"name":"프리킥", "description":"세트피스 정확도와 킥 기술 훈련", "targets":[]},
	{"name":"중거리 슈팅", "description":"페널티 박스 바깥에서 시도하는 슈팅 훈련", "targets":[{"key":"finishing","label":"골 결정력"}]},
	{"name":"드리블", "description":"볼 운반과 개인 돌파 기술 훈련", "targets":[]},
	{"name":"크로스", "description":"측면에서 정확한 패스를 전달하는 훈련", "targets":[{"key":"passing","label":"패스"},{"key":"vision","label":"시야"}]},
	{"name":"스피드", "description":"가속과 최고 속도를 높이기 위한 훈련", "targets":[{"key":"acceleration","label":"가속력"},{"key":"stamina","label":"지구력"}]},
	{"name":"근력(스테미너)", "description":"근력과 경기 지속 능력을 위한 피지컬 훈련", "targets":[{"key":"strength","label":"몸싸움"},{"key":"stamina","label":"지구력"}]}
]

var _profile: Dictionary = {}
var _native_id: int = 0
var _growth: Dictionary = {}

func _ready() -> void:
	if not CareerProfile.has_profile():
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_native_id = int(_profile.get("native_id", 0))
	if not PlayerCareerGrowth.loaded or _native_id <= 0:
		push_error("[TrainingUI] Career growth data is not ready.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/career_lobby.tscn")
		return
	_growth = PlayerCareerGrowth.get_growth_state(_native_id)
	_build_screen()
	VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back"), true)
	print("[TrainingUI] TRAINING_SCREEN_READY native_id=", _native_id,
		" catalog=", TRAINING_CATALOG.size(),
		" recorded_sessions=", int(_growth.get("training_sessions", 0)),
		" volley_excluded=true")

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 82)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var title := Label.new()
	title.text = "개인 훈련"
	title.add_theme_font_size_override("font_size", 30)
	root.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "%s 선수의 훈련 분야와 누적 성장 기록" % str(_profile.get("name", "선수"))
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", Color("#a9bdce"))
	root.add_child(subtitle)

	var summary := PanelContainer.new()
	VISUAL_THEME.apply_panel(summary)
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 12)
	summary.add_child(summary_row)
	var sessions := Label.new()
	sessions.text = "완료 훈련  %d회" % int(_growth.get("training_sessions", 0))
	sessions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sessions.add_theme_font_size_override("font_size", 17)
	summary_row.add_child(sessions)
	var total_xp := _get_total_xp()
	var xp_label := Label.new()
	xp_label.text = "누적 성장 XP  %d" % total_xp
	xp_label.add_theme_font_size_override("font_size", 17)
	xp_label.add_theme_color_override("font_color", Color("#8fcca9"))
	summary_row.add_child(xp_label)
	root.add_child(summary)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	for item in TRAINING_CATALOG:
		list.add_child(_build_training_card(item))

	var notice := Label.new()
	notice.text = "현재 단계: 훈련 분야 및 성장 기록 화면 이식. 실제 조작형 훈련과 보상 연결은 다음 단계에서 FC 원본의 결과 처리 규칙을 검증한 뒤 연결합니다. 표시된 XP는 누적 기록이며 원본 능력치나 경기 능력치를 직접 변경하지 않습니다."
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_font_size_override("font_size", 13)
	notice.add_theme_color_override("font_color", Color("#d7b66b"))
	root.add_child(notice)

func _build_training_card(item: Dictionary) -> Control:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	panel.add_child(column)

	var heading := HBoxContainer.new()
	column.add_child(heading)
	var name_label := Label.new()
	name_label.text = str(item.get("name", "훈련"))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 19)
	heading.add_child(name_label)
	var state_label := Label.new()
	state_label.text = "누적 XP %d" % _get_training_xp(item)
	state_label.add_theme_font_size_override("font_size", 14)
	state_label.add_theme_color_override("font_color", Color("#8fcca9"))
	heading.add_child(state_label)

	var description := Label.new()
	description.text = str(item.get("description", ""))
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_size_override("font_size", 14)
	description.add_theme_color_override("font_color", Color("#a9bdce"))
	column.add_child(description)

	var targets: Array[String] = []
	var target_items: Array = item.get("targets", [])
	for target in target_items:
		if not target is Dictionary:
			continue
		var key := str(target.get("key", ""))
		var label := str(target.get("label", key))
		var base_value := _get_source_attribute(key)
		var xp_value := PlayerCareerGrowth.get_attribute_xp(_native_id, key)
		targets.append("%s  기본 %d  ·  성장 XP %d" % [label, base_value, xp_value])
	if targets.is_empty():
		targets.append("성장 능력치 연결 대기 · 원본 능력치 키와의 매핑 검증 필요")
	var target_label := Label.new()
	target_label.text = "\n".join(targets)
	target_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	target_label.add_theme_font_size_override("font_size", 13)
	column.add_child(target_label)
	return panel

func _get_source_attribute(key: String) -> int:
	var source: Dictionary = _profile.get("source_attributes", {})
	for group_name in ["technical", "mental", "physical", "goalkeeping"]:
		var group: Variant = source.get(group_name, {})
		if group is Dictionary and group.has(key):
			return int(group.get(key, 0))
	return 0

func _get_training_xp(item: Dictionary) -> int:
	var total := 0
	var targets: Array = item.get("targets", [])
	for target in targets:
		if target is Dictionary:
			total += PlayerCareerGrowth.get_attribute_xp(_native_id, str(target.get("key", "")))
	return total

func _get_total_xp() -> int:
	var total := 0
	var raw_xp: Variant = _growth.get("attribute_xp", {})
	if raw_xp is Dictionary:
		for value in raw_xp.values():
			total += int(value)
	return total

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

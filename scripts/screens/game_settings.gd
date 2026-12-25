extends Control

var _shot_slider: HSlider
var _shot_value: Label
var _status: Label


func _ready() -> void:
	_build_screen()


func _build_screen() -> void:
	var background := ColorRect.new()
	background.color = Color("#101923")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	layout.add_child(header)
	var back := Button.new()
	back.text = "뒤로"
	back.custom_minimum_size = Vector2(104, 56)
	back.pressed.connect(_go_back)
	header.add_child(back)
	var heading := Label.new()
	heading.text = "게임 설정"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 28)
	header.add_child(heading)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 104
	header.add_child(spacer)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(tabs)
	tabs.add_child(_build_general_tab())
	tabs.add_child(_build_match_balance_tab())
	tabs.set_tab_title(0, "일반")
	tabs.set_tab_title(1, "경기 밸런스")
	tabs.current_tab = 1


func _build_general_tab() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "화면 및 기본 설정"
	title.add_theme_font_size_override("font_size", 22)
	page.add_child(title)
	var note := Label.new()
	note.text = "화면 방향: 세로\n기준 해상도: 1080 × 2340\n\n경기 밸런스는 별도 탭에서 조절합니다."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(note)
	return page


func _build_match_balance_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 16)
	scroll.add_child(page)

	var intro := Label.new()
	intro.text = "실제 경기 판정식에 연결된 조절값과 엔진 내부 보정값을 구분해 표시합니다. 변경값은 저장되며 다음 라이브 경기 시작 시 적용됩니다."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(intro)

	var section := Label.new()
	section.text = "슈팅 판단"
	section.add_theme_font_size_override("font_size", 22)
	page.add_child(section)

	var shot_title := Label.new()
	shot_title.text = "슈팅 선택 기준값"
	shot_title.add_theme_font_size_override("font_size", 18)
	page.add_child(shot_title)

	var explanation := Label.new()
	explanation.text = "선수의 슈팅 의향(Appetite)과 비교하는 기준선입니다. 낮추면 슈팅 선택이 쉬워져 시도 횟수가 늘고, 높이면 패스·드리블을 더 선택합니다. 슈팅 정확도나 골키퍼 선방률을 직접 바꾸지는 않습니다."
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(explanation)

	var value_row := HBoxContainer.new()
	page.add_child(value_row)
	var min_label := Label.new()
	min_label.text = "0.500"
	value_row.add_child(min_label)
	_shot_slider = HSlider.new()
	_shot_slider.min_value = MatchBalanceSettings.MIN_SHOT_BAR_BASE
	_shot_slider.max_value = MatchBalanceSettings.MAX_SHOT_BAR_BASE
	_shot_slider.step = 0.005
	_shot_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shot_slider.value = MatchBalanceSettings.get_shot_bar_base()
	value_row.add_child(_shot_slider)
	var max_label := Label.new()
	max_label.text = "1.200"
	value_row.add_child(max_label)

	_shot_value = Label.new()
	_shot_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shot_value.add_theme_font_size_override("font_size", 25)
	page.add_child(_shot_value)
	_update_shot_value(_shot_slider.value)
	_shot_slider.value_changed.connect(_on_shot_bar_changed)

	var defaults := Label.new()
	defaults.text = "기본값: 0.820  ·  조절 범위: 0.500 ~ 1.200  ·  간격: 0.005"
	defaults.add_theme_color_override("font_color", Color("#aab8c5"))
	page.add_child(defaults)

	var reset := Button.new()
	reset.text = "기본값 0.820으로 초기화"
	reset.custom_minimum_size.y = 54
	reset.pressed.connect(_reset_shot_bar)
	page.add_child(reset)

	_status = Label.new()
	_status.text = "현재 저장값은 다음 라이브 경기 시작 시 적용됩니다."
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#8fd3a8"))
	page.add_child(_status)

	var fixed_title := Label.new()
	fixed_title.text = "엔진 내부 보정값 · 직접 조절 불가"
	fixed_title.add_theme_font_size_override("font_size", 20)
	page.add_child(fixed_title)

	_add_read_only_row(page, "장거리 슈팅 완화", "0.140", "거리 증가에 따라 슈팅 기준선을 낮추는 보정량입니다. 장거리 슈팅 판단에 영향을 줍니다.")
	_add_read_only_row(page, "슈팅 기준선 하한", "0.200", "거리 보정이 적용된 뒤 기준선이 내려갈 수 있는 최소값입니다.")
	_add_read_only_row(page, "보정 기준점", "0.520", "거리 완화·분산·하한 보정의 기준점입니다. 기준값과 함께 변경하면 거리별 슈팅 비율이 달라질 수 있습니다.")
	_add_read_only_row(page, "첫 터치 부담", "0.800", "공을 받은 직후의 불안정한 상황에서 슈팅 의향에 반영되는 부담값입니다.")
	_add_read_only_row(page, "볼 경합 중 신체 균형 부담", "0.450", "선수가 균형을 잃거나 뻗는 동작에서 슈팅 의향을 낮추는 계수입니다.")
	_add_read_only_row(page, "선수단 수준 보정 기울기", "0.000", "현재 엔진 기본값은 0으로 비활성화되어 있습니다. 별도 재보정 없이 활성화하지 않습니다.")

	var other_title := Label.new()
	other_title.text = "그 외 경기 영역"
	other_title.add_theme_font_size_override("font_size", 20)
	page.add_child(other_title)
	var other_note := Label.new()
	other_note.text = "패스·드리블·공격 움직임·수비 압박·태클·골키퍼·재시작·이동/정체 판정은 여러 함수와 선수 능력치, 전술, 상황값이 함께 관여합니다. 독립된 단일 계수로 확인되지 않은 내부 상수를 임의로 설정값으로 노출하지 않았습니다. 해당 항목은 판정 경로와 실제 영향 로그를 확인한 뒤 별도 조절값으로 연결해야 합니다. 상세 소스 목록: docs/MATCH_BALANCE_AUDIT.md"
	other_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(other_note)
	return scroll


func _add_read_only_row(parent: VBoxContainer, title_text: String, value_text: String, description: String) -> void:
	var card := PanelContainer.new()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	card.add_child(body)
	var heading := HBoxContainer.new()
	body.add_child(heading)
	var title := Label.new()
	title.text = title_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var value := Label.new()
	value.text = value_text
	value.add_theme_color_override("font_color", Color("#f2c879"))
	heading.add_child(value)
	var detail := Label.new()
	detail.text = description
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_theme_color_override("font_color", Color("#aab8c5"))
	body.add_child(detail)
	parent.add_child(card)


func _on_shot_bar_changed(value: float) -> void:
	_update_shot_value(value)
	if MatchBalanceSettings.set_shot_bar_base(value):
		_status.text = "저장 완료 · %.3f · 다음 라이브 경기 시작 시 적용" % value
	else:
		_status.text = "저장 실패 · 설정 파일을 확인하세요."


func _update_shot_value(value: float) -> void:
	if is_instance_valid(_shot_value):
		_shot_value.text = "현재 설정값  %.3f" % value


func _reset_shot_bar() -> void:
	_shot_slider.value = MatchBalanceSettings.DEFAULT_SHOT_BAR_BASE


func _go_back() -> void:
	var target := MatchBalanceSettings.return_scene_path
	if target.is_empty():
		target = "res://scenes/game_start.tscn"
	get_tree().change_scene_to_file(target)

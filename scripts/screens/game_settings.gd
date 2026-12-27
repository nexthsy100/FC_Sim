extends PopupPanel

@export var balance_editable := true
@export_multiline var balance_lock_message := "경기 중 변경이 불가능합니다. 밸런스 설정은 커리어 홈에서 변경해 주세요."

var _setting_controls: Dictionary = {}
var _status: Label


func _ready() -> void:
	size = Vector2i(920, 1600)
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
	back.text = "닫기"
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
	tabs.add_child(_build_sound_tab())
	tabs.add_child(_build_credits_tab())
	tabs.add_child(_build_match_balance_tab())
	tabs.set_tab_title(0, "사운드")
	tabs.set_tab_title(1, "크레딧")
	tabs.set_tab_title(2, "밸런스")
	tabs.current_tab = 2
	tabs.get_tab_bar().set_tab_disabled(2, not balance_editable)
	if not balance_editable:
		tabs.current_tab = 0
		var lock_note := Label.new()
		lock_note.name = "BalanceLockMessage"
		lock_note.text = balance_lock_message
		lock_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lock_note.add_theme_color_override("font_color", Color("#f2c879"))
		layout.add_child(lock_note)


func _build_sound_tab() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	var title := Label.new()
	title.text = "사운드 설정"
	title.add_theme_font_size_override("font_size", 22)
	page.add_child(title)
	var note := Label.new()
	note.text = "전체 게임 음량을 조절합니다. 변경 즉시 적용되며 저장됩니다."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(note)
	var volume_row := HBoxContainer.new()
	page.add_child(volume_row)
	var volume_title := Label.new()
	volume_title.text = "전체 음량"
	volume_title.custom_minimum_size.x = 150
	volume_row.add_child(volume_title)
	var volume := HSlider.new()
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.01
	volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume.value = _load_master_volume()
	_on_master_volume_changed(volume.value)
	volume.value_changed.connect(_on_master_volume_changed)
	volume_row.add_child(volume)
	var value_label := Label.new()
	value_label.text = "%d%%" % roundi(volume.value * 100.0)
	volume.value_changed.connect(func(value: float) -> void:
		value_label.text = "%d%%" % roundi(value * 100.0)
	)
	volume_row.add_child(value_label)
	var mute := CheckButton.new()
	mute.text = "전체 음소거"
	mute.button_pressed = _load_master_mute()
	AudioServer.set_bus_mute(0, mute.button_pressed)
	mute.toggled.connect(_on_master_mute_changed)
	page.add_child(mute)
	return page


func _load_master_volume() -> float:
	var config := ConfigFile.new()
	if config.load("user://game_audio.cfg") == OK:
		return clampf(float(config.get_value("audio", "master_volume", 1.0)), 0.0, 1.0)
	return 1.0


func _load_master_mute() -> bool:
	var config := ConfigFile.new()
	if config.load("user://game_audio.cfg") == OK:
		return bool(config.get_value("audio", "master_muted", false))
	return false


func _on_master_mute_changed(enabled: bool) -> void:
	AudioServer.set_bus_mute(0, enabled)
	var config := ConfigFile.new()
	config.load("user://game_audio.cfg")
	config.set_value("audio", "master_muted", enabled)
	var error := config.save("user://game_audio.cfg")
	if error != OK:
		push_warning("[GameSettings] AUDIO_MUTE_SAVE_FAILED error=%s" % error_string(error))


func _on_master_volume_changed(value: float) -> void:
	AudioServer.set_bus_volume_linear(0, value)
	var config := ConfigFile.new()
	config.set_value("audio", "master_volume", value)
	var error := config.save("user://game_audio.cfg")
	if error != OK:
		push_warning("[GameSettings] AUDIO_SAVE_FAILED error=%s" % error_string(error))


func _build_credits_tab() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "크레딧"
	title.add_theme_font_size_override("font_size", 22)
	page.add_child(title)
	var credits := Label.new()
	credits.text = "FC_Sim\n\n개발 및 기획: FC_Sim 프로젝트\n경기 엔진: Open Football 2.0.0\n엔진 및 리소스 라이선스는 각 원본 프로젝트의 고지 사항을 따릅니다."
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(credits)
	return page


func _build_match_balance_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 14)
	scroll.add_child(page)

	var intro := Label.new()
	intro.text = "아래 조절값은 다음 라이브 경기 시작부터 적용됩니다. 현재 경기에는 소급 적용되지 않습니다. 엔진 내부 보정값은 의미와 영향 확인을 위해 읽기 전용으로 표시합니다."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(intro)

	_add_section_title(page, "슈팅 선택")
	_add_balance_slider(page, "shot_bar_base", "슈팅 선택 기준값",
		"선수의 슈팅 의향(Appetite)과 비교하는 기준선입니다. 낮추면 슈팅 선택이 쉬워지고, 높이면 패스·드리블을 더 유지합니다. 슈팅 정확도·xG·골키퍼 선방률을 직접 바꾸지는 않습니다.")
	_add_balance_slider(page, "shot_settle_ms", "경기 초반 슈팅 안정화 시간",
		"경기 시작 후 이 시간 동안 슈팅 의향에 0.55에서 1.00까지 선형 보정이 적용됩니다. 시간을 줄이면 초반부터 슈팅을 더 적극적으로 선택하고, 0분이면 이 보정을 끕니다.")

	_add_section_title(page, "공격수 박스 움직임")
	_add_balance_slider(page, "box_approach", "박스 진입 시작 지점",
		"공격 전개가 어느 정도 진행됐을 때 박스 점유 선수가 자기 위치로 이동하기 시작할지 정합니다. 낮추면 더 이른 시점부터 박스 진입 준비를 합니다.")
	_add_balance_slider(page, "box_strike", "박스 위치 도달 지점",
		"공격 전개 중 박스 점유 선수가 마무리 위치에 도달하는 기준입니다. 낮추면 더 일찍 위치를 잡고, 높이면 더 늦게 진입합니다.")

	_add_section_title(page, "오프더볼 움직임 · 마킹")
	_add_balance_slider(page, "evasion_offset", "마킹 회피 최대 이동량",
		"공격수가 마커를 벗어나기 위해 기존 이동 목표에 더하는 최대 오프셋입니다. 낮추면 움직임이 얌전해지고, 높이면 마커와의 분리 움직임이 커집니다.")
	_add_balance_slider(page, "evasion_edge", "마커 경합 능력 차이 반영",
		"공격수의 오프더볼·가속·민첩성과 수비수의 위치선정·예측·집중력 차이를 움직임 경합에 반영하는 강도입니다. 높을수록 능력치 차이가 움직임 결과에 더 크게 반영됩니다.")
	_add_balance_slider(page, "marking_read_span", "수비수 마킹 예측 범위",
		"수비수가 공격수의 다음 움직임을 얼마나 앞서 또는 늦게 읽는지 결정하는 범위입니다. 높이면 예측 능력 차이에 따른 마킹 반응 차이가 커집니다.")

	var reset := Button.new()
	reset.text = "경기 밸런스 기본값 복원"
	reset.custom_minimum_size.y = 54
	reset.pressed.connect(_reset_all_settings)
	page.add_child(reset)

	_status = Label.new()
	_status.text = "설정은 저장되며 다음 라이브 경기 시작 시 엔진에 전달됩니다."
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#8fd3a8"))
	page.add_child(_status)

	_add_section_title(page, "슈팅 판정식 내부 보정값 · 읽기 전용")
	_add_read_only_row(page, "장거리 슈팅 완화", "0.140", "거리 증가에 따라 슈팅 기준선을 낮추는 보정량입니다. 거리별 슈팅 비율을 바꿉니다.")
	_add_read_only_row(page, "슈팅 기준선 하한", "0.200", "거리 완화가 적용된 뒤 기준선이 내려갈 수 있는 하한입니다.")
	_add_read_only_row(page, "보정 기준점", "0.520", "거리 완화·분산·하한 보정이 맞춰진 기준점입니다.")
	_add_read_only_row(page, "첫 터치 부담", "0.800", "공을 받은 직후 첫 터치 상황에서 슈팅 의향을 낮추는 계수입니다.")
	_add_read_only_row(page, "볼 경합 중 균형 부담", "0.450", "선수가 뻗거나 균형이 불안정한 상황에서 슈팅 의향을 낮춥니다.")
	_add_read_only_row(page, "선수단 수준 보정 기울기", "0.000", "현재 비활성화된 보정입니다. 기본값 0으로 유지합니다.")

	_add_section_title(page, "공격 전개 · 지원 위치 내부값")
	_add_read_only_row(page, "박스 내 움직임 주기", "4,000 ms", "공격수가 자기 구역 안에서 위치를 조정하는 움직임의 반복 주기입니다.")
	_add_read_only_row(page, "박스 내 이동량", "5.0 + 기술 × 9.0", "기본 이동량과 오프더볼 능력에 따라 박스 안에서 움직이는 폭이 달라집니다.")
	_add_read_only_row(page, "박스 정착 거리", "26.0 / 8.0", "공격 대기 단계와 크로스·패스 공격 단계의 감속 거리를 각각 정합니다.")
	_add_read_only_row(page, "박스 진입 전달 감지", "280.0 u / 0.35", "공이 골대에 가까우면서 충분한 속도로 이동할 때 공격수의 도착 동작을 활성화합니다.")
	_add_read_only_row(page, "지원 선수 거리", "76.0 ~ 160.0 u", "볼 소유자에게 패스 선택지를 제공하는 짧은 지원 위치의 거리 범위입니다.")
	_add_read_only_row(page, "지원 위치 가중치", "0.62 / 0.26 / 0.12", "선수 자신의 각도, 압박 수비수 반대 방향, 전진 방향을 조합해 지원 위치를 계산합니다.")
	_add_read_only_row(page, "공격 혼잡 판정", "반경 15.0 u · 6명", "15 유닛 안에 6명 이상 모이면 공격 공간을 혼잡한 구역으로 판단합니다.")

	_add_section_title(page, "수비 · 클리어링 내부값")
	_add_read_only_row(page, "수비 위협 탐색", "100.0 u", "수비수가 위험한 공격 움직임을 탐색하는 기본 범위입니다.")
	_add_read_only_row(page, "위험 침투 속도 기준", "0.40 u/tick", "수비수가 추적해야 할 위험한 침투 움직임을 구분합니다.")
	_add_read_only_row(page, "수비 관여 거리", "60.0 u", "수비수가 공격 위협에 직접 관여하는 거리 기준입니다.")
	_add_read_only_row(page, "커버·도움 탐색", "140.0 / 120.0 u", "수비수가 커버 위치와 동료 지원 대상을 찾는 거리입니다.")
	_add_read_only_row(page, "압박 협력 능력 폭", "0.40", "팀 압박 강도와 선수 teamwork 능력치를 결합해 개인의 압박 참여도를 최대 ±20% 조정합니다.")
	_add_read_only_row(page, "클리어링 위험 구역", "132.0 u", "자기 골대 앞 페널티 구역 깊이를 기준으로 급박한 걷어내기 판단에 사용합니다.")
	_add_read_only_row(page, "클리어링 출구 탐색", "220.0 u", "수비수가 걷어내기 대신 연결할 동료를 찾는 범위입니다.")
	_add_read_only_row(page, "클리어링 판단 계수", "0.40 + 기술 × 0.42", "상황 위험도와 수비 기술을 함께 사용해 걷어내기 여부를 판단합니다.")

	_add_section_title(page, "마킹 · 선수 능력 보정 내부값")
	_add_read_only_row(page, "마커 인식 반경", "60.0 u", "공격수를 마킹 중인 수비수를 판별하는 거리입니다.")
	_add_read_only_row(page, "더블 무브먼트 주기", "2,200 ms", "공격수가 짧게 보여준 뒤 반대 방향으로 빠지는 움직임의 반복 주기입니다.")
	_add_read_only_row(page, "체크 동작 비율", "0.35", "더블 무브먼트 주기 중 먼저 짧게 보여주는 구간의 비율입니다.")
	_add_read_only_row(page, "컨디션 기술 페널티", "최대 0.22", "컨디션 저하에 따른 기술 능력치 감소의 상한입니다.")
	_add_read_only_row(page, "컨디션 정신 페널티", "최대 0.18", "컨디션 저하에 따른 정신 능력치 감소의 상한입니다.")
	_add_read_only_row(page, "컨디션 폭발력 페널티", "최대 0.32", "컨디션 저하에 따른 폭발력 능력치 감소의 상한입니다.")
	_add_read_only_row(page, "컨디션 정상 기준", "0.80", "컨디션이 이 값 이상이면 피로 페널티가 시작되지 않습니다.")
	_add_read_only_row(page, "교체 선수 적응 시간", "240,000 ms", "교체 선수는 출전 직후 경기 템포 적응 페널티를 받고 4분에 걸쳐 정상화됩니다.")
	_add_read_only_row(page, "골키퍼 모집단 기준", "0.479", "골키퍼 복합 능력치 보정의 모집단 중심값입니다. 선방률을 직접 설정하는 값은 아닙니다.")

	_add_section_title(page, "패스 선택 내부값")
	_add_read_only_row(page, "일반 패스 후보 최소 점수", "0.150", "후보 패스가 선택 점수 비교에 들어가기 위한 최소 기준입니다.")
	_add_read_only_row(page, "패스 거리 구간", "8.0 / 18.0 / 30.0 u", "매우 가까움·가까움·중거리 패스 주변의 공간 압박을 구분하는 반경입니다.")
	_add_read_only_row(page, "롱패스 기준 거리", "240.0 u", "이 거리 이상을 롱패스 후보로 구분하는 기준입니다.")
	_add_read_only_row(page, "스루패스 기준선", "0.60 ± 0.30", "침투 패스의 주행 속도·공간·수비 경합 허가값을 합산하는 선택 기준입니다.")
	_add_read_only_row(page, "스루패스 최대 거리", "45 m", "스루패스 후보를 탐색하는 최대 거리입니다.")

	_add_section_title(page, "골키퍼 선방 · 처리 내부값")
	_add_read_only_row(page, "골키퍼 능력 보정", "0.510 + 능력 × 0.265", "골키퍼 능력치가 선방 확률에 반영되는 기본 범위입니다. 중앙값과 폭을 함께 보정해야 하므로 읽기 전용입니다.")
	_add_read_only_row(page, "선방 확률 제한", "0.080 ~ 0.920", "모델 계산 결과가 지나치게 낮거나 높아지는 것을 막는 하한·상한입니다.")
	_add_read_only_row(page, "슈팅 위치 기하 보정", "1.120 − 거리비² × 0.420", "골키퍼가 얼마나 뻗어야 하는지에 따라 선방 난도를 조절합니다.")
	_add_read_only_row(page, "캐치 기본값 · 난도", "0.710 · 1.300", "선방 후 공을 잡아내는 비율과 슈팅 속도·뻗기 난도의 영향을 계산합니다.")
	_add_read_only_row(page, "핸들링 기준 · 능력 폭", "0.530 · 1.100", "골키퍼 핸들링 능력치 차이가 캐치·흘림 결과에 반영되는 중심값과 폭입니다.")
	_add_read_only_row(page, "안전한 쳐내기 비율", "0.680", "잡지 못한 선방 중 골문 앞 위험 지역이 아닌 안전한 방향으로 쳐내는 비율입니다.")
	_add_read_only_row(page, "풀 다이빙 시간", "45 × SHOT_TEMPO ticks", "골키퍼가 세트 자세에서 최대 다이빙 범위에 도달하는 시간 기준입니다.")

	_add_section_title(page, "프리킥 · 페널티 내부값")
	_add_read_only_row(page, "페널티 중앙 편차", "0.170", "페널티 킥의 목표점 분포에서 중앙 기준 편차를 구성합니다.")
	_add_read_only_row(page, "페널티 미스 범위", "0.030 + 0.120", "키커의 킥 능력과 분산에 따라 목표점에서 벗어나는 범위를 구성합니다.")
	_add_read_only_row(page, "프리킥 미스 범위", "0.380 + 0.300", "직접 프리킥의 목표점 분산과 빗나감 비율에 관여합니다.")
	_add_read_only_row(page, "프리킥 벽 통과 여유", "2.400 m", "벽을 넘기거나 피해 골문으로 향하는 궤적을 계산하는 기준입니다.")
	_add_read_only_row(page, "프리킥 속도 범위", "1.700 + 0.400", "직접 프리킥의 기본 속도와 능력에 따른 변화 폭입니다.")
	_add_read_only_row(page, "프리킥 낙하 범위", "0.350 + 0.300", "공이 날아가는 동안 아래로 떨어지는 정도를 구성합니다.")

	_add_section_title(page, "기타 경기 모델")
	var other_note := Label.new()
	other_note.text = "패스 선택은 패스 후보 공간·안전 점수, 드리블은 공격수와 수비수의 기술 경합, 슈팅 후 결과는 xG·슛 정확도·골키퍼 판정, 세트피스는 전용 킥 모델을 사용합니다. 이 모델들은 단일 전역 계수 하나로 조절되지 않으므로 현재 임의의 성공률 슬라이더를 만들지 않았습니다. 개발용 A/B 스위치는 판정 경로를 통째로 바꾸므로 일반 설정에서 제외했습니다. 경기장 규격·시간 규칙·선수 위치 좌표도 밸런스 설정 대상이 아닙니다. 전체 소스 감사: docs/MATCH_BALANCE_AUDIT.md"
	other_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(other_note)
	return scroll


func _add_section_title(parent: VBoxContainer, text_value: String) -> void:
	var heading := Label.new()
	heading.text = text_value
	heading.add_theme_font_size_override("font_size", 21)
	heading.add_theme_color_override("font_color", Color("#f2c879"))
	parent.add_child(heading)


func _add_balance_slider(parent: VBoxContainer, key: String, title_text: String, description: String) -> void:
	var limits: Vector3 = MatchBalanceSettings.LIMITS[key]
	var card := PanelContainer.new()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	card.add_child(body)

	var heading := HBoxContainer.new()
	body.add_child(heading)
	var title := Label.new()
	title.text = title_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var value_label := Label.new()
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_color_override("font_color", Color("#f2c879"))
	heading.add_child(value_label)

	var detail := Label.new()
	detail.text = description
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_theme_color_override("font_color", Color("#aab8c5"))
	body.add_child(detail)

	var range_row := HBoxContainer.new()
	body.add_child(range_row)
	var min_label := Label.new()
	min_label.text = _format_setting_value(key, limits.x)
	range_row.add_child(min_label)
	var slider := HSlider.new()
	slider.min_value = limits.x
	slider.max_value = limits.y
	slider.step = limits.z
	slider.custom_minimum_size.y = 44
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value = MatchBalanceSettings.get_value(key)
	range_row.add_child(slider)
	var max_label := Label.new()
	max_label.text = _format_setting_value(key, limits.y)
	range_row.add_child(max_label)

	var default_label := Label.new()
	default_label.text = "기본값: %s  ·  조절 범위: %s ~ %s" % [
		_format_setting_value(key, MatchBalanceSettings.DEFAULTS[key]),
		_format_setting_value(key, limits.x),
		_format_setting_value(key, limits.y)
	]
	default_label.add_theme_color_override("font_color", Color("#8797a5"))
	body.add_child(default_label)

	_setting_controls[key] = {"slider": slider, "value_label": value_label}
	_update_setting_value_label(key, slider.value)
	slider.value_changed.connect(_on_balance_preview_changed.bind(key))
	slider.drag_ended.connect(_on_balance_slider_drag_ended.bind(key))
	slider.focus_exited.connect(_on_balance_slider_focus_exited.bind(key))
	parent.add_child(card)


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


func _on_balance_preview_changed(value: float, key: String) -> void:
	_update_setting_value_label(key, value)
	_status.text = "변경 중 · 저장은 슬라이더 조작을 마치면 완료됩니다."


func _on_balance_slider_drag_ended(_value_changed: bool, key: String) -> void:
	_commit_balance_setting(key)


func _on_balance_slider_focus_exited(key: String) -> void:
	_commit_balance_setting(key)


func _commit_balance_setting(key: String) -> void:
	var controls: Dictionary = _setting_controls.get(key, {})
	var slider: HSlider = controls.get("slider")
	if not is_instance_valid(slider):
		return
	var value := slider.value
	if is_equal_approx(value, MatchBalanceSettings.get_value(key)):
		return
	if MatchBalanceSettings.set_value(key, value):
		_status.text = "저장 완료 · %s = %s · 다음 라이브 경기 시작 시 적용" % [key, _format_setting_value(key, value)]
	else:
		slider.set_value_no_signal(MatchBalanceSettings.get_value(key))
		_update_setting_value_label(key, MatchBalanceSettings.get_value(key))
		_status.text = "저장 실패 · 기존 저장값을 유지했습니다."


func _update_setting_value_label(key: String, value: float) -> void:
	var controls: Dictionary = _setting_controls.get(key, {})
	var label: Label = controls.get("value_label")
	if is_instance_valid(label):
		label.text = _format_setting_value(key, value)


func _format_setting_value(key: String, value: float) -> String:
	if key == "shot_settle_ms":
		return "%.1f 분" % (value / 60000.0)
	if key == "evasion_offset":
		return "%.0f u" % value
	if key == "marking_read_span":
		return "%.1f ticks" % value
	return "%.3f" % value


func _reset_all_settings() -> void:
	if not MatchBalanceSettings.reset_defaults():
		_status.text = "기본값 저장 실패 · 기존 설정을 유지했습니다."
		return
	for key in _setting_controls.keys():
		var controls: Dictionary = _setting_controls[key]
		var slider: HSlider = controls.get("slider")
		if is_instance_valid(slider):
			slider.set_value_no_signal(MatchBalanceSettings.get_value(key))
		_update_setting_value_label(key, MatchBalanceSettings.get_value(key))
	_status.text = "기본값 복원 완료 · 다음 라이브 경기 시작 시 적용됩니다."


func _go_back() -> void:
	hide()
	queue_free()

extends Control
## CareerProfile의 확정 원본 능력치와 선수 상태를 읽기 전용으로 표시한다.
const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const GROUP_PATHS = {"technical":"Technical","mental":"Mental","physical":"Physical","goalkeeping":"Goalkeeping"}
const GROUP_FIELDS = {"technical":["corners","crossing","dribbling","finishing","first_touch","free_kick_taking","heading","long_shots","long_throws","marking","passing","penalty_taking","tackling","technique"],"mental":["aggression","anticipation","bravery","composure","concentration","decisions","determination","flair","leadership","off_the_ball","positioning","teamwork","vision","work_rate"],"physical":["acceleration","agility","balance","jumping_reach","natural_fitness","pace","stamina","strength"],"goalkeeping":["aerial_reach","command_of_area","communication","eccentricity","handling","kicking","one_on_ones","reflexes","rushing_out","punching","throwing"]}
const FALLBACK_PHOTO = "res://assets/Image/Player/CreatePlayer_001.png"
var _profile: Dictionary = {}
var _team: Dictionary = {}

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[PlayerInfo] Career profile missing.")
		get_tree().call_deferred("change_scene_to_file","res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_team = TestDatabase.get_team(str(_profile.get("club_id","")))
	_populate()
	$BackButton.pressed.connect(_go_back)
	$SettingsButton.pressed.connect(_show_settings)
	print("[PlayerInfo] PLAYER_INFO_READY scene_editable=true attribute_groups=4")

func _populate() -> void:
	VISUAL_THEME.apply_background(self,VISUAL_THEME.CAREER_BACKGROUND)
	var base="SafeArea/RootLayout/ContentScroll/Content/ProfilePanel/ProfileContent"
	$SafeArea/RootLayout/ContentScroll/Content/ProfilePanel/ProfileContent/ProfileLabels/PlayerName.text="%s  #%s"%[str(_profile.get("name","선수")),str(_profile.get("shirt_number",10))]
	$SafeArea/RootLayout/ContentScroll/Content/ProfilePanel/ProfileContent/ProfileLabels/PlayerMeta.text="%s · %s · %s세"%[_position_name(str(_profile.get("position","FW"))),str(_profile.get("role","역할 미설정")),str(_profile.get("age",18))]
	$SafeArea/RootLayout/ContentScroll/Content/ProfilePanel/ProfileContent/ProfileLabels/ClubFoot.text="%s · 주발 %s"%[str(_team.get("name",_profile.get("club_id","구단 미확인"))),str(_profile.get("preferred_foot","오른발"))]
	$SafeArea/RootLayout/ContentScroll/Content/ProfilePanel/ProfileContent/Portrait.texture=_load_photo(str(_profile.get("photo_path","")))
	_populate_status()
	_populate_growth()
	var attrs: Variant=_profile.get("source_attributes",{})
	if not attrs is Dictionary: attrs={}
	for group_key in GROUP_FIELDS:
		var panel_name=str(GROUP_PATHS[group_key])
		var panel=get_node("SafeArea/RootLayout/ContentScroll/Content/"+panel_name+"Panel")
		if group_key=="goalkeeping" and str(_profile.get("position",""))!="GK":
			panel.visible=false
			continue
		var values: Variant=attrs.get(group_key,{})
		if not values is Dictionary or values.is_empty():
			panel.visible=false
			continue
		for field in GROUP_FIELDS[group_key]:
			var label=get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/%sPanel/%sContent/%sGrid/Row_%s/Value_%s"%[panel_name,panel_name,panel_name,field,field]) as Label
			if label: label.text=str(int(values[field])) if values.has(field) else "—"

func _populate_status() -> void:
	var state: Dictionary={"condition":9000,"fitness":9000,"is_injured":false,"is_banned":false}
	var native_id=int(_profile.get("native_id",0))
	if native_id>0 and PlayerCareerState.loaded: state=PlayerCareerState.get_player_state_by_native_id(native_id)
	var condition=clampi(int(state.get("condition",9000)),0,10000)
	var fitness=clampi(int(state.get("fitness",9000)),0,10000)
	$SafeArea/RootLayout/ContentScroll/Content/StatusPanel/StatusContent/ConditionRow/ConditionValue.text="%d%%"%roundi(condition/100.0)
	$SafeArea/RootLayout/ContentScroll/Content/StatusPanel/StatusContent/ConditionBar.value=condition
	$SafeArea/RootLayout/ContentScroll/Content/StatusPanel/StatusContent/FitnessRow/FitnessValue.text="%d%%"%roundi(fitness/100.0)
	$SafeArea/RootLayout/ContentScroll/Content/StatusPanel/StatusContent/FitnessBar.value=fitness
	var flags: Array[String]=[]
	if state.get("is_injured",false): flags.append("부상 상태")
	if state.get("is_banned",false): flags.append("출전 정지")
	var label: Label=$SafeArea/RootLayout/ContentScroll/Content/StatusPanel/StatusContent/StatusFlags
	label.text=" · ".join(flags) if flags.size()>0 else "현재 부상 및 출전 정지 없음"
	label.add_theme_color_override("font_color",Color("#ff9b86") if flags.size()>0 else Color("#8fcca9"))


func _populate_growth() -> void:
	var native_id := int(_profile.get("native_id", 0))
	var growth: Dictionary = PlayerCareerGrowth.get_growth_state(native_id) if PlayerCareerGrowth.loaded else {}
	var xp: Dictionary = growth.get("attribute_xp", {})
	var sessions := int(growth.get("training_sessions", 0))
	$SafeArea/RootLayout/ContentScroll/Content/GrowthPanel/GrowthContent/GrowthSummary.text = "누적 훈련 %d회 · 능력치별 축적 EXP (확정 능력치는 변경되지 않음)" % sessions
	for group in GROUP_FIELDS:
		var panel_name := str(GROUP_PATHS[group])
		for field in GROUP_FIELDS[group]:
			var label := get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/GrowthPanel/GrowthContent/GrowthGrid/XP_%s" % field) as Label
			if label:
				label.text = "%d EXP" % int(xp.get(field, 0))

func _load_photo(path: String) -> Texture2D:
	var target=path if not path.is_empty() else FALLBACK_PHOTO
	if target.begins_with("res://"):
		return load(target) as Texture2D if ResourceLoader.exists(target) else null
	var img=Image.new()
	if img.load(target)==OK and not img.is_empty(): return ImageTexture.create_from_image(img)
	return load(FALLBACK_PHOTO) as Texture2D if ResourceLoader.exists(FALLBACK_PHOTO) else null

func _show_settings() -> void:
	$InfoPopup.call("show_popup","설정","FC_Sim 게임 설정\n화면 방향: 세로\n기준 해상도: 1080 × 2340","확인","",false,false)
func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
func _position_name(position: String) -> String:
	match position:
		"GK": return "골키퍼"
		"DF": return "수비수"
		"MF": return "미드필더"
		_: return "공격수"

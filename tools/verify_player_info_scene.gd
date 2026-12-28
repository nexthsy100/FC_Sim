extends SceneTree
var errors: Array[String]=[]
func _initialize(): call_deferred("_run")
func _run():
	await process_frame
	var profile=get_root().get_node_or_null("CareerProfile")
	var db=get_root().get_node_or_null("TestDatabase")
	var state=get_root().get_node_or_null("PlayerCareerState")
	var growth=get_root().get_node_or_null("PlayerCareerGrowth")
	_check(profile!=null and db!=null and state!=null and growth!=null,"required career services available")
	if profile==null or db==null or state==null or growth==null: _finish(); return
	_check(db.get("loaded"),"canonical database loaded")
	_check(growth.get("loaded"),"career training growth ledger loaded")
	var old: Dictionary=profile.get("profile").duplicate(true)
	var team: Dictionary=db.call("get_team","FC_SEOUL")
	_check(not team.is_empty(),"sample club available")
	var attrs: Dictionary={}
	var players: Array=db.get("players")
	if not players.is_empty(): attrs=players[0].get("source_attributes",{}).duplicate(true)
	profile.set("profile",{"name":"검증 선수","native_id":int(old.get("native_id",4294110591)),"club_id":"FC_SEOUL","position":"FW","role":"테스트","age":20,"shirt_number":10,"preferred_foot":"오른발","source_attributes":attrs})
	var packed=load("res://scenes/player_info.tscn") as PackedScene
	_check(packed!=null,"editable Player Info scene loads")
	if packed:
		var screen=packed.instantiate()
		get_root().add_child(screen)
		await process_frame
		await process_frame
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/ProfilePanel/ProfileContent/ProfileLabels/PlayerName")!=null,"player identity controls are scene nodes")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/StatusPanel/StatusContent/ConditionBar")!=null,"condition meter is scene node")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/GrowthPanel/GrowthContent/GrowthSummary")!=null,"training growth summary is scene node")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/GrowthPanel/GrowthContent/GrowthGrid/Growth_finishing/XP_finishing")!=null,"per-attribute training EXP is scene-editable")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/TechnicalPanel/TechnicalContent/TechnicalGrid/Row_finishing/Value_finishing")!=null,"attribute values are scene nodes")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/PhotoRow/PhotoButton")!=null,"photo button path exists under PhotoRow")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/PhotoRow/PhotoStatus")!=null,"photo status path exists under PhotoRow")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/HeightRow/HeightValue")!=null,"height value path exists under HeightRow")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/WeightRow/WeightValue")!=null,"weight value path exists under WeightRow")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/HeightInput")!=null,"height slider path exists")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/WeightInput")!=null,"weight slider path exists")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/PreviewValues")!=null,"body preview label path exists")
		_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/EditorPanel/EditorContent/SaveBodyButton")!=null,"body save button path exists")
		_check(screen.get_node_or_null("FixedBackButton")!=null and screen.get_node_or_null("SettingsButton")!=null,"fixed back and settings controls exist")
		_check(screen.get_node_or_null("InfoPopup")!=null,"shared popup scene reused")
		screen.queue_free()
	var source=FileAccess.get_file_as_string("res://scripts/screens/player_info.gd")
	_check(not source.contains("Button.new()") and not source.contains("Label.new()") and not source.contains("PanelContainer.new()") and not source.contains("GridContainer.new()"),"screen controls are not built in code")
	_check(not source.contains("save_profile") and not source.contains("create_profile") and not source.contains("simulate_league_matches"),"screen remains read-only and never simulates matches")
	profile.set("profile",old)
	_check(profile.get("profile")==old,"temporary in-memory profile restored without saving")
	_finish()
func _check(ok: bool,desc: String):
	if ok: print("[PLAYER_INFO_CHECK_OK] ",desc)
	else: errors.append(desc); push_error("[PLAYER_INFO_CHECK_FAIL] "+desc)
func _finish():
	if errors.is_empty(): print("PLAYER_INFO_SCENE_VERIFY_OK"); quit(0)
	else: print("PLAYER_INFO_SCENE_VERIFY_FAILED count=",errors.size()); quit(1)

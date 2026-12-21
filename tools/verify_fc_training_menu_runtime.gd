extends SceneTree

var failures: Array[String] = []
var game_state: Node
const EXPECTED_SCENES: Array[String] = [
	"res://scenes/training/finishing_training_3d.tscn",
	"res://scenes/training/free_kick_training_3d_v2.tscn",
	"res://scenes/training/long_shooting_training.tscn",
	"res://scenes/training/dribbling_training_3d.tscn",
	"res://scenes/training/crossing_training.tscn",
	"res://scenes/training3d/worlds/speed_training_3d.tscn",
	"res://scenes/training3d/worlds/strength_training.tscn"
]

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[TRAINING_MENU_RUNTIME_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[TRAINING_MENU_RUNTIME_CHECK_FAILED] " + label)

func _collect_buttons(node: Node, output: Array[Button]) -> void:
	if node is Button:
		output.append(node as Button)
	for child in node.get_children():
		_collect_buttons(child, output)

func _find_first_type(node: Node, target_type: Variant) -> Node:
	if is_instance_of(node, target_type):
		return node
	for child in node.get_children():
		var found := _find_first_type(child, target_type)
		if found != null:
			return found
	return null

func _run() -> void:
	print("[TRAINING_MENU_RUNTIME] read_only=true training_session_started=false match_simulation=false")
	game_state = root.get_node_or_null("GameState")
	_check(game_state != null, "GAME_STATE_AUTOLOAD_AVAILABLE")
	if game_state == null:
		_finish()
		return
	var packed := load("res://scenes/training.tscn") as PackedScene
	_check(packed != null, "TRAINING_MENU_PACKED_SCENE_LOADS")
	if packed == null:
		_finish()
		return

	var menu := packed.instantiate() as Control
	_check(menu != null, "TRAINING_MENU_INSTANCE_CREATED")
	if menu == null:
		_finish()
		return
	root.add_child(menu)
	await process_frame

	var scroll := _find_first_type(menu, ScrollContainer) as ScrollContainer
	_check(scroll != null, "TRAINING_CARD_SCROLL_CONTAINER_READY")
	if scroll == null:
		menu.queue_free()
		_finish()
		return

	var list := scroll.get_child(0) as VBoxContainer if scroll.get_child_count() > 0 else null
	_check(list != null, "TRAINING_CARD_LIST_READY")
	if list == null:
		menu.queue_free()
		_finish()
		return
	_check(list.get_child_count() == EXPECTED_SCENES.size(), "ALL_SEVEN_TRAINING_CARDS_CREATED")

	var buttons: Array[Button] = []
	_collect_buttons(list, buttons)
	_check(buttons.size() == EXPECTED_SCENES.size(), "ALL_SEVEN_TRAINING_ACTION_BUTTONS_CREATED")

	for index in range(mini(list.get_child_count(), EXPECTED_SCENES.size())):
		var card := list.get_child(index) as PanelContainer
		_check(card != null, "TRAINING_CARD_%d_IS_PANEL" % (index + 1))
		if card == null:
			continue
		var content := card.get_child(0) as VBoxContainer if card.get_child_count() > 0 else null
		var row := content.get_child(0) as HBoxContainer if content != null and content.get_child_count() > 0 else null
		var name_label := row.get_child(0) as Label if row != null and row.get_child_count() > 0 else null
		var action_buttons: Array[Button] = []
		_collect_buttons(card, action_buttons)
		_check(name_label != null and action_buttons.size() == 1, "TRAINING_CARD_%d_HAS_NAME_AND_ACTION" % (index + 1))
		if name_label != null and action_buttons.size() == 1:
			var availability: Dictionary = game_state.call("can_train", name_label.text)
			_check(action_buttons[0].disabled == not bool(availability.get("success", false)),
				"TRAINING_CARD_%d_BUTTON_MATCHES_AVAILABILITY" % (index + 1))
			_check(action_buttons[0].custom_minimum_size.y >= 54.0,
				"TRAINING_CARD_%d_TOUCH_TARGET_SIZE" % (index + 1))

	for scene_path in EXPECTED_SCENES:
		var resource := ResourceLoader.load(scene_path)
		_check(resource is PackedScene, "TRAINING_SCENE_RESOURCE_LOADS:" + scene_path)

	var cycle: Dictionary = game_state.call("get_training_cycle_status")
	_check(cycle.has("sessions") and cycle.has("remaining") and cycle.has("next_reset_date"),
		"WEEKLY_STATUS_AVAILABLE_TO_RUNTIME_MENU")

	menu.queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[FC_TRAINING_MENU_RUNTIME_VERIFY_OK] cards=7 scene_resources=7 training_session_started=false match_simulation=false")
		quit(0)
	else:
		print("[FC_TRAINING_MENU_RUNTIME_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)

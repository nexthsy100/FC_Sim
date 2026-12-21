extends PanelContainer
class_name MatchPlayerMarker

@export var career_panel_style: StyleBox

@onready var position_label: Label = $MarkerContent/PositionLabel
@onready var player_name_label: Label = $MarkerContent/PlayerName

var normalized_position := Vector2(0.5, 0.5)

func configure(starter: Dictionary, position_value: Vector2) -> void:
	var is_career_player := bool(starter.get("is_career_player", false))
	var name_value := str(starter.get("name", "선수"))
	var position_group := _position_name(str(starter.get("position_group", "")))
	position_label.text = position_group
	player_name_label.text = ("★ " if is_career_player else "") + name_value
	if is_career_player and career_panel_style != null:
		add_theme_stylebox_override("panel", career_panel_style)
	normalized_position = position_value
	tooltip_text = "%s · %s" % [name_value, str(starter.get("position_slot", ""))]
	# Apply dimensions after text assignment so long names cannot enlarge the marker.
	custom_minimum_size = Vector2(78, 42)
	size = Vector2(78, 42)
	visible = true

func set_normalized_position(value: Vector2) -> void:
	normalized_position = value

func _position_name(position: String) -> String:
	match position:
		"GK": return "골키퍼"
		"DF": return "수비수"
		"MF": return "미드필더"
		"FW": return "공격수"
		_: return position

extends Control
class_name MatchPlayerMarker

@export var career_panel_style: StyleBox

@onready var marker_panel: PanelContainer = $PlayerCard
@onready var position_label: Label = $PlayerCard/MarkerContent/PositionLabel
@onready var player_name_label: Label = $PlayerCard/MarkerContent/PlayerName
@onready var connector: Line2D = $Connector
@onready var anchor_dot: Panel = $PositionAnchor

var normalized_position := Vector2(0.5, 0.5)
var position_group: String = ""

func configure(starter: Dictionary, position_value: Vector2) -> void:
	var is_career_player := bool(starter.get("is_career_player", false))
	var name_value := str(starter.get("name", "선수"))
	position_group = str(starter.get("position_group", "")).to_upper()
	var position_title := _position_name(position_group)
	position_label.text = position_title
	player_name_label.text = ("★ " if is_career_player else "") + name_value
	if is_career_player and career_panel_style != null:
		marker_panel.add_theme_stylebox_override("panel", career_panel_style)
	normalized_position = position_value
	tooltip_text = "%s · %s" % [name_value, str(starter.get("position_slot", ""))]
	visible = true
	_update_connector()

func set_normalized_position(value: Vector2) -> void:
	normalized_position = value

func get_display_size() -> Vector2:
	return marker_panel.size

func get_display_rect() -> Rect2:
	return Rect2(marker_panel.position, marker_panel.size)

func set_display_position(top_left: Vector2) -> void:
	marker_panel.position = top_left - position
	_update_connector()

func _update_connector() -> void:
	if not is_node_ready():
		return
	var rect := get_display_rect()
	var closest := Vector2(
		clampf(0.0, rect.position.x, rect.end.x),
		clampf(0.0, rect.position.y, rect.end.y)
	)
	connector.clear_points()
	connector.add_point(Vector2.ZERO)
	connector.add_point(closest)
	connector.visible = closest.length_squared() > 1.0

func _position_name(position: String) -> String:
	match position:
		"GK": return "골키퍼"
		"DF": return "수비수"
		"MF": return "미드필더"
		"FW": return "공격수"
		_: return position

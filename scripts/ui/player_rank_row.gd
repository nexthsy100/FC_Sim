extends PanelContainer

@export var normal_panel: StyleBox
@export var alternate_panel: StyleBox
@export var current_player_panel: StyleBox
@export var current_player_color := Color("#E7C66A")
@export var regular_player_color := Color("#E8EEF0")

@onready var rank_label: Label = $Content/TopLine/Rank
@onready var emblem: TextureRect = $Content/TopLine/Emblem
@onready var player_name_label: Label = $Content/TopLine/PlayerName
@onready var value_label: Label = $Content/TopLine/Value
@onready var stats_label: Label = $Content/StatsLine

func set_row_data(row: Dictionary, rank: int, main_value: String,
		club_emblem: Texture2D, alternate: bool, is_current_player: bool,
		category: String) -> void:
	rank_label.text = "%d위" % rank
	player_name_label.text = str(row.get("player_name", "선수"))
	value_label.text = main_value
	emblem.texture = club_emblem
	var details := "소속 %s  ·  출전 %d경기  ·  득점 %d  ·  도움 %d" % [
		str(row.get("club_name", "구단")),
		int(row.get("matches", 0)),
		int(row.get("goals", 0)),
		int(row.get("assists", 0))
	]
	if category == "rating":
		details += "  ·  출전 %d분" % int(row.get("minutes", 0))
	elif category == "saves":
		details += "  ·  출전 %d분" % int(row.get("minutes", 0))
	elif category == "minutes":
		details += "  ·  평균 평점 %.2f" % float(row.get("average_rating", 0.0))
	stats_label.text = details
	var highlight := current_player_color if is_current_player else regular_player_color
	rank_label.add_theme_color_override("font_color", highlight)
	player_name_label.add_theme_color_override("font_color", highlight)
	value_label.add_theme_color_override("font_color", current_player_color)
	if is_current_player and current_player_panel:
		add_theme_stylebox_override("panel", current_player_panel)
	elif alternate and alternate_panel:
		add_theme_stylebox_override("panel", alternate_panel)
	elif normal_panel:
		add_theme_stylebox_override("panel", normal_panel)

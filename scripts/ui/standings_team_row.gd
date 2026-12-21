extends PanelContainer

@export var normal_panel: StyleBox
@export var alternate_panel: StyleBox
@export var current_club_panel: StyleBox
@export var current_club_color := Color("#E7C66A")
@export var regular_club_color := Color("#E8EEF0")

@onready var rank_label: Label = $Content/TopLine/Rank
@onready var emblem: TextureRect = $Content/TopLine/Emblem
@onready var club_name_label: Label = $Content/TopLine/ClubName
@onready var points_label: Label = $Content/TopLine/Points
@onready var stats_label: Label = $Content/StatsLine

func set_row_data(row: Dictionary, rank: int, is_current_club: bool,
		club_emblem: Texture2D, alternate: bool) -> void:
	rank_label.text = "%d위" % rank if rank > 0 else "—"
	club_name_label.text = str(row.get("club_name", row.get("club_id", "구단")))
	points_label.text = "%d점" % int(row.get("points", 0))
	stats_label.text = "경기 %d  ·  %d승 %d무 %d패  ·  득점 %d  실점 %d  득실 %s%d" % [
		int(row.get("played", 0)),
		int(row.get("won", 0)), int(row.get("drawn", 0)), int(row.get("lost", 0)),
		int(row.get("goals_for", 0)), int(row.get("goals_against", 0)),
		"+" if int(row.get("goal_difference", 0)) > 0 else "",
		int(row.get("goal_difference", 0))
	]
	emblem.texture = club_emblem
	club_name_label.add_theme_color_override("font_color", current_club_color if is_current_club else regular_club_color)
	rank_label.add_theme_color_override("font_color", current_club_color if is_current_club else regular_club_color)
	points_label.add_theme_color_override("font_color", current_club_color if is_current_club else regular_club_color)
	if is_current_club and current_club_panel:
		add_theme_stylebox_override("panel", current_club_panel)
	elif alternate and alternate_panel:
		add_theme_stylebox_override("panel", alternate_panel)
	elif normal_panel:
		add_theme_stylebox_override("panel", normal_panel)

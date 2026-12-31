extends Button

signal back_requested

@export var navigate_to_career_home := true

func _ready() -> void:
	pressed.connect(_on_pressed)

func _on_pressed() -> void:
	back_requested.emit()
	if navigate_to_career_home:
		get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

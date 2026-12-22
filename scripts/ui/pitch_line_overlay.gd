@tool
extends Control
## Pitch artwork is the only visible source until Open Football geometry is
## connected. Do not draw a second, locally approximated set of pitch lines.

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func configure(_texture: Texture2D) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()

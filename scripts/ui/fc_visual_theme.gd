extends RefCounted
class_name FCVisualTheme

const CLUB_EMBLEM_DIR := "res://assets/Image/Emblem/"

static func get_club_emblem(team: Dictionary) -> Texture2D:
	var emblem_key := str(team.get("emblem_key", "")).strip_edges()
	if emblem_key.is_empty():
		return null
	var texture_path := CLUB_EMBLEM_DIR + emblem_key + ".png"
	if not ResourceLoader.exists(texture_path):
		push_warning("[FCVisualTheme] Club emblem missing: " + texture_path)
		return null
	return load(texture_path) as Texture2D

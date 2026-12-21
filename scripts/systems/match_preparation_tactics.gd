extends RefCounted
class_name MatchPreparationTactics

const SAVE_PATH := "user://match_preparation_tactics.json"
const DEFAULTS := {
	"mentality": "balanced",
	"build_up": "balanced",
	"pressing": "normal",
	"defensive_line": "normal",
	"width": "normal",
	"tempo": "normal"
}

static func load_settings() -> Dictionary:
	var settings := DEFAULTS.duplicate(true)
	if not FileAccess.file_exists(SAVE_PATH):
		return settings
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if parsed is Dictionary:
		for key in DEFAULTS:
			if parsed.has(key) and str(parsed[key]) in _allowed_values(key):
				settings[key] = str(parsed[key])
	return settings

static func save_settings(settings: Dictionary) -> bool:
	var safe := DEFAULTS.duplicate(true)
	for key in safe:
		if settings.has(key) and str(settings[key]) in _allowed_values(key):
			safe[key] = str(settings[key])
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("[MatchPreparationTactics] Cannot write settings: " + SAVE_PATH)
		return false
	file.store_string(JSON.stringify(safe))
	return true

static func _allowed_values(key: String) -> Array[String]:
	match key:
		"mentality":
			return ["defensive", "balanced", "attacking"]
		"build_up":
			return ["counter", "balanced", "possession"]
		"pressing":
			return ["low", "normal", "high"]
		"defensive_line":
			return ["low", "normal", "high"]
		"width":
			return ["narrow", "normal", "wide"]
		"tempo":
			return ["slow", "normal", "fast"]
	return []

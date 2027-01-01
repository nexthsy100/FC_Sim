extends Node
## Persistent player-facing match balance settings.
## Values are snapshotted into the live fixture payload at kickoff.

const CONFIG_PATH := "user://match_balance.cfg"
const PROFILE_VERSION := 4
const VALUE_EPSILON := 0.00001
# Completed 2025-26 English Premier League season, 380 matches.
# Whole-match totals include both teams; conversion is goals / all shots.
const LEAGUE_REFERENCE_TARGETS := {
	"competition": "Premier League",
	"season": "2025-26",
	"matches": 380,
	"shots_per_match": 25.01,
	"shots_per_team_per_match": 12.505,
	"goals_per_match": 2.75,
	"goals_per_team_per_match": 1.375,
	"goals_per_shot": 0.109956
}
# FC_Sim-specific first correction from the 30-match opportunity sample; this is not
# a claim that the EPL reference shot-volume target has already been reached.
const DEFAULTS := {
	"shot_bar_base": 0.650,
	"shot_settle_ms": 900000.0,
	"box_approach": 0.480,
	"box_strike": 0.650,
	"evasion_offset": 64.0,
	"evasion_edge": 0.850,
	"marking_read_span": 24.0
}
const LIMITS := {
	"shot_bar_base": Vector3(0.500, 1.200, 0.005),
	"shot_settle_ms": Vector3(0.0, 1800000.0, 30000.0),
	"box_approach": Vector3(0.400, 0.480, 0.005),
	"box_strike": Vector3(0.650, 0.850, 0.005),
	"evasion_offset": Vector3(28.0, 64.0, 1.0),
	"evasion_edge": Vector3(0.500, 0.850, 0.010),
	"marking_read_span": Vector3(14.0, 24.0, 0.5)
}

var _values: Dictionary = DEFAULTS.duplicate(true)
var return_scene_path := "res://scenes/game_start.tscn"


func _ready() -> void:
	_load_settings()


func get_value(key: String) -> float:
	return float(_values.get(key, DEFAULTS.get(key, 0.0)))


func get_shot_bar_base() -> float:
	return get_value("shot_bar_base")


func get_league_reference_targets() -> Dictionary:
	return LEAGUE_REFERENCE_TARGETS.duplicate(true)


func set_value(key: String, value: float) -> bool:
	if not DEFAULTS.has(key) or not LIMITS.has(key):
		push_warning("[MatchBalanceSettings] Unknown setting key=%s" % key)
		return false
	var limits: Vector3 = LIMITS[key]
	if not is_finite(value) or value < limits.x - VALUE_EPSILON or value > limits.y + VALUE_EPSILON:
		push_warning("[MatchBalanceSettings] Rejected key=%s value=%s range=%s..%s" % [key, value, limits.x, limits.y])
		return false
	var previous_value := get_value(key)
	# Vector3 stores limits as float32; tolerate representation noise at endpoints.
	var bounded_value := clampf(value, limits.x, limits.y)
	var next_value := snappedf(bounded_value, limits.z)
	_values[key] = next_value
	if not _save_settings():
		_values[key] = previous_value
		return false
	print("[MatchBalanceSettings] SAVED key=%s value=%.3f path=%s applies=NEXT_FIXTURE" % [key, next_value, CONFIG_PATH])
	return true


func set_shot_bar_base(value: float) -> bool:
	return set_value("shot_bar_base", value)


func get_native_payload() -> Dictionary:
	return _values.duplicate(true)


func get_setting_keys() -> Array[String]:
	var keys: Array[String] = [
		"shot_bar_base", "shot_settle_ms", "box_approach", "box_strike",
		"evasion_offset", "evasion_edge", "marking_read_span"
	]
	return keys


func reset_defaults() -> bool:
	var previous := _values.duplicate(true)
	_values = DEFAULTS.duplicate(true)
	if not _save_settings():
		_values = previous
		return false
	print("[MatchBalanceSettings] RESET_DEFAULTS saved=true")
	return true


func _save_settings() -> bool:
	var config := ConfigFile.new()
	for key in DEFAULTS.keys():
		config.set_value("balance", key, _values[key])
	config.set_value("balance", "profile_version", PROFILE_VERSION)
	var error := config.save(CONFIG_PATH)
	if error != OK:
		push_error("[MatchBalanceSettings] SAVE_FAILED error=%s" % error_string(error))
		return false
	return true


func _load_settings() -> void:
	var config := ConfigFile.new()
	var error := config.load(CONFIG_PATH)
	var saved_profile_version := int(config.get_value("balance", "profile_version", 0))
	if error == OK:
		for key in DEFAULTS.keys():
			var raw: Variant = config.get_value("balance", key, DEFAULTS[key])
			if typeof(raw) != TYPE_FLOAT and typeof(raw) != TYPE_INT:
				push_warning("[MatchBalanceSettings] INVALID_SAVED_TYPE key=%s fallback=%s" % [key, DEFAULTS[key]])
				continue
			var value := float(raw)
			var limits: Vector3 = LIMITS[key]
			if is_finite(value) and value >= limits.x - VALUE_EPSILON and value <= limits.y + VALUE_EPSILON:
				# ConfigFile float round-trips can differ by a few ULPs at slider endpoints.
				# Accept only this tiny representation error, clamp to the declared range,
				# then apply the normal slider step so legitimate out-of-range values remain rejected.
				_values[key] = snappedf(clampf(value, limits.x, limits.y), limits.z)
			else:
				push_warning("[MatchBalanceSettings] INVALID_SAVED_VALUE key=%s fallback=%s" % [key, DEFAULTS[key]])
	elif error != ERR_FILE_NOT_FOUND:
		push_warning("[MatchBalanceSettings] LOAD_FAILED error=%s fallback=CODE_DEFAULTS" % error_string(error))
	if saved_profile_version < PROFILE_VERSION:
		# Migrate only the previous code default. Preserve custom values.
		# Bump the profile version so installs already saved as v3 also migrate.
		var saved_shot_bar := float(config.get_value("balance", "shot_bar_base", 0.855))
		var migrated_default := is_equal_approx(saved_shot_bar, 0.855)
		if migrated_default:
			_values["shot_bar_base"] = DEFAULTS["shot_bar_base"]
		if _save_settings():
			print("[MatchBalanceSettings] SHOT_BAR_PROFILE_MIGRATED version=%s previous=%.3f shot_bar_base=%.3f migrated_default=%s" % [PROFILE_VERSION, saved_shot_bar, _values["shot_bar_base"], migrated_default])
	print("[MatchBalanceSettings] READY values=", JSON.stringify(_values),
		" source=", "USER_CONFIG" if error == OK else "CODE_DEFAULT")

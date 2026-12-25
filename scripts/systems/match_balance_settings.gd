extends Node
## Persistent player-facing match balance settings.
## Values are snapshotted into the live fixture payload at kickoff.

const CONFIG_PATH := "user://match_balance.cfg"
const DEFAULT_SHOT_BAR_BASE := 0.820
const MIN_SHOT_BAR_BASE := 0.500
const MAX_SHOT_BAR_BASE := 1.200

var _shot_bar_base := DEFAULT_SHOT_BAR_BASE
var return_scene_path := "res://scenes/game_start.tscn"


func _ready() -> void:
	_load_settings()


func get_shot_bar_base() -> float:
	return _shot_bar_base


func set_shot_bar_base(value: float) -> bool:
	if not is_finite(value) or value < MIN_SHOT_BAR_BASE or value > MAX_SHOT_BAR_BASE:
		push_warning("[MatchBalanceSettings] Rejected shot_bar_base outside 0.500..1.200: %s" % value)
		return false
	var previous_value := _shot_bar_base
	var next_value := snappedf(value, 0.005)
	var config := ConfigFile.new()
	config.set_value("shooting", "shot_bar_base", next_value)
	var error := config.save(CONFIG_PATH)
	if error != OK:
		_shot_bar_base = previous_value
		push_error("[MatchBalanceSettings] SAVE_FAILED error=%s" % error_string(error))
		return false
	_shot_bar_base = next_value
	print("[MatchBalanceSettings] SAVED key=shot_bar_base value=%.3f path=%s applies=NEXT_LIVE_FIXTURE" % [_shot_bar_base, CONFIG_PATH])
	return true


func get_native_payload() -> Dictionary:
	return {"shot_bar_base": _shot_bar_base}


func _load_settings() -> void:
	var config := ConfigFile.new()
	var error := config.load(CONFIG_PATH)
	if error == OK:
		var raw: Variant = config.get_value("shooting", "shot_bar_base", DEFAULT_SHOT_BAR_BASE)
		if typeof(raw) == TYPE_FLOAT or typeof(raw) == TYPE_INT:
			var value := float(raw)
			if is_finite(value) and value >= MIN_SHOT_BAR_BASE and value <= MAX_SHOT_BAR_BASE:
				_shot_bar_base = snappedf(value, 0.005)
			else:
				push_warning("[MatchBalanceSettings] INVALID_SAVED_VALUE fallback=%.3f" % DEFAULT_SHOT_BAR_BASE)
	elif error != ERR_FILE_NOT_FOUND:
		push_warning("[MatchBalanceSettings] LOAD_FAILED error=%s fallback=%.3f" % [error_string(error), DEFAULT_SHOT_BAR_BASE])
	print("[MatchBalanceSettings] READY shot_bar_base=%.3f source=%s" % [_shot_bar_base, "USER_CONFIG" if error == OK else "CODE_DEFAULT"])

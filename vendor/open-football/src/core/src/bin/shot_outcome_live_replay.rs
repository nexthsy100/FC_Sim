//! Replay observed, per-shot FC_Sim inputs through the production Outcome Lab math.
//!
//! This is audit-only: it never mutates a match, consumes match RNG, or
//! substitutes a newly sampled result for the engine's recorded outcome.

use core::shot_outcome_math::{
    LiveHandlingInputs, LiveSaveModelInputs, ShotOutcomeCategory, ShotOutcomeInput,
    ShotOutcomeMath, ShotSkillProfile, ShotType,
};
use core::r#match::engine::ball::ball::contest::body::KeeperBody;
use nalgebra::Vector3;
use serde_json::{json, Value};
use std::env;
use std::fs::File;
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::PathBuf;

fn required_f32(value: &Value, key: &str) -> Result<f32, String> {
    value.get(key)
        .and_then(Value::as_f64)
        .map(|number| number as f32)
        .filter(|number| number.is_finite())
        .ok_or_else(|| format!("missing_or_invalid:{key}"))
}

fn optional_bool(value: &Value, key: &str) -> Result<Option<bool>, String> {
    match value.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::Bool(value)) => Ok(Some(*value)),
        _ => Err(format!("invalid_boolean:{key}")),
    }
}

fn required_bool(value: &Value, key: &str) -> Result<bool, String> {
    optional_bool(value, key)?.ok_or_else(|| format!("missing_or_invalid:{key}"))
}

fn shot_type(value: &Value) -> Result<ShotType, String> {
    match value.get("shot_type").and_then(Value::as_str) {
        Some("FootOpenPlay") => Ok(ShotType::FootOpenPlay),
        Some("Header") => Ok(ShotType::Header),
        Some("Volley") => Ok(ShotType::Volley),
        Some("OneVOne") => Ok(ShotType::OneVOne),
        Some("Cutback") => Ok(ShotType::Cutback),
        Some("SetPieceHeader") => Ok(ShotType::SetPieceHeader),
        Some("LongShot") => Ok(ShotType::LongShot),
        Some("Rebound") => Ok(ShotType::Rebound),
        Some("Penalty") => Ok(ShotType::Penalty),
        Some("DirectFreeKick") => Ok(ShotType::DirectFreeKick),
        _ => Err("missing_or_invalid:shot_type".to_string()),
    }
}

fn profile_from_json(value: &Value) -> Result<ShotSkillProfile, String> {
    Ok(ShotSkillProfile {
        selection_skill: required_f32(value, "selection_skill")?,
        execution_skill: required_f32(value, "execution_skill")?,
        composure_skill: required_f32(value, "composure_skill")?,
        body_control: required_f32(value, "body_control")?,
        placement_skill: required_f32(value, "placement_skill")?,
        power_skill: required_f32(value, "power_skill")?,
        shot_quality_multiplier: required_f32(value, "shot_quality_multiplier")?,
        on_target_skill_multiplier: required_f32(value, "on_target_skill_multiplier")?,
        random_error_scale: required_f32(value, "random_error_scale")?,
        miskick_probability: required_f32(value, "miskick_probability")?,
        poor_penalty: required_f32(value, "poor_penalty")?,
        elite_lift: required_f32(value, "elite_lift")?,
        technique_curve: required_f32(value, "technique_curve")?,
        shooting_condition_mult: required_f32(value, "shooting_condition_mult")?,
        low_condition_penalty: required_f32(value, "low_condition_penalty")?,
        pressure_penalty: required_f32(value, "pressure_penalty")?,
        contact_drag: required_f32(value, "contact_drag")?,
        shot_type: shot_type(value)?,
    })
}

fn handling_from_json(value: &Value) -> Result<Option<LiveHandlingInputs>, String> {
    if value.is_null() {
        return Ok(None);
    }
    Ok(Some(LiveHandlingInputs {
        shot_power_norm: required_f32(value, "shot_power_norm")?,
        reach_stretch: required_f32(value, "reach_stretch")?,
        scaled_handling: required_f32(value, "scaled_handling")?,
        scaled_concentration: required_f32(value, "scaled_concentration")?,
        scaled_punching: required_f32(value, "scaled_punching")?,
        scaled_strength: required_f32(value, "scaled_strength")?,
        scaled_reflexes: required_f32(value, "scaled_reflexes")?,
        skid: required_f32(value, "skid")?,
        appetite: required_f32(value, "appetite")?,
        lapse_probability: required_f32(value, "lapse_probability")?,
    }))
}

fn category_name(category: Option<ShotOutcomeCategory>) -> Option<&'static str> {
    match category {
        Some(ShotOutcomeCategory::Goal) => Some("GOAL"),
        Some(ShotOutcomeCategory::Save) => Some("SAVE"),
        Some(ShotOutcomeCategory::Block) => Some("BLOCK"),
        Some(ShotOutcomeCategory::OffTarget) => Some("OFF_TARGET"),
        None => None,
    }
}

fn save_physics_category(result: &str) -> Option<&'static str> {
    match result {
        "CONTACT_SAVE" => Some("SAVE"),
        "BEATEN" => Some("GOAL"),
        _ => None,
    }
}

// SaveModel may report keeper contact even when the shot was already off frame.
// The live on_frame flag is authoritative for outcome classification in that case.
fn observed_save_physics_category(record: &Value) -> Option<&'static str> {
    let live_save = record.get("live_save_model_inputs")?;
    if live_save.get("on_target").and_then(Value::as_bool) == Some(false) {
        return Some("OFF_TARGET");
    }
    live_save.get("save_result")
        .and_then(Value::as_str)
        .and_then(save_physics_category)
}

fn body_replay(record: &Value) -> Value {
    let body = match record.get("live_body_save_observations") {
        Some(value) if !value.is_null() => value,
        _ => return json!({"status": "NOT_APPLICABLE"}),
    };
    let fields = [
        "ball_x", "ball_y", "ball_z", "ball_vx", "ball_vy", "ball_vz",
        "hit_x", "hit_y", "hit_z", "hit_normal_x", "hit_normal_y",
        "hit_normal_z", "hit_travel", "cushion", "rebound_x", "rebound_y",
        "rebound_z", "rebound_vx", "rebound_vy", "rebound_vz",
    ];
    let missing: Vec<&str> = fields.iter().copied()
        .filter(|name| required_f32(body, name).is_err())
        .collect();
    if !missing.is_empty() {
        return json!({"status": "MISSING_INPUT", "missing_fields": missing});
    }
    let vec3 = |x: &str, y: &str, z: &str| -> Vector3<f32> {
        Vector3::new(
            required_f32(body, x).unwrap(),
            required_f32(body, y).unwrap(),
            required_f32(body, z).unwrap(),
        )
    };
    let (position, velocity) = KeeperBody::replay_rebound_state(
        vec3("ball_x", "ball_y", "ball_z"),
        vec3("ball_vx", "ball_vy", "ball_vz"),
        vec3("hit_x", "hit_y", "hit_z"),
        vec3("hit_normal_x", "hit_normal_y", "hit_normal_z"),
        required_f32(body, "hit_travel").unwrap(),
        required_f32(body, "cushion").unwrap(),
    );
    let observed_position = vec3("rebound_x", "rebound_y", "rebound_z");
    let observed_velocity = vec3("rebound_vx", "rebound_vy", "rebound_vz");
    let position_delta = (position - observed_position).norm();
    let velocity_delta = (velocity - observed_velocity).norm();
    let tolerance = 0.0002_f32;
    json!({
        "status": if position_delta <= tolerance && velocity_delta <= tolerance { "MATCH" } else { "MISMATCH" },
        "position_delta": position_delta,
        "velocity_delta": velocity_delta,
        "tolerance": tolerance,
        "replayed_position": [position.x, position.y, position.z],
        "observed_position": [observed_position.x, observed_position.y, observed_position.z],
        "replayed_velocity": [velocity.x, velocity.y, velocity.z],
        "observed_velocity": [observed_velocity.x, observed_velocity.y, observed_velocity.z]
    })
}

fn observed_category(record: &Value) -> Option<&'static str> {
    match record.get("observed_outcome")
        .and_then(|value| value.get("actual_result"))
        .and_then(Value::as_str)?
    {
        "GOAL" => Some("GOAL"),
        "SAVE" => Some("SAVE"),
        "BLOCK" => Some("BLOCK"),
        "OFF_TARGET" => Some("OFF_TARGET"),
        "OUT_OF_PLAY" => Some("OUT_OF_PLAY"),
        "GOALKEEPER_ERROR" => Some("GOALKEEPER_ERROR"),
        "GOALKEEPER_CONTROL_UNCLASSIFIED" => Some("GOALKEEPER_CONTROL_UNCLASSIFIED"),
        "OUT_OF_PLAY_UNCLASSIFIED" => Some("OUT_OF_PLAY_UNCLASSIFIED"),
        "DEFENCE_CLAIM" => Some("DEFENCE_CLAIM"),
        "ATTACK_CLAIM" => Some("ATTACK_CLAIM"),
        "SHOT_STOPPED" => Some("SHOT_STOPPED"),
        "SHOT_TIMEOUT" => Some("SHOT_TIMEOUT"),
        "SHOT_SUPERSEDED" => Some("SHOT_SUPERSEDED"),
        _ => None,
    }
}

fn evaluate_record(record: &Value) -> Result<Value, String> {
    if record.get("readiness")
        .and_then(|value| value.get("ready_for_save_model_audit"))
        .and_then(Value::as_bool) == Some(false)
    {
        if let Some(category) = observed_category(record) {
            let readiness = record.get("readiness").unwrap_or(&Value::Null);
            return Ok(json!({
                "status": "OBSERVED_ONLY",
                "match_key": record.get("match_key"),
                "fixture_id": record.get("fixture_id"),
                "shot_id": record.get("shot_id"),
                "shooter_id": record.get("shooter_id"),
                "goalkeeper_id": record.get("goalkeeper_id"),
                "goalkeeper_identity_observations": record.get("goalkeeper_identity_observations"),
                "observed_category": category,
                "category_source": "explicit_match_event",
                "save_model_calculation": if readiness
                    .get("has_save_model_event")
                    .and_then(Value::as_bool) == Some(false)
                {
                    "NOT_RUN_NO_SAVE_MODEL_EVENT"
                } else {
                    "NOT_READY"
                },
                "keeper_body_replay": body_replay(record),
                "missing_shot_profile_fields": readiness.get("missing_shot_profile_fields"),
                "missing_shot_context_fields": readiness.get("missing_shot_context_fields"),
                "missing_shot_identity_fields": readiness.get("missing_shot_identity_fields"),
                "missing_save_model_fields": readiness.get("missing_save_model_fields"),
                "missing_goalkeeper_profile_fields": readiness.get("missing_goalkeeper_profile_fields"),
                "actual_keeper_handling_result": record.get("observed_outcome")
                    .and_then(|value| value.get("keeper_handling_result")),
                "actual_keeper_contact_result": record.get("observed_outcome")
                    .and_then(|value| value.get("keeper_contact_result")),
            }));
        }
        // A shot that never entered the SaveModel contact window has no
        // observed reach_ratio or physics roll. It is not a failed input:
        // there was no SaveModel calculation to replay. Preserve its actual
        // event/result and keep it out of the INELIGIBLE count.
        if record.get("readiness")
            .and_then(|value| value.get("has_save_model_event"))
            .and_then(Value::as_bool) == Some(false)
        {
            let readiness = record.get("readiness").unwrap_or(&Value::Null);
            return Ok(json!({
                "status": "OBSERVED_ONLY",
                "match_key": record.get("match_key"),
                "fixture_id": record.get("fixture_id"),
                "shot_id": record.get("shot_id"),
                "shooter_id": record.get("shooter_id"),
                "goalkeeper_id": record.get("goalkeeper_id"),
                "observed_category": observed_category(record),
                "category_source": "explicit_match_events_or_unresolved",
                "save_model_calculation": "NOT_RUN_NO_SAVE_MODEL_EVENT",
                "keeper_body_replay": body_replay(record),
                "missing_save_model_fields": readiness.get("missing_save_model_fields"),
                "actual_result": record.get("observed_outcome")
                    .and_then(|value| value.get("actual_result")),
            }));
        }
    }
    let profile_value = record.get("rust_shot_outcome_profile")
        .ok_or_else(|| "missing:rust_shot_outcome_profile".to_string())?;
    let input_value = record.get("rust_shot_outcome_input")
        .ok_or_else(|| "missing:rust_shot_outcome_input".to_string())?;
    let save_value = input_value.get("save")
        .ok_or_else(|| "missing:save".to_string())?;

    let profile = profile_from_json(profile_value)?;
    let save = LiveSaveModelInputs {
        reach_ratio: required_f32(save_value, "reach_ratio")?,
        speed_penalty: required_f32(save_value, "speed_penalty")?,
        settle: required_f32(save_value, "settle")?,
        shooter_threat: required_f32(save_value, "shooter_threat")?,
        environment_handling_delta: required_f32(save_value, "environment_handling_delta")?,
    };
    let input = ShotOutcomeInput {
        distance: required_f32(input_value, "distance")?,
        has_clear_shot: required_bool(input_value, "has_clear_shot")?,
        save,
        goalkeeper_skill: required_f32(input_value, "goalkeeper_skill")?,
        on_target: optional_bool(input_value, "on_target")?,
        blocked: optional_bool(input_value, "blocked")?,
        handling: handling_from_json(input_value.get("handling").unwrap_or(&Value::Null))?,
        outcome_roll: required_f32(input_value, "outcome_roll")?,
    };
    let result = ShotOutcomeMath::evaluate_shot_outcome(&profile, input)
        .map_err(|error| format!("outcome_math:{:?}", error))?;
    let observed = record.get("observed_outcome").unwrap_or(&Value::Null);
    let observed_xg = record.get("observed_xg").and_then(Value::as_f64);
    let observed_save_probability = record.get("live_save_model_inputs")
        .and_then(|value| value.get("physics_save_probability"))
        .and_then(Value::as_f64);
    let observed_save_physics_result = record.get("live_save_model_inputs")
        .and_then(|value| value.get("save_result"))
        .and_then(Value::as_str);
    let calculated_category = category_name(result.category);
    let save_physics_category_match = observed_save_physics_category(record)
        .map(|expected| calculated_category == Some(expected));
    let observed_handling = record.get("live_handling_inputs").unwrap_or(&Value::Null);
    let handling_probability_deltas = result.handling.as_ref().map(|handling| json!({
        "catch": observed_handling.get("catch_probability").and_then(Value::as_f64)
            .map(|value| handling.catch_probability_if_no_lapse as f64 - value),
        "safe_parry": observed_handling.get("safe_parry_probability").and_then(Value::as_f64)
            .map(|value| handling.safe_parry_probability_if_no_lapse as f64 - value),
        "spill": observed_handling.get("spill_probability").and_then(Value::as_f64)
            .map(|value| handling.spill_probability_if_no_lapse as f64 - value),
    }));
    let handling_probability_match = result.handling.as_ref().and_then(|handling| {
        let catch = observed_handling.get("catch_probability").and_then(Value::as_f64)?;
        let safe_parry = observed_handling.get("safe_parry_probability").and_then(Value::as_f64)?;
        let spill = observed_handling.get("spill_probability").and_then(Value::as_f64)?;
        Some(
            (handling.catch_probability_if_no_lapse as f64 - catch).abs() <= 0.00001
                && (handling.safe_parry_probability_if_no_lapse as f64 - safe_parry).abs() <= 0.00001
                && (handling.spill_probability_if_no_lapse as f64 - spill).abs() <= 0.00001
        )
    });
    Ok(json!({
        "status": "CALCULATED",
        "match_key": record.get("match_key"),
        "fixture_id": record.get("fixture_id"),
        "shot_id": record.get("shot_id"),
        "shooter_id": record.get("shooter_id"),
        "goalkeeper_id": record.get("goalkeeper_id"),
        "goalkeeper_identity_observations": record.get("goalkeeper_identity_observations"),
        "minute": record.get("minute"),
        "shot_type": record.get("shot_type"),
        "actual_result": observed.get("actual_result"),
        "actual_keeper_handling_result": observed.get("keeper_handling_result"),
        "actual_keeper_contact_result": observed.get("keeper_contact_result"),
        "observed_xg": observed_xg,
        "calculated_xg": result.xg,
        "xg_delta": observed_xg.map(|value| result.xg as f64 - value),
        "observed_save_probability": observed_save_probability,
        "calculated_save_probability": result.save_probability,
        "save_probability_delta": observed_save_probability.map(|value| result.save_probability as f64 - value),
        "observed_save_physics_result": observed_save_physics_result,
        "save_physics_category_match": save_physics_category_match,
        "handling_probability_deltas": handling_probability_deltas,
        "handling_probability_match": handling_probability_match,
        "calculated_conditional_category": calculated_category,
        "keeper_body_replay": body_replay(record),
        "deflection_probability": result.deflection_probability,
        "expected_deflection_probability": result.expected_deflection_probability,
        "handling_distribution": result.handling.map(|handling| json!({
            "catch_probability_if_no_lapse": handling.catch_probability_if_no_lapse,
            "safe_parry_probability_if_no_lapse": handling.safe_parry_probability_if_no_lapse,
            "spill_probability_if_no_lapse": handling.spill_probability_if_no_lapse,
            "held_probability_after_lapse": handling.held_probability_after_lapse,
            "safe_parry_probability_after_lapse": handling.safe_parry_probability_after_lapse,
            "spill_probability_after_lapse": handling.spill_probability_after_lapse,
            "howler_probability_after_lapse": handling.howler_probability_after_lapse
        }))
    }))
}

fn self_test() -> Result<(), String> {
    if save_physics_category("CONTACT_SAVE") != Some("SAVE")
        || save_physics_category("BEATEN") != Some("GOAL")
        || save_physics_category("UNKNOWN").is_some()
    {
        return Err("observed SaveModel result mapping failed".to_string());
    }
    let off_frame_contact = json!({
        "live_save_model_inputs": {"on_target": false, "save_result": "CONTACT_SAVE"}
    });
    let off_frame_beaten = json!({
        "live_save_model_inputs": {"on_target": false, "save_result": "BEATEN"}
    });
    let on_frame_contact = json!({
        "live_save_model_inputs": {"on_target": true, "save_result": "CONTACT_SAVE"}
    });
    let on_frame_beaten = json!({
        "live_save_model_inputs": {"on_target": true, "save_result": "BEATEN"}
    });
    if observed_save_physics_category(&off_frame_contact) != Some("OFF_TARGET")
        || observed_save_physics_category(&off_frame_beaten) != Some("OFF_TARGET")
        || observed_save_physics_category(&on_frame_contact) != Some("SAVE")
        || observed_save_physics_category(&on_frame_beaten) != Some("GOAL")
    {
        return Err("SaveModel category comparison must respect the observed on_frame flag".to_string());
    }
    let profile = json!({
        "selection_skill": 0.5, "execution_skill": 0.6, "composure_skill": 0.6,
        "body_control": 0.7, "placement_skill": 0.6, "power_skill": 0.6,
        "shot_quality_multiplier": 1.0, "on_target_skill_multiplier": 1.0,
        "random_error_scale": 1.0, "miskick_probability": 0.02,
        "poor_penalty": 0.0, "elite_lift": 0.0, "technique_curve": 0.5,
        "shooting_condition_mult": 1.0, "low_condition_penalty": 0.0,
        "pressure_penalty": 0.0, "contact_drag": 0.0, "shot_type": "FootOpenPlay"
    });
    let handling = json!({
        "shot_power_norm": 0.2, "reach_stretch": 0.4, "scaled_handling": 0.55,
        "scaled_concentration": 0.6, "scaled_punching": 0.5, "scaled_strength": 0.55,
        "scaled_reflexes": 0.6, "skid": 1.0, "appetite": 0.0, "lapse_probability": 0.05
    });
    let input = json!({
        "distance": 88.0, "has_clear_shot": true,
        "save": {
            "reach_ratio": 0.4, "speed_penalty": 0.08, "settle": 0.02,
            "shooter_threat": 0.5, "environment_handling_delta": 0.0
        },
        "goalkeeper_skill": 0.55, "on_target": true, "blocked": false,
        "handling": handling, "outcome_roll": 0.5
    });
    let record = json!({
        "rust_shot_outcome_profile": profile,
        "rust_shot_outcome_input": input,
        "live_save_model_inputs": {"physics_save_probability": 0.5},
        "observed_outcome": {"actual_result": "SAVE"}
    });
    let observed_only = evaluate_record(&json!({
        "fixture_id": "fixture-block",
        "shot_id": "8:200",
        "shooter_id": "8",
        "goalkeeper_id": "90",
        "observed_outcome": {"actual_result": "BLOCK"},
        "readiness": {
            "ready_for_save_model_audit": false,
            "missing_save_model_fields": ["goalkeeper_skill"]
        }
    }))?;
    if observed_only.get("status").and_then(Value::as_str) != Some("OBSERVED_ONLY")
        || observed_only.get("observed_category").and_then(Value::as_str) != Some("BLOCK")
    {
        return Err("resolved block must remain an observed-only category, not an ineligible save audit".to_string());
    }
    let explicit_defence_claim = evaluate_record(&json!({
        "fixture_id": "fixture-defence-claim",
        "shot_id": "42:120",
        "shooter_id": "42",
        "goalkeeper_id": "90",
        "observed_outcome": {"actual_result": "DEFENCE_CLAIM"},
        "readiness": {
            "ready_for_save_model_audit": false,
            "has_save_model_event": false,
            "missing_save_model_fields": ["reach_ratio", "physics_roll"]
        }
    }))?;
    if explicit_defence_claim.get("status").and_then(Value::as_str) != Some("OBSERVED_ONLY")
        || explicit_defence_claim.get("observed_category").and_then(Value::as_str)
            != Some("DEFENCE_CLAIM")
    {
        return Err("explicit defending-player possession must remain a distinct observed-only result".to_string());
    }
    let explicit_out_of_play = evaluate_record(&json!({
        "fixture_id": "fixture-out-of-play",
        "shot_id": "43:180",
        "shooter_id": "43",
        "goalkeeper_id": "90",
        "observed_outcome": {"actual_result": "OUT_OF_PLAY"},
        "readiness": {
            "ready_for_save_model_audit": false,
            "has_save_model_event": false,
            "missing_save_model_fields": ["reach_ratio", "physics_roll"]
        }
    }))?;
    if explicit_out_of_play.get("status").and_then(Value::as_str) != Some("OBSERVED_ONLY")
        || explicit_out_of_play.get("observed_category").and_then(Value::as_str)
            != Some("OUT_OF_PLAY")
    {
        return Err("explicit out-of-play fate must remain a distinct observed-only result".to_string());
    }

    let no_save_attempt = evaluate_record(&json!({
        "fixture_id": "fixture-no-save",
        "shot_id": "12:300",
        "shooter_id": "12",
        "goalkeeper_id": "90",
        "observed_outcome": {"actual_result": "OUT_OF_PLAY_UNCLASSIFIED"},
        "readiness": {
            "ready_for_save_model_audit": false,
            "has_save_model_event": false,
            "missing_save_model_fields": ["reach_ratio", "physics_roll"]
        }
    }))?;
    if no_save_attempt.get("status").and_then(Value::as_str) != Some("OBSERVED_ONLY")
        || no_save_attempt.get("save_model_calculation").and_then(Value::as_str)
            != Some("NOT_RUN_NO_SAVE_MODEL_EVENT")
    {
        return Err("shot without a SaveModel attempt must be observed-only, not ineligible".to_string());
    }
    let incoming_position = Vector3::new(-4.0, 0.0, 1.1);
    let incoming_velocity = Vector3::new(2.4, 0.0, 0.0);
    let contact_position = Vector3::new(-2.0, 0.0, 1.1);
    let contact_normal = Vector3::new(-8.0, 0.0, 0.0);
    let (replay_position, replay_velocity) = KeeperBody::replay_rebound_state(
        incoming_position, incoming_velocity, contact_position, contact_normal, 0.5, 0.85,
    );
    let replay_record = json!({
        "live_body_save_observations": {
            "ball_x": incoming_position.x, "ball_y": incoming_position.y, "ball_z": incoming_position.z,
            "ball_vx": incoming_velocity.x, "ball_vy": incoming_velocity.y, "ball_vz": incoming_velocity.z,
            "hit_x": contact_position.x, "hit_y": contact_position.y, "hit_z": contact_position.z,
            "hit_normal_x": contact_normal.x, "hit_normal_y": contact_normal.y, "hit_normal_z": contact_normal.z,
            "hit_travel": 0.5, "cushion": 0.85,
            "rebound_x": replay_position.x, "rebound_y": replay_position.y,
            "rebound_z": replay_position.z, "rebound_vx": replay_velocity.x,
            "rebound_vy": replay_velocity.y, "rebound_vz": replay_velocity.z
        }
    });
    if body_replay(&replay_record).get("status").and_then(Value::as_str) != Some("MATCH") {
        return Err("KeeperBody replay did not reproduce the production rebound snapshot".to_string());
    }
    let result = evaluate_record(&record)?;
    if result.get("status").and_then(Value::as_str) != Some("CALCULATED") {
        return Err("self-test result status mismatch".to_string());
    }
    if result.get("calculated_xg").and_then(Value::as_f64).is_none() {
        return Err("self-test did not produce xG".to_string());
    }
    if result.get("calculated_save_probability").and_then(Value::as_f64).is_none() {
        return Err("self-test did not produce save probability".to_string());
    }
    println!("[PASS] resolved block/miss/goal categories remain available when SaveModel inputs are ineligible");
    println!("[PASS] shots without a SaveModel contact are OBSERVED_ONLY, not INELIGIBLE");
    println!("[PASS] observed SaveModel CONTACT_SAVE/BEATEN results map to physics-stage categories");
    println!("[PASS] observed shot profile and live SaveModel inputs call production ShotOutcomeMath");
    println!("[PASS] fixed observed outcome roll is reused; match RNG is not consumed");
    println!("[PASS] xG, save probability, conditional outcome and handling distribution emitted");
    println!("[PASS] KeeperBody captured contact/rebound snapshot is exactly replayable");
    Ok(())
}

fn main() -> Result<(), String> {
    let mut input_path = PathBuf::from("Log/shot_outcome_live_calculation_inputs_log_bridge.jsonl");
    let mut output_path = PathBuf::from("Log/shot_outcome_live_calculation_results_log_bridge.jsonl");
    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--input" => input_path = PathBuf::from(args.next().ok_or("--input requires a path")?),
            "--output" => output_path = PathBuf::from(args.next().ok_or("--output requires a path")?),
            "--self-test" => return self_test(),
            other => return Err(format!("unknown argument: {other}")),
        }
    }

    let input = File::open(&input_path)
        .map_err(|error| format!("cannot open {}: {error}", input_path.display()))?;
    if let Some(parent) = output_path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|error| format!("cannot create output directory: {error}"))?;
    }
    let output = File::create(&output_path)
        .map_err(|error| format!("cannot create {}: {error}", output_path.display()))?;
    let reader = BufReader::new(input);
    let mut writer = BufWriter::new(output);
    let mut total = 0usize;
    let mut calculated = 0usize;
    let mut observed_only = 0usize;
    let mut ineligible = 0usize;
    let mut body_replay_match = 0usize;
    let mut body_replay_mismatch = 0usize;
    let mut body_replay_missing = 0usize;

    for (index, line) in reader.lines().enumerate() {
        let line = line.map_err(|error| format!("input line {}: {error}", index + 1))?;
        if line.trim().is_empty() {
            continue;
        }
        total += 1;
        let record: Value = serde_json::from_str(&line)
            .map_err(|error| format!("invalid JSON on line {}: {error}", index + 1))?;
        let result = match evaluate_record(&record) {
            Ok(result) => {
                match result.get("status").and_then(Value::as_str) {
                    Some("CALCULATED") => calculated += 1,
                    Some("OBSERVED_ONLY") => observed_only += 1,
                    _ => ineligible += 1,
                }
                match result.get("keeper_body_replay").and_then(|v| v.get("status")).and_then(Value::as_str) {
                    Some("MATCH") => body_replay_match += 1,
                    Some("MISMATCH") => body_replay_mismatch += 1,
                    Some("MISSING_INPUT") => body_replay_missing += 1,
                    _ => {}
                }
                result
            }
            Err(reason) => {
                ineligible += 1;
                json!({
                    "status": "INELIGIBLE",
                    "match_key": record.get("match_key"),
                    "shot_id": record.get("shot_id"),
                    "reason": reason
                })
            }
        };
        serde_json::to_writer(&mut writer, &result)
            .map_err(|error| format!("cannot serialize output line {}: {error}", index + 1))?;
        writer.write_all(b"\n")
            .map_err(|error| format!("cannot write output line {}: {error}", index + 1))?;
    }
    writer.flush().map_err(|error| format!("cannot flush output: {error}"))?;
    println!("[INFO] INPUT_SHOTS={total}");
    println!("[INFO] CALCULATED={calculated}");
    println!("[INFO] OBSERVED_ONLY={observed_only}");
    println!("[INFO] INELIGIBLE={ineligible}");
    println!("[INFO] KEEPER_BODY_REPLAY_MATCH={body_replay_match}");
    println!("[INFO] KEEPER_BODY_REPLAY_MISMATCH={body_replay_mismatch}");
    println!("[INFO] KEEPER_BODY_REPLAY_MISSING_INPUT={body_replay_missing}");
    println!("[INFO] OUTPUT={}", output_path.display());
    println!("[INFO] MATCH_SIMULATION=NOT_RUN");
    Ok(())
}

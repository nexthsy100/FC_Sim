#!/usr/bin/env python3
"""Prepare per-shot Outcome Lab inputs from actual FC_Sim match events.

Consumes the fixture-scoped live shot ledger. Every numeric value is copied from an
observed engine event; absent values stay null and are listed as missing.
No match is simulated and no probability or player rating is imputed.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

SHOT_PROFILE_FIELDS = {
    "selection_skill": "selection",
    "execution_skill": "execution",
    "composure_skill": "composure",
    "body_control": "body_control",
    "placement_skill": "placement",
    "power_skill": "power",
    "shot_quality_multiplier": "shot_quality_multiplier",
    "on_target_skill_multiplier": "on_target_skill_multiplier",
    "random_error_scale": "random_error_scale",
    "miskick_probability": "miskick_probability",
    "poor_penalty": "poor_penalty",
    "elite_lift": "elite_lift",
    "technique_curve": "technique_curve",
    "shooting_condition_mult": "shooting_condition_mult",
    "low_condition_penalty": "low_condition_penalty",
    "pressure_penalty": "pressure_penalty",
    "contact_drag": "contact_drag",
}
SAVE_FIELDS = (
    "reach_ratio", "speed_penalty", "settle", "goalkeeper_skill",
    "shooter_threat", "environment_handling_delta",
)
SAVE_GOALKEEPER_PROFILE_FIELDS = (
    "goalkeeper_condition_pct", "goalkeeper_jadedness", "scaled_reflexes",
    "scaled_handling", "scaled_concentration", "scaled_punching", "scaled_strength",
)
HANDLING_FIELDS = (
    "shot_power_norm", "reach_stretch", "scaled_handling",
    "scaled_concentration", "scaled_punching", "scaled_strength",
    "scaled_reflexes", "skid", "appetite", "lapse_probability",
)
BODY_SAVE_GOALKEEPER_PROFILE_FIELDS = (
    "goalkeeper_reflexes_raw", "goalkeeper_handling_raw",
    "goalkeeper_one_on_ones_raw", "goalkeeper_aerial_reach_raw",
    "goalkeeper_punching_raw", "goalkeeper_positioning_raw",
    "goalkeeper_concentration_raw", "goalkeeper_agility_raw",
    "goalkeeper_strength_raw",
)
SAVE_OBSERVATION_NUMERIC_FIELDS = (
    "goalkeeper_condition_pct", "goalkeeper_jadedness", "ball_speed",
    "ball_x", "ball_y", "ball_z", "goalkeeper_x", "goalkeeper_y",
    "goalkeeper_z", "goal_x", "goal_y", "strike_x", "strike_y",
    "strike_z", "seen_x", "seen_y", "seen_z", "reach_gap", "reach",
    "reach_ratio", "ready", "scaled_reflexes", "scaled_handling",
    "scaled_concentration", "scaled_punching", "scaled_strength",
    "speed_penalty", "settle", "goalkeeper_skill", "shooter_threat",
    "environment_handling_delta", "physics_save_probability", "physics_roll",
)


def number(event: dict, key: str) -> float | None:
    value = event.get(key)
    if value in (None, "", "None"):
        return None
    if isinstance(value, str) and value.startswith("Some(") and value.endswith(")"):
        value = value[5:-1]
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def boolean(event: dict, key: str) -> bool | None:
    value = event.get(key)
    if value is None:
        return None
    lowered = str(value).lower()
    if lowered in {"true", "1"}:
        return True
    if lowered in {"false", "0"}:
        return False
    return None


def latest(shot: dict, event_name: str) -> dict:
    return next(
        (event for event in reversed(shot.get("raw_events", []))
         if event.get("event") == event_name),
        {},
    )


def prepare_shot(shot: dict) -> dict:
    strike = latest(shot, "INPUT")
    save = latest(shot, "SAVE")
    body_save = latest(shot, "BODY_SAVE")
    deflection = latest(shot, "DEFLECTION")
    handling = latest(shot, "HANDLING")
    contact = latest(shot, "KEEPER_CONTACT")
    save_path_event = latest(shot, "SAVE_PATH")
    block = latest(shot, "BLOCK")
    fate = latest(shot, "FATE")
    miss = latest(shot, "MISS")

    shot_profile = {
        name: number(strike, source)
        for name, source in SHOT_PROFILE_FIELDS.items()
    }
    shot_profile["shot_type"] = strike.get("shot_type")
    shot_profile["distance"] = number(strike, "distance")
    shot_profile["has_clear_shot"] = boolean(strike, "has_clear_shot")

    save_inputs = {
        name: number(save, name)
        for name in SAVE_FIELDS
    }
    save_inputs.update({
        "physics_save_probability": number(save, "physics_save_probability"),
        "physics_roll": number(save, "physics_roll"),
        "on_target": boolean(save, "on_frame"),
        "deflected": boolean(save, "deflected"),
        "save_result": save.get("result"),
    })
    handling_inputs = {
        name: number(handling, name)
        for name in HANDLING_FIELDS
    }
    save_observations = {
        name: number(save, name)
        for name in SAVE_OBSERVATION_NUMERIC_FIELDS
    }
    save_observations.update({
        "on_frame": boolean(save, "on_frame"),
        "deflected": boolean(save, "deflected"),
        "result": save.get("result"),
    })
    body_save_observations = {
        name: number(body_save, name)
        for name in (
            "minute", "ball_speed", "ball_x", "ball_y", "ball_z",
            "ball_vx", "ball_vy", "ball_vz",
            "hit_normal_x", "hit_normal_y", "hit_normal_z", "hit_travel",
            "cushion", "rebound_x", "rebound_y", "rebound_z",
            "rebound_vx", "rebound_vy", "rebound_vz",
            "goalkeeper_x", "goalkeeper_y", "goalkeeper_z",
            "hit_x", "hit_y", "hit_z", "hit_along",
            "scaled_handling", *BODY_SAVE_GOALKEEPER_PROFILE_FIELDS,
            "goalkeeper_condition_pct", "goalkeeper_jadedness",
        )
    } if body_save else None
    deflection_observations = {
        "probability": number(deflection, "probability"),
        "roll": number(deflection, "roll"),
        "result": deflection.get("result"),
        "goalkeeper_id": deflection.get("goalkeeper"),
    } if deflection else None
    handling_inputs.update({
        "result": handling.get("result"),
        "lapsed": boolean(handling, "lapsed"),
        "lapse_roll": number(handling, "lapse_roll"),
        "howler_roll": number(handling, "howler_roll"),
        "outcome_roll": number(handling, "outcome_roll"),
        "catch_probability": number(handling, "catch_probability"),
        "safe_parry_probability": number(handling, "safe_parry_probability"),
        "spill_probability": number(handling, "spill_probability"),
    })

    missing_profile = [
        name for name in SHOT_PROFILE_FIELDS
        if shot_profile[name] is None
    ]
    missing_shot_context = []
    if shot_profile["distance"] is None:
        missing_shot_context.append("distance")
    if shot_profile["has_clear_shot"] is None:
        missing_shot_context.append("has_clear_shot")
    if not shot_profile["shot_type"]:
        missing_shot_context.append("shot_type")
    goalkeeper_id = shot.get("goalkeeper_id")
    strike_goalkeeper_id = strike.get("goalkeeper_at_strike")
    save_goalkeeper_id = save.get("goalkeeper")
    handling_goalkeeper_id = handling.get("goalkeeper")
    body_save_goalkeeper_id = body_save.get("goalkeeper")
    contact_goalkeeper_id = contact.get("goalkeeper")
    valid_contact_goalkeeper = contact_goalkeeper_id not in (None, "", "0", 0)
    valid_save_goalkeeper = save_goalkeeper_id not in (None, "", "0", 0)
    valid_handling_goalkeeper = handling_goalkeeper_id not in (None, "", "0", 0)
    has_strike_goalkeeper = strike_goalkeeper_id not in (None, "", "0", 0)
    actual_keeper_ids = {
        str(value) for value, valid in (
            (save_goalkeeper_id, valid_save_goalkeeper),
            (body_save_goalkeeper_id, body_save_goalkeeper_id not in (None, "", "0", 0)),
            (handling_goalkeeper_id, valid_handling_goalkeeper),
            (contact_goalkeeper_id, valid_contact_goalkeeper),
            (strike_goalkeeper_id, has_strike_goalkeeper),
            *[(value, value not in (None, "", "0", 0))
              for value in shot.get("credit_goalkeeper_ids", [])],
            *[(value, value not in (None, "", "0", 0))
              for value in shot.get("goalkeeper_faced_credit_ids", [])],
        ) if valid
    }
    goalkeeper_identity_consistent = (
        shot.get("goalkeeper_identity_consistent", True) is not False
        and len(actual_keeper_ids) <= 1
    )
    keeper_action_consistent = shot.get("keeper_action_consistent", True)
    missing_shot_identity = []
    if shot.get("shooter_id") in (None, "", "0", 0):
        missing_shot_identity.append("shooter_id")

    missing_goalkeeper_profile = [
        name for name in SAVE_GOALKEEPER_PROFILE_FIELDS
        if number(save, name) is None
    ] if save else list(SAVE_GOALKEEPER_PROFILE_FIELDS)
    missing_save = [name for name in SAVE_FIELDS if save_inputs[name] is None]
    if save and not valid_save_goalkeeper:
        missing_save.append("goalkeeper_id")
    if save_inputs["physics_save_probability"] is None:
        missing_save.append("physics_save_probability")
    if save_inputs["physics_roll"] is None:
        missing_save.append("physics_roll")

    missing_handling = (
        [name for name in HANDLING_FIELDS if handling_inputs[name] is None]
        if handling else list(HANDLING_FIELDS)
    )
    if handling and not valid_handling_goalkeeper:
        missing_handling.append("goalkeeper_id")
    if handling and not goalkeeper_identity_consistent:
        missing_handling.append("goalkeeper_identity_mismatch")
    if handling and not keeper_action_consistent:
        missing_handling.append("keeper_action_mismatch")
    resolved_on_target = bool(
        save or body_save or handling or contact or fate.get("outcome") in {"keeper", "goal"}
    )
    blocked_fact = True if block else (
        False if save or body_save or handling or contact or miss or fate.get("outcome") in {"keeper", "goal"}
        else None
    )
    on_target_fact = (
        boolean(save, "on_frame") if save
        else (False if miss else (True if resolved_on_target else None))
    )
    rust_handling = (
        {name: handling_inputs[name] for name in HANDLING_FIELDS}
        if handling and not missing_handling else None
    )
    rust_outcome_input = {
        "distance": shot_profile["distance"],
        "has_clear_shot": shot_profile["has_clear_shot"],
        "save": {
            "reach_ratio": save_inputs["reach_ratio"],
            "speed_penalty": save_inputs["speed_penalty"],
            "settle": save_inputs["settle"],
            "shooter_threat": save_inputs["shooter_threat"],
            "environment_handling_delta": save_inputs["environment_handling_delta"],
        },
        "goalkeeper_skill": save_inputs["goalkeeper_skill"],
        "on_target": on_target_fact,
        "blocked": blocked_fact,
        "handling": rust_handling,
        "outcome_roll": save_inputs["physics_roll"],
    }
    return {
        "schema_version": 1,
        "match_key": shot.get("match_key"),
        "source_file": shot.get("source_file"),
        "fixture_id": shot.get("fixture_id"),
        "shot_id": shot.get("shot_id"),
        "shooter_id": shot.get("shooter_id"),
        "goalkeeper_id": goalkeeper_id,
        "goalkeeper_id_at_strike": strike_goalkeeper_id if has_strike_goalkeeper else None,
        "goalkeeper_identity_observations": {
            "ledger_goalkeeper_id": goalkeeper_id,
            "save_event_goalkeeper_id": save_goalkeeper_id if valid_save_goalkeeper else None,
            "handling_event_goalkeeper_id": handling_goalkeeper_id if valid_handling_goalkeeper else None,
            "body_save_event_goalkeeper_id": body_save_goalkeeper_id if body_save_goalkeeper_id not in (None, "", "0", 0) else None,
            "contact_event_goalkeeper_id": contact_goalkeeper_id if valid_contact_goalkeeper else None,
            "fate_goalkeeper_id": shot.get("fate_goalkeeper_id"),
            "credit_goalkeeper_ids": shot.get("credit_goalkeeper_ids", []),
            "goalkeeper_faced_credit_ids": shot.get("goalkeeper_faced_credit_ids", []),
            "strike_goalkeeper_id": strike_goalkeeper_id if has_strike_goalkeeper else None,
            "all_observed_goalkeeper_ids_consistent": goalkeeper_identity_consistent,
            "handling_contact_action_consistent": keeper_action_consistent,
        },
        "minute": number(strike, "minute"),
        "shot_type": strike.get("shot_type"),
        "live_shot_context": {
            "distance": number(strike, "distance"),
            "condition_pct": number(strike, "condition_pct"),
            "pressure5": number(strike, "pressure5"),
            "pressure10": number(strike, "pressure10"),
            "pressure24": number(strike, "pressure24"),
            "shot_clarity": number(strike, "shot_clarity"),
            "has_clear_shot": boolean(strike, "has_clear_shot"),
            "sprint": boolean(strike, "sprint"),
            "gk_distance": number(strike, "gk_distance"),
            "finishing_skill": number(strike, "finishing_skill"),
            "technique_skill": number(strike, "technique_skill"),
            "long_shot_skill": number(strike, "long_shot_skill"),
        },
        "live_save_observations": save_observations if save else None,
        "live_body_save_observations": body_save_observations,
        "live_deflection_observations": deflection_observations,
        "live_save_path_observation": save_path_event or None,
        "attacker_condition_pct": number(strike, "condition_pct"),
        "attacker_source_skills": {
            "finishing": number(strike, "finishing_skill"),
            "technique": number(strike, "technique_skill"),
            "long_shots": number(strike, "long_shot_skill"),
        },
        "observed_xg": number(strike, "xg"),
        "goalkeeper_condition_pct_at_strike": number(strike, "goalkeeper_condition_pct") if has_strike_goalkeeper else None,
        "goalkeeper_jadedness_at_strike": number(strike, "goalkeeper_jadedness") if has_strike_goalkeeper else None,
        "goalkeeper_attributes_at_strike": {
            "reflexes_raw": number(strike, "goalkeeper_reflexes_raw"),
            "handling_raw": number(strike, "goalkeeper_handling_raw"),
            "one_on_ones_raw": number(strike, "goalkeeper_one_on_ones_raw"),
            "aerial_reach_raw": number(strike, "goalkeeper_aerial_reach_raw"),
            "punching_raw": number(strike, "goalkeeper_punching_raw"),
            "positioning_raw": number(strike, "goalkeeper_positioning_raw"),
            "concentration_raw": number(strike, "goalkeeper_concentration_raw"),
            "agility_raw": number(strike, "goalkeeper_agility_raw"),
            "strength_raw": number(strike, "goalkeeper_strength_raw"),
        } if has_strike_goalkeeper else None,
        "goalkeeper_condition_pct_at_save": number(save, "goalkeeper_condition_pct"),
        "goalkeeper_jadedness_at_save": number(save, "goalkeeper_jadedness"),
        "goalkeeper_attributes_at_save": {
            name: number(save, name)
            for name in SAVE_GOALKEEPER_PROFILE_FIELDS
        } if save else None,
        "goalkeeper_condition_pct_at_body_save": number(body_save, "goalkeeper_condition_pct"),
        "goalkeeper_jadedness_at_body_save": number(body_save, "goalkeeper_jadedness"),
        "goalkeeper_attributes_at_body_save": {
            name: number(body_save, name) for name in BODY_SAVE_GOALKEEPER_PROFILE_FIELDS
        } if body_save else None,
        "shot_profile": shot_profile,
        "live_save_model_inputs": save_inputs,
        "live_handling_inputs": handling_inputs if handling else None,
        "rust_shot_outcome_profile": {
            **{name: shot_profile[name] for name in SHOT_PROFILE_FIELDS},
            "shot_type": shot_profile["shot_type"],
        },
        "rust_shot_outcome_input": rust_outcome_input,
        "observed_outcome": {
            "actual_result": shot.get("actual_result"),
            "shot_fate": fate.get("outcome"),
            "blocker_id": block.get("blocker"),
            "miss_type": miss.get("miss_type"),
            "keeper_handling_result": handling.get("result"),
            "keeper_contact_result": contact.get("result"),
            "body_save_result": body_save.get("result"),
            "deflection_result": deflection.get("result"),
        },
        "readiness": {
            "has_strike_event": bool(strike),
            "has_save_model_event": bool(save),
            "has_body_save_event": bool(body_save),
            "has_deflection_event": bool(deflection),
            "has_handling_event": bool(handling),
            "has_keeper_contact_event": bool(contact),
            "has_save_path_event": bool(save_path_event),
            "missing_shot_profile_fields": missing_profile,
            "missing_shot_context_fields": missing_shot_context,
            "missing_shot_identity_fields": missing_shot_identity,
            "missing_save_model_fields": missing_save,
            "missing_goalkeeper_profile_fields": missing_goalkeeper_profile,
            "missing_handling_fields": missing_handling,
            "ready_for_save_model_audit": (
                bool(save) and bool(shot.get("shooter_id")) and valid_save_goalkeeper
                and goalkeeper_identity_consistent and not missing_profile
                and not missing_shot_context and not missing_shot_identity
                and not missing_goalkeeper_profile and not missing_save
            ),
            "ready_for_outcome_category": bool(save or body_save or block or miss or handling or contact or fate) and (
                blocked_fact is True or (blocked_fact is False and on_target_fact is not None)
            ),
            "ready_for_handling_audit": (
                bool(save) and bool(handling) and valid_save_goalkeeper
                and valid_handling_goalkeeper and goalkeeper_identity_consistent
                and keeper_action_consistent and not missing_goalkeeper_profile and not missing_handling
            ),
        },
        "source": "actual_match_log_events",
        "imputation": "none",
    }


def prepare(ledger: dict) -> list[dict]:
    return [prepare_shot(shot) for shot in ledger.get("shots", [])]


def self_test() -> None:
    profile = {
        source: "0.5" for source in SHOT_PROFILE_FIELDS.values()
    }
    strike = {
        "event": "INPUT", "shot_id": "8:120", "shooter": "8",
        "goalkeeper_at_strike": "90", "minute": "12",
        "shot_type": "FootOpenPlay", "distance": "88.0",
        "condition_pct": "0.91", "goalkeeper_condition_pct": "0.82",
        "goalkeeper_jadedness": "0.12",
        "goalkeeper_reflexes_raw": "17", "goalkeeper_handling_raw": "16",
        "goalkeeper_one_on_ones_raw": "15", "goalkeeper_aerial_reach_raw": "14",
        "goalkeeper_punching_raw": "13", "goalkeeper_positioning_raw": "16",
        "goalkeeper_concentration_raw": "17", "goalkeeper_agility_raw": "15",
        "goalkeeper_strength_raw": "14",
        "has_clear_shot": "true", "gk_distance": "Some(90)", "shot_clarity": "0.8",
        **profile,
    }
    save = {
        "event": "SAVE", "shot_id": "8:120", "goalkeeper": "90",
        "reach_ratio": "0.4", "speed_penalty": "0.08", "settle": "0.02",
        "goalkeeper_skill": "0.61", "shooter_threat": "0.55",
        "environment_handling_delta": "0.0",
        "goalkeeper_condition_pct": "0.82", "goalkeeper_jadedness": "0.12",
        "scaled_reflexes": "0.6", "scaled_handling": "0.55",
        "scaled_concentration": "0.6", "scaled_punching": "0.5", "scaled_strength": "0.55",
        "physics_save_probability": "0.68", "physics_roll": "0.32", "ball_speed": "3.2", "reach_gap": "2.0",
        "on_frame": "true", "deflected": "false", "result": "CONTACT_SAVE",
    }
    handling = {
        "event": "HANDLING", "shot_id": "8:120", "goalkeeper": "90",
        "shot_power_norm": "0.2", "reach_stretch": "0.4",
        "scaled_handling": "0.55", "scaled_concentration": "0.6",
        "scaled_punching": "0.5", "scaled_strength": "0.55",
        "scaled_reflexes": "0.6", "skid": "1", "appetite": "0",
        "lapse_probability": "0.05", "result": "HELD",
    }
    shot = {
        "shot_id": "8:120", "shooter_id": "8", "goalkeeper_id": "90",
        "actual_result": "SAVE",
        "raw_events": [strike, save, handling,
                       {"event": "FATE", "outcome": "keeper"}],
    }
    row = prepare_shot(shot)
    assert row["readiness"]["ready_for_save_model_audit"]

    # A scorer explicitly named by a CREDIT event is a valid identity, but
    # it does not manufacture an INPUT event or any missing shot profile.
    credit_only_row = prepare_shot({
        "shot_id": "1823937053:0",
        "shooter_id": "1823937053",
        "shooter_identity_source": "CREDIT",
        "actual_result": "GOAL",
        "raw_events": [{
            "event": "CREDIT", "shot_id": "1823937053:0",
            "shooter": "1823937053", "goalkeeper": "0", "outcome": "GOAL",
        }],
    })
    assert credit_only_row["shooter_id"] == "1823937053"
    assert not credit_only_row["readiness"]["has_strike_event"]
    assert not credit_only_row["readiness"]["ready_for_save_model_audit"]
    assert "distance" in credit_only_row["readiness"]["missing_shot_context_fields"]
    assert credit_only_row["live_shot_context"]["distance"] is None
    assert credit_only_row["observed_outcome"]["actual_result"] == "GOAL"
    assert row["readiness"]["ready_for_handling_audit"]
    assert row["shot_profile"]["composure_skill"] == 0.5
    assert row["live_shot_context"]["gk_distance"] == 90.0
    assert row["goalkeeper_attributes_at_strike"]["reflexes_raw"] == 17.0
    assert row["goalkeeper_attributes_at_strike"]["handling_raw"] == 16.0
    assert row["live_save_observations"]["ball_speed"] == 3.2
    assert row["live_save_observations"]["reach_gap"] == 2.0
    assert row["live_save_observations"]["on_frame"] is True
    assert row["live_save_model_inputs"]["physics_roll"] == 0.32
    assert row["rust_shot_outcome_input"]["outcome_roll"] == 0.32
    assert row["rust_shot_outcome_input"]["save"]["reach_ratio"] == 0.4
    assert row["rust_shot_outcome_input"]["on_target"] is True
    assert row["rust_shot_outcome_input"]["blocked"] is False
    assert row["rust_shot_outcome_input"]["handling"]["scaled_handling"] == 0.55
    assert row["observed_outcome"]["actual_result"] == "SAVE"

    # KeeperBody is a separate observed contact path, not a synthetic
    # SaveModel roll. Its measured contact values survive while probability
    # and roll inputs remain absent.
    body_only = prepare_shot({
        "shot_id": "8:121", "shooter_id": "8", "goalkeeper_id": "90",
        "actual_result": "SAVE",
        "raw_events": [
            {**strike, "shot_id": "8:121"},
            {"event": "BODY_SAVE", "shot_id": "8:121", "shooter": "8",
             "goalkeeper": "90", "minute": "12", "ball_speed": "4.1",
             "ball_x": "1.0", "ball_y": "2.0", "ball_z": "0.1",
              "ball_vx": "3.2", "ball_vy": "1.1", "ball_vz": "0.4",
              "hit_normal_x": "0.6", "hit_normal_y": "0.8", "hit_normal_z": "0.0",
              "hit_travel": "0.25", "cushion": "0.35",
              "rebound_x": "1.2", "rebound_y": "2.3", "rebound_z": "0.2",
              "rebound_vx": "1.8", "rebound_vy": "0.7", "rebound_vz": "0.1",
             "goalkeeper_x": "3.0", "goalkeeper_y": "4.0", "goalkeeper_z": "0.0",
             "hit_x": "3.0", "hit_y": "4.0", "hit_z": "0.2",
             "hit_along": "0.45", "scaled_handling": "0.56",
             "goalkeeper_reflexes_raw": "16", "goalkeeper_handling_raw": "15",
             "goalkeeper_one_on_ones_raw": "14", "goalkeeper_aerial_reach_raw": "13",
             "goalkeeper_punching_raw": "12", "goalkeeper_positioning_raw": "16",
             "goalkeeper_concentration_raw": "15", "goalkeeper_agility_raw": "14",
             "goalkeeper_strength_raw": "13",
             "goalkeeper_condition_pct": "0.82", "goalkeeper_jadedness": "0.12",
             "result": "BODY_CONTACT_SAVE"},
            {"event": "KEEPER_CONTACT", "shot_id": "8:121",
             "goalkeeper": "90", "result": "BLOCK"},
        ],
    })
    assert body_only["readiness"]["has_body_save_event"]
    assert not body_only["readiness"]["has_save_model_event"]
    assert body_only["live_body_save_observations"]["ball_speed"] == 4.1
    assert body_only["live_body_save_observations"]["hit_along"] == 0.45
    assert all(value is not None for value in body_only["live_body_save_observations"].values())
    assert body_only["goalkeeper_attributes_at_body_save"]["goalkeeper_reflexes_raw"] == 16.0
    assert body_only["goalkeeper_condition_pct_at_body_save"] == 0.82
    assert body_only["live_save_observations"] is None
    assert body_only["rust_shot_outcome_input"]["save"]["reach_ratio"] is None
    assert body_only["rust_shot_outcome_input"]["outcome_roll"] is None
    assert body_only["rust_shot_outcome_input"]["on_target"] is True
    assert body_only["imputation"] == "none"

    deflection_only = prepare_shot({
        "shot_id": "8:122", "shooter_id": "8", "goalkeeper_id": "90",
        "actual_result": "SAVE",
        "raw_events": [
            {**strike, "shot_id": "8:122"},
            {**save, "shot_id": "8:122", "result": "BEATEN", "physics_roll": "0.8"},
            {"event": "DEFLECTION", "shot_id": "8:122", "goalkeeper": "90",
             "probability": "0.2", "roll": "0.1", "result": "DEFLECTED"},
            {"event": "KEEPER_CONTACT", "shot_id": "8:122", "goalkeeper": "90", "result": "TIP"},
        ],
    })
    assert deflection_only["readiness"]["has_save_model_event"]
    assert deflection_only["readiness"]["has_deflection_event"]
    assert deflection_only["live_deflection_observations"]["probability"] == 0.2
    assert deflection_only["live_deflection_observations"]["roll"] == 0.1
    assert deflection_only["live_deflection_observations"]["result"] == "DEFLECTED"

    # Missing facts must remain missing and prevent false eligibility.
    incomplete = prepare_shot({
        "shot_id": "9:121", "raw_events": [
            {"event": "INPUT", "shot_id": "9:121", "shooter": "9"},
            {"event": "SAVE", "shot_id": "9:121", "reach_ratio": "0.4"},
        ],
    })
    assert not incomplete["readiness"]["ready_for_save_model_audit"]
    assert "distance" in incomplete["readiness"]["missing_shot_context_fields"]
    assert not incomplete["readiness"]["ready_for_outcome_category"]
    assert incomplete["live_save_model_inputs"]["speed_penalty"] is None
    assert "execution_skill" in incomplete["readiness"]["missing_shot_profile_fields"]
    assert incomplete["live_handling_inputs"] is None
    assert incomplete["goalkeeper_condition_pct_at_strike"] is None
    assert incomplete["goalkeeper_jadedness_at_strike"] is None
    assert incomplete["goalkeeper_condition_pct_at_save"] is None
    assert incomplete["goalkeeper_jadedness_at_save"] is None

    mismatched_keeper = prepare_shot({
        "shot_id": "10:122", "shooter_id": "10", "goalkeeper_id": "90",
        "raw_events": [
            {"event": "INPUT", "shot_id": "10:122", "shooter": "10", "shot_type": "FootOpenPlay",
             "distance": "80", "has_clear_shot": "true", **profile},
            {"event": "SAVE", "shot_id": "10:122", "goalkeeper": "90",
             "reach_ratio": "0.4", "speed_penalty": "0.1", "settle": "0.2",
             "goalkeeper_skill": "0.6", "shooter_threat": "0.5",
             "environment_handling_delta": "0", "physics_save_probability": "0.6",
             "physics_roll": "0.2"},
            {"event": "HANDLING", "shot_id": "10:122", "goalkeeper": "91",
             "shot_power_norm": "0.2", "reach_stretch": "0.4",
             "scaled_handling": "0.55", "scaled_concentration": "0.6",
             "scaled_punching": "0.5", "scaled_strength": "0.55",
             "scaled_reflexes": "0.6", "skid": "1", "appetite": "0",
             "lapse_probability": "0.05", "result": "HELD"},
        ],
    })
    assert not mismatched_keeper["readiness"]["ready_for_save_model_audit"]
    assert not mismatched_keeper["readiness"]["ready_for_handling_audit"]
    assert "goalkeeper_identity_mismatch" in mismatched_keeper["readiness"]["missing_handling_fields"]
    print("[PASS] full live shooter profile and SaveModel inputs join by fixture-scoped shot key")
    print("[PASS] goalkeeper identity, condition and handling observations are preserved")
    print("[PASS] missing values remain null and block eligibility; no imputation")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default="Log/shot_outcome_live_shot_ledger_log_bridge.json")
    parser.add_argument("--output", default="Log/shot_outcome_live_calculation_inputs_log_bridge.jsonl")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    ledger_path = Path(args.input)
    ledger = json.loads(ledger_path.read_text(encoding="utf-8"))
    rows = prepare(ledger)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows),
        encoding="utf-8",
    )
    ready = sum(row["readiness"]["ready_for_save_model_audit"] for row in rows)
    print(f"[INFO] SHOTS={len(rows)}")
    print(f"[INFO] READY_FOR_SAVE_MODEL_AUDIT={ready}")
    print(f"[INFO] INCOMPLETE={len(rows) - ready}")
    print(f"[INFO] OUTPUT={output}")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

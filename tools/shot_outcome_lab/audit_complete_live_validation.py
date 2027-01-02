#!/usr/bin/env python3
"""Hard acceptance audit for the complete 10-match live Shot Outcome pipeline.

This audit never fills missing observations. SaveModel saves must replay from
their exact physics snapshot; KeeperBody saves are accepted only as explicitly
observed-only body contacts, never as fabricated SaveModel calculations.
"""
from __future__ import annotations

import argparse
import json
from collections import Counter
from pathlib import Path

OUTCOMES = {
    "GOAL", "SAVE", "OFF_TARGET", "BLOCK", "GOALKEEPER_ERROR", "OUT_OF_PLAY",
    # Explicit terminal possession/flight states are observed outcomes, not
    # missing data. They do not imply a goal, save, or shot-on-target credit.
    "ATTACK_CLAIM", "DEFENCE_CLAIM", "GOALKEEPER_CONTROL",
    "SHOT_STOPPED", "SHOT_TIMEOUT", "SHOT_SUPERSEDED",
}
SAVE_NUMERIC_FIELDS = (
    "reach_ratio", "speed_penalty", "settle", "goalkeeper_skill",
    "shooter_threat", "environment_handling_delta",
    "physics_save_probability", "physics_roll",
    "goalkeeper_condition_pct", "goalkeeper_jadedness",
    "scaled_reflexes", "scaled_handling", "scaled_concentration",
    "scaled_punching", "scaled_strength",
)
BODY_SAVE_NUMERIC_FIELDS = (
    "minute", "ball_speed", "ball_x", "ball_y", "ball_z",
    "ball_vx", "ball_vy", "ball_vz",
    "hit_normal_x", "hit_normal_y", "hit_normal_z", "hit_travel",
    "cushion", "rebound_x", "rebound_y", "rebound_z",
    "rebound_vx", "rebound_vy", "rebound_vz",
    "goalkeeper_x", "goalkeeper_y", "goalkeeper_z",
    "hit_x", "hit_y", "hit_z", "hit_along", "scaled_handling",
    "goalkeeper_reflexes_raw", "goalkeeper_handling_raw",
    "goalkeeper_one_on_ones_raw", "goalkeeper_aerial_reach_raw",
    "goalkeeper_punching_raw", "goalkeeper_positioning_raw",
    "goalkeeper_concentration_raw", "goalkeeper_agility_raw",
    "goalkeeper_strength_raw", "goalkeeper_condition_pct",
    "goalkeeper_jadedness",
)
TOLERANCE = 1e-4
EPL_REFERENCE_SHOTS_PER_MATCH = 25.01
EPL_REFERENCE_GOALS_PER_MATCH = 2.75


def key(row: dict) -> tuple[str, str, str]:
    match_key = str(row.get("match_key") or "")
    source_file = str(row.get("source_file") or match_key.split("::", 1)[0] or "")
    return (
        source_file.replace("/", "\\"),
        str(row.get("fixture_id") or ""),
        str(row.get("shot_id") or ""),
    )


def read_jsonl(path: Path) -> list[dict]:
    rows = []
    with path.open("r", encoding="utf-8-sig") as stream:
        for number, line in enumerate(stream, 1):
            if not line.strip():
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError as exc:
                raise ValueError(f"{path}:{number}: invalid JSON: {exc}") from exc
            if not isinstance(row, dict):
                raise ValueError(f"{path}:{number}: row is not an object")
            rows.append(row)
    return rows


def validate(match: dict, ledger: dict, inputs: list[dict],
             replay: list[dict], stats_audit: dict) -> dict:
    errors: list[str] = []
    fixtures = match.get("fixtures", [])
    fixture_ids = [str(row.get("fixture_id") or "") for row in fixtures]
    expected_ids = set(fixture_ids)
    if match.get("status") != "PASS":
        errors.append(f"match result status is {match.get('status')!r}, expected 'PASS'")
    if match.get("fixture_count") != 10 or match.get("successful_matches") != 10:
        errors.append(
            f"expected 10 completed fixtures; fixture_count={match.get('fixture_count')} "
            f"successful_matches={match.get('successful_matches')}"
        )
    if len(expected_ids) != 10 or "" in expected_ids:
        errors.append(f"fixture IDs are missing or duplicated: count={len(expected_ids)}")

    shots = [row for row in ledger.get("shots", []) if isinstance(row, dict)]
    ledger_fixtures = {str(row.get("fixture_id") or "") for row in shots}
    unknown_ledger_fixtures = ledger_fixtures - expected_ids
    if unknown_ledger_fixtures:
        errors.append(
            "ledger contains fixture IDs absent from successful match results: "
            + ", ".join(sorted(unknown_ledger_fixtures))
        )
    # A completed fixture may legitimately contain zero shots. Require every
    # ledger fixture to belong to the 10 completed fixtures, not the reverse.

    def index_rows(rows: list[dict], label: str) -> dict:
        indexed = {}
        for row in rows:
            k = key(row)
            if not all(k):
                errors.append(f"{label} row has incomplete fixture-scoped key: {k}")
                continue
            if k in indexed:
                errors.append(f"duplicate {label} key: {k}")
            indexed[k] = row
        return indexed

    ledger_by_key = index_rows(shots, "ledger")
    inputs_by_key = index_rows(inputs, "input")
    replay_by_key = index_rows(replay, "replay")
    if set(inputs_by_key) != set(ledger_by_key):
        errors.append(
            f"ledger/input key set mismatch: ledger={len(ledger_by_key)} "
            f"inputs={len(inputs_by_key)}"
        )
    if set(replay_by_key) != set(ledger_by_key):
        errors.append(
            f"ledger/replay key set mismatch: ledger={len(ledger_by_key)} "
            f"replay={len(replay_by_key)}"
        )

    outcome_counts: Counter[str] = Counter()
    status_counts: Counter[str] = Counter()
    save_rows = []
    calculated_save_rows = 0
    observed_only_body_save_rows = 0
    keeper_body_save_rows = 0
    deflection_save_rows = 0
    handling_rows = 0
    for k, shot in ledger_by_key.items():
        result = str(shot.get("actual_result") or "")
        outcome_counts[result] += 1
        if result not in OUTCOMES:
            errors.append(f"shot has unresolved/unsupported actual result {result!r}: {k}")
        if "INPUT" not in shot.get("observed_events", []):
            errors.append(f"shot has no strike INPUT event: {k}")

        input_row = inputs_by_key.get(k)
        replay_row = replay_by_key.get(k)
        if input_row is None or replay_row is None:
            continue
        if input_row.get("imputation") != "none":
            errors.append(f"input imputation policy is not 'none': {k}")
        readiness = input_row.get("readiness", {})
        has_save_event = bool(readiness.get("has_save_model_event"))
        has_body_save_event = bool(readiness.get("has_body_save_event"))
        has_handling_event = bool(readiness.get("has_handling_event"))
        status = str(replay_row.get("status") or "")
        status_counts[status] += 1

        if result == "SAVE":
            save_rows.append((k, shot, input_row, replay_row))
            raw_events = shot.get("raw_events", [])
            if not any(
                event.get("event") == "CREDIT"
                and event.get("outcome") == "SAVE"
                and event.get("source") == "PHYSICS_SAVE_CREDIT"
                for event in raw_events
            ):
                errors.append(f"actual SAVE has no PHYSICS_SAVE_CREDIT event: {k}")
            if not any(event.get("event") == "KEEPER_CONTACT" for event in raw_events):
                errors.append(f"actual SAVE has no committed keeper contact event: {k}")
            save_path_events = [event for event in raw_events if event.get("event") == "SAVE_PATH"]
            if len(save_path_events) != 1:
                errors.append(f"actual SAVE must have exactly one keyed SAVE_PATH event, found {len(save_path_events)}: {k}")
            elif save_path_events[-1].get("path") not in {"SAVE_MODEL", "KEEPER_BODY", "SAVE_MODEL_PLUS_KEEPER_BODY"}:
                errors.append(f"actual SAVE has unclassified/unsupported save path {save_path_events[-1].get('path')!r}: {k}")
            elif (
                str(save_path_events[-1].get("save_model_snapshot", "")).lower() != str(has_save_event).lower()
                or str(save_path_events[-1].get("body_save_snapshot", "")).lower() != str(has_body_save_event).lower()
                or str(save_path_events[-1].get("handling_snapshot", "")).lower() != str(has_handling_event).lower()
                or str(save_path_events[-1].get("deflection_snapshot", "")).lower() != str(bool(readiness.get("has_deflection_event"))).lower()
                or str(save_path_events[-1].get("contact_snapshot", "")).lower() != str(any(event.get("event") == "KEEPER_CONTACT" for event in raw_events)).lower()
                or str(save_path_events[-1].get("on_frame", "")).lower() != "true"
            ):
                errors.append(f"SAVE_PATH snapshot flags disagree with keyed raw events: {k}")
            if any(event.get("event") in {"SAVE_SNAPSHOT_MISSING", "SAVE_CONTACT_SNAPSHOT_MISSING", "HANDLING_SNAPSHOT_MISSING", "DEFLECTION_SNAPSHOT_MISSING"} for event in raw_events):
                errors.append(f"actual SAVE contains an unresolved save/contact snapshot diagnostic: {k}")

            body_events = [event for event in raw_events if event.get("event") == "BODY_SAVE"]
            body_event = body_events[-1] if body_events else {}
            contact_events = [event for event in raw_events if event.get("event") == "KEEPER_CONTACT"]
            contact_event = contact_events[-1] if contact_events else {}
            if has_body_save_event:
                keeper_body_save_rows += 1
                if not body_event:
                    errors.append(f"KeeperBody save readiness has no raw BODY_SAVE event: {k}")
                if body_event.get("on_frame") != "true":
                    errors.append(f"KeeperBody save does not explicitly record on_frame=true: {k}")
                body_keeper = body_event.get("goalkeeper")
                contact_keeper = contact_event.get("goalkeeper")
                body_shooter = body_event.get("shooter")
                if body_keeper in (None, "", "0") or contact_keeper != body_keeper:
                    errors.append(f"KeeperBody save and committed contact goalkeeper IDs differ or are missing: {k}")
                if body_shooter not in (None, "", "0") and str(body_shooter) != str(shot.get("shooter_id")):
                    errors.append(f"KeeperBody save shooter ID differs from the original strike: {k}")
                body_observations = input_row.get("live_body_save_observations") or {}
                body_replay = replay_row.get("keeper_body_replay") or {}
                if body_replay.get("status") != "MATCH":
                    errors.append(
                        f"KeeperBody physical replay did not match the captured rebound snapshot: "
                        f"{body_replay.get('status')!r}: {k}"
                    )
                for field in BODY_SAVE_NUMERIC_FIELDS:
                    if body_observations.get(field) is None:
                        errors.append(f"KeeperBody save is missing observed contact/profile field {field}: {k}")
                    if body_event.get(field) in (None, ""):
                        errors.append(f"raw KeeperBody event is missing contact/profile field {field}: {k}")
            if has_save_event:
                save_result = str(input_row.get("live_save_observations", {}).get("result") or "")
                handling_inputs = input_row.get("live_handling_inputs") or {}
                handling_result = str(handling_inputs.get("result") or "")
                deflection_saved = any(
                    event.get("event") == "DEFLECTION" and event.get("result") == "DEFLECTED"
                    for event in raw_events
                )
                contact_result = str(contact_event.get("result") or "").upper()
                if has_body_save_event:
                    valid_body_followup = (
                        save_result == "BEATEN"
                        or (save_result == "CONTACT_SAVE" and handling_result == "HOWLER")
                    )
                    if not valid_body_followup:
                        errors.append(
                            f"SaveModel and KeeperBody evidence have incompatible results "
                            f"(save={save_result}, handling={handling_result}): {k}"
                        )
                elif save_result == "CONTACT_SAVE":
                    if not has_handling_event:
                        errors.append(f"SaveModel CONTACT_SAVE has no handling decision event: {k}")
                    if handling_result == "HOWLER":
                        errors.append(f"SaveModel HOWLER has no subsequent KeeperBody save evidence: {k}")
                elif save_result != "BEATEN":
                    errors.append(f"credited SaveModel SAVE has unsupported physics result {save_result!r}: {k}")

                if save_result == "BEATEN":
                    deflection_observations = input_row.get("live_deflection_observations") or {}
                    if not readiness.get("has_deflection_event"):
                        errors.append(f"SaveModel BEATEN path is missing its deflection event: {k}")
                    if deflection_observations.get("result") not in {"DEFLECTED", "NO_DEFLECTION"}:
                        errors.append(f"SaveModel BEATEN path has no valid observed deflection result: {k}")
                    if deflection_observations.get("probability") is None:
                        errors.append(f"SaveModel BEATEN path is missing observed deflection probability: {k}")
                    if deflection_observations.get("roll") is None:
                        errors.append(f"SaveModel BEATEN path is missing observed deflection roll: {k}")
                    raw_deflection_results = {
                        event.get("result") for event in raw_events if event.get("event") == "DEFLECTION"
                    }
                    if deflection_observations.get("result") not in raw_deflection_results:
                        errors.append(f"prepared deflection result differs from raw event: {k}")
                    calculated_deflection = replay_row.get("deflection_probability")
                    observed_deflection = deflection_observations.get("probability")
                    if calculated_deflection is None or observed_deflection is None:
                        errors.append(f"deflection probability comparison is incomplete: {k}")
                    elif abs(float(calculated_deflection) - float(observed_deflection)) > TOLERANCE:
                        errors.append(
                            f"deflection probability delta exceeds {TOLERANCE}: {k} "
                            f"delta={float(calculated_deflection) - float(observed_deflection)}"
                        )
                    if not has_body_save_event:
                        if not deflection_saved or contact_result != "TIP":
                            errors.append(
                                f"SaveModel BEATEN credit has no committed deflection-save evidence: {k}"
                            )
                        else:
                            deflection_save_rows += 1
                if status != "CALCULATED":
                    errors.append(f"actual SaveModel SAVE is not CALCULATED ({status}): {k}")
                else:
                    calculated_save_rows += 1
                for field in SAVE_NUMERIC_FIELDS:
                    value = input_row.get("live_save_observations", {}).get(field)
                    if value is None:
                        value = input_row.get("live_save_model_inputs", {}).get(field)
                    if value is None:
                        errors.append(f"actual SaveModel SAVE is missing observed field {field}: {k}")
            elif has_body_save_event:
                if status != "OBSERVED_ONLY":
                    errors.append(f"KeeperBody-only save must remain OBSERVED_ONLY, got {status}: {k}")
                else:
                    observed_only_body_save_rows += 1
            else:
                errors.append(f"actual SAVE has neither a SaveModel snapshot nor a KeeperBody observation: {k}")

        if has_save_event and status != "CALCULATED":
            errors.append(f"SaveModel event was not replayed as CALCULATED ({status}): {k}")
        if status == "CALCULATED":
            # A calculated SaveModel snapshot can be followed by a later
            # outfield BLOCK (or another terminal fate). In that case the
            # SaveModel category is an intermediate physics result, not the
            # final shot category. Only credited SAVE rows require category
            # equivalence; all calculated rows still require numeric replay.
            if result == "SAVE" and replay_row.get("save_physics_category_match") is not True:
                errors.append(f"calculated save physics category mismatch: {k}")
            delta = replay_row.get("save_probability_delta")
            if delta is not None and abs(float(delta)) > TOLERANCE:
                errors.append(f"save probability delta exceeds {TOLERANCE}: {k} delta={delta}")
            xg_delta = replay_row.get("xg_delta")
            if xg_delta is not None and abs(float(xg_delta)) > TOLERANCE:
                errors.append(f"xG delta exceeds {TOLERANCE}: {k} delta={xg_delta}")
        if has_handling_event:
            handling_rows += 1
            if status == "CALCULATED" and replay_row.get("handling_probability_match") is not True:
                errors.append(f"handling probability comparison failed: {k}")

    if ledger.get("unkeyed_credit_diagnostics"):
        errors.append(
            f"applied SAVE credits without a shot key={len(ledger['unkeyed_credit_diagnostics'])}; "
            "cannot safely join them to a shot"
        )
    if not shots:
        errors.append("ledger contains no shot rows")
    if len(inputs) != len(shots):
        errors.append(f"input row count {len(inputs)} != ledger shot count {len(shots)}")
    if len(replay) != len(shots):
        errors.append(f"replay row count {len(replay)} != ledger shot count {len(shots)}")
    if stats_audit.get("status") != "PASS":
        errors.append(f"official player-stat audit status is {stats_audit.get('status')!r}")
    for field in ("mismatch_count", "keeper_identity_mismatch_count", "keeper_action_mismatch_count"):
        if int(stats_audit.get(field, -1)) != 0:
            errors.append(f"official player-stat audit {field}={stats_audit.get(field)}")
    if stats_audit.get("fixtures_checked") != 10:
        errors.append(f"official player-stat audit checked {stats_audit.get('fixtures_checked')} fixtures, expected 10")

    completed_matches = len(expected_ids)
    total_shots = sum(
        int(row.get("home_shots_total") or 0) + int(row.get("away_shots_total") or 0)
        for row in fixtures
    )
    total_goals = sum(
        int(round(float(row.get("home_score") or 0) + float(row.get("away_score") or 0)))
        for row in fixtures
    )
    shots_per_match = total_shots / completed_matches if completed_matches else 0.0
    goals_per_match = total_goals / completed_matches if completed_matches else 0.0

    return {
        "schema_version": 1,
        "status": "PASS" if not errors else "FAIL",
        "match_output_calibration": {
            "matches": completed_matches,
            "total_shots": total_shots,
            "shots_per_match": round(shots_per_match, 3),
            "epl_2025_26_reference_shots_per_match": EPL_REFERENCE_SHOTS_PER_MATCH,
            "shots_gap_per_match": round(shots_per_match - EPL_REFERENCE_SHOTS_PER_MATCH, 3),
            "shots_target_attainment_pct": round(shots_per_match / EPL_REFERENCE_SHOTS_PER_MATCH * 100, 1),
            "total_goals": total_goals,
            "goals_per_match": round(goals_per_match, 3),
            "epl_2025_26_reference_goals_per_match": EPL_REFERENCE_GOALS_PER_MATCH,
            "goals_gap_per_match": round(goals_per_match - EPL_REFERENCE_GOALS_PER_MATCH, 3),
            "goals_target_attainment_pct": round(goals_per_match / EPL_REFERENCE_GOALS_PER_MATCH * 100, 1),
            "imputation": "none",
        },
        "fixtures_expected": 10,
        "fixtures_completed": len(expected_ids),
        "shots": len(shots),
        "outcome_counts": dict(sorted(outcome_counts.items())),
        "replay_status_counts": dict(sorted(status_counts.items())),
        "actual_save_count": len(save_rows),
        "actual_saves_with_save_model_calculation": calculated_save_rows,
        "actual_saves_with_keeper_body_contact": keeper_body_save_rows,
        "actual_saves_with_deflection_credit": deflection_save_rows,
        "actual_saves_observed_only_keeper_body": observed_only_body_save_rows,
        "handling_events_checked": handling_rows,
        "official_player_stats_audit": {
            "status": stats_audit.get("status"),
            "fixtures_checked": stats_audit.get("fixtures_checked"),
            "stat_values_compared": stats_audit.get("stat_values_compared"),
            "mismatch_count": stats_audit.get("mismatch_count"),
            "keeper_identity_mismatch_count": stats_audit.get("keeper_identity_mismatch_count"),
            "keeper_action_mismatch_count": stats_audit.get("keeper_action_mismatch_count"),
        },
        "tolerance": TOLERANCE,
        "imputation": "none",
        "error_count": len(errors),
        "errors": errors,
    }


def self_test() -> None:
    fixtures = [f"fixture-{i}" for i in range(10)]
    match = {
        "status": "PASS", "fixture_count": 10, "successful_matches": 10,
        "fixtures": [
            {
                "fixture_id": fixture,
                "home_shots_total": 2 if i < 9 else 0,
                "away_shots_total": 1 if i < 9 else 0,
                "home_score": 1 if i < 9 else 0,
                "away_score": 0,
            }
            for i, fixture in enumerate(fixtures)
        ],
    }
    shots, inputs, replay = [], [], []
    for i, fixture in enumerate(fixtures):
        source = f"match-{i}.log"
        shot_id = f"{100+i}:{1000+i}"
        result = (
            "SAVE" if i == 0 else
            "OUT_OF_PLAY" if i == 1 else
            "ATTACK_CLAIM" if i == 2 else
            "SHOT_TIMEOUT" if i == 3 else
            "OFF_TARGET"
        )
        events = [{"event": "INPUT", "shot_id": shot_id}]
        fate_by_result = {
            "OUT_OF_PLAY": "out_of_play",
            "ATTACK_CLAIM": "claimed_attack",
            "SHOT_TIMEOUT": "timed_out",
        }
        if result in fate_by_result:
            events.append({"event": "FATE", "shot_id": shot_id, "outcome": fate_by_result[result]})
        readiness = {"has_save_model_event": i == 0, "has_handling_event": i == 0}
        row = {
            "source_file": source, "fixture_id": fixture, "shot_id": shot_id,
            "actual_result": result,
            "observed_events": ["INPUT", "FATE"] if result in fate_by_result else ["INPUT"],
            "raw_events": events,
        }
        inp = {
            "source_file": source, "fixture_id": fixture, "shot_id": shot_id,
            "imputation": "none", "readiness": readiness,
        }
        replay_row = {
            "match_key": f"{source}::{fixture}", "fixture_id": fixture,
            "shot_id": shot_id, "status": "OBSERVED_ONLY",
        }
        # Fixture 9 completes successfully with zero shots; it must not
        # create a phantom ledger row or fail fixture-set validation.
        if i == 9:
            continue
        if i == 0:
            save_values = {name: 0.5 for name in SAVE_NUMERIC_FIELDS}
            save_values["result"] = "CONTACT_SAVE"
            inp["live_save_observations"] = save_values
            inp["live_handling_inputs"] = {"result": "HELD"}
            inp["readiness"]["has_save_model_event"] = True
            inp["readiness"]["has_handling_event"] = True
            replay_row.update({
                "status": "CALCULATED", "save_physics_category_match": True,
                "handling_probability_match": True,
                "save_probability_delta": 0.000001, "xg_delta": 0.000001,
            })
            events.extend([
                {"event": "SAVE", "result": "CONTACT_SAVE"},
                {"event": "HANDLING", "result": "HELD"},
                {"event": "KEEPER_CONTACT", "result": "CATCH"},
                {"event": "SAVE_PATH", "path": "SAVE_MODEL", "save_model_snapshot": "true", "body_save_snapshot": "false", "handling_snapshot": "true", "deflection_snapshot": "false", "contact_snapshot": "true", "on_frame": "true"},
                {"event": "CREDIT", "outcome": "SAVE", "source": "PHYSICS_SAVE_CREDIT"},
            ])
            row["observed_events"].extend(["SAVE", "HANDLING", "KEEPER_CONTACT", "SAVE_PATH", "CREDIT"])
        shots.append(row)
        inputs.append(inp)
        replay.append(replay_row)
    # Add a second, KeeperBody-only save to fixture-1. It has a real
    # contact snapshot and credit, but deliberately no SaveModel probability.
    body_source, body_fixture, body_shot_id = "match-1.log", fixtures[1], "777:888"
    body_events = [
        {"event": "INPUT", "shot_id": body_shot_id},
        {"event": "BODY_SAVE", "shot_id": body_shot_id, "shooter": "777", "goalkeeper": "90", "on_frame": "true", "result": "BODY_CONTACT_SAVE", **{name: "0.5" for name in BODY_SAVE_NUMERIC_FIELDS}},
        {"event": "KEEPER_CONTACT", "shot_id": body_shot_id, "goalkeeper": "90", "result": "BLOCK"},
        {"event": "SAVE_PATH", "shot_id": body_shot_id, "path": "KEEPER_BODY", "save_model_snapshot": "false", "body_save_snapshot": "true", "handling_snapshot": "false", "deflection_snapshot": "false", "contact_snapshot": "true", "on_frame": "true"},
        {"event": "CREDIT", "shot_id": body_shot_id, "outcome": "SAVE", "source": "PHYSICS_SAVE_CREDIT"},
    ]
    shots.append({
        "source_file": body_source, "fixture_id": body_fixture, "shot_id": body_shot_id,
        "shooter_id": "777", "goalkeeper_id": "90",
        "actual_result": "SAVE", "observed_events": ["INPUT", "BODY_SAVE", "KEEPER_CONTACT", "SAVE_PATH", "CREDIT"],
        "raw_events": body_events,
    })
    inputs.append({
        "source_file": body_source, "fixture_id": body_fixture, "shot_id": body_shot_id,
        "imputation": "none",
        "readiness": {"has_save_model_event": False, "has_body_save_event": True, "has_handling_event": False},
        "live_body_save_observations": {name: 0.5 for name in BODY_SAVE_NUMERIC_FIELDS},
    })
    replay.append({
        "match_key": f"{body_source}::{body_fixture}", "fixture_id": body_fixture,
        "shot_id": body_shot_id, "status": "OBSERVED_ONLY",
        "keeper_body_replay": {"status": "MATCH", "position_delta": 0.0, "velocity_delta": 0.0},
    })
    # A SaveModel roll may be BEATEN and the later KeeperBody collision may
    # still keep the on-frame shot out. Preserve both facts and replay only
    # the original SaveModel calculation.
    mixed_source, mixed_fixture, mixed_shot_id = "match-2.log", fixtures[2], "889:990"
    mixed_values = {name: 0.5 for name in SAVE_NUMERIC_FIELDS}
    mixed_values["result"] = "BEATEN"
    mixed_events = [
        {"event": "INPUT", "shot_id": mixed_shot_id},
        {"event": "SAVE", "shot_id": mixed_shot_id, "result": "BEATEN"},
        {"event": "DEFLECTION", "shot_id": mixed_shot_id, "probability": "0.2", "roll": "0.8", "result": "NO_DEFLECTION"},
        {"event": "BODY_SAVE", "shot_id": mixed_shot_id, "shooter": "889", "goalkeeper": "91", "on_frame": "true", "result": "BODY_CONTACT_SAVE", **{name: "0.5" for name in BODY_SAVE_NUMERIC_FIELDS}},
        {"event": "KEEPER_CONTACT", "shot_id": mixed_shot_id, "goalkeeper": "91", "result": "BLOCK"},
        {"event": "SAVE_PATH", "shot_id": mixed_shot_id, "path": "SAVE_MODEL_PLUS_KEEPER_BODY", "save_model_snapshot": "true", "body_save_snapshot": "true", "handling_snapshot": "false", "deflection_snapshot": "true", "contact_snapshot": "true", "on_frame": "true"},
        {"event": "CREDIT", "shot_id": mixed_shot_id, "outcome": "SAVE", "source": "PHYSICS_SAVE_CREDIT"},
    ]
    shots.append({
        "source_file": mixed_source, "fixture_id": mixed_fixture, "shot_id": mixed_shot_id,
        "shooter_id": "889", "goalkeeper_id": "91",
        "actual_result": "SAVE", "observed_events": ["INPUT", "SAVE", "DEFLECTION", "BODY_SAVE", "KEEPER_CONTACT", "SAVE_PATH", "CREDIT"],
        "raw_events": mixed_events,
    })
    inputs.append({
        "source_file": mixed_source, "fixture_id": mixed_fixture, "shot_id": mixed_shot_id,
        "imputation": "none",
        "readiness": {"has_save_model_event": True, "has_body_save_event": True, "has_deflection_event": True, "has_handling_event": False},
        "live_save_observations": mixed_values,
        "live_deflection_observations": {"probability": 0.2, "roll": 0.8, "result": "NO_DEFLECTION"},
        "live_body_save_observations": {name: 0.5 for name in BODY_SAVE_NUMERIC_FIELDS},
    })
    replay.append({
        "match_key": f"{mixed_source}::{mixed_fixture}", "fixture_id": mixed_fixture,
        "shot_id": mixed_shot_id, "status": "CALCULATED",
        "keeper_body_replay": {"status": "MATCH", "position_delta": 0.0, "velocity_delta": 0.0},
        "save_physics_category_match": True, "save_probability_delta": 0.000001, "xg_delta": 0.000001,
        "deflection_probability": 0.2,
    })
    # A beaten SaveModel roll can still be credited as a save when the
    # keeper's fingertip deflects an on-frame shot away from goal.
    deflect_source, deflect_fixture, deflect_shot_id = "match-3.log", fixtures[3], "990:991"
    deflect_values = {name: 0.5 for name in SAVE_NUMERIC_FIELDS}
    deflect_values["result"] = "BEATEN"
    deflect_events = [
        {"event": "INPUT", "shot_id": deflect_shot_id},
        {"event": "SAVE", "shot_id": deflect_shot_id, "result": "BEATEN"},
        {"event": "DEFLECTION", "shot_id": deflect_shot_id, "result": "DEFLECTED"},
        {"event": "KEEPER_CONTACT", "shot_id": deflect_shot_id, "goalkeeper": "92", "result": "TIP"},
        {"event": "SAVE_PATH", "shot_id": deflect_shot_id, "path": "SAVE_MODEL", "save_model_snapshot": "true", "body_save_snapshot": "false", "handling_snapshot": "false", "deflection_snapshot": "true", "contact_snapshot": "true", "on_frame": "true"},
        {"event": "CREDIT", "shot_id": deflect_shot_id, "outcome": "SAVE", "source": "PHYSICS_SAVE_CREDIT"},
    ]
    shots.append({
        "source_file": deflect_source, "fixture_id": deflect_fixture, "shot_id": deflect_shot_id,
        "shooter_id": "990", "goalkeeper_id": "92", "actual_result": "SAVE",
        "observed_events": ["INPUT", "SAVE", "DEFLECTION", "KEEPER_CONTACT", "SAVE_PATH", "CREDIT"],
        "raw_events": deflect_events,
    })
    inputs.append({
        "source_file": deflect_source, "fixture_id": deflect_fixture, "shot_id": deflect_shot_id,
        "imputation": "none",
        "readiness": {"has_save_model_event": True, "has_body_save_event": False, "has_deflection_event": True, "has_handling_event": False},
        "live_save_observations": deflect_values,
        "live_deflection_observations": {"probability": 0.2, "roll": 0.1, "result": "DEFLECTED"},
    })
    replay.append({
        "match_key": f"{deflect_source}::{deflect_fixture}", "fixture_id": deflect_fixture,
        "shot_id": deflect_shot_id, "status": "CALCULATED",
        "save_physics_category_match": True, "save_probability_delta": 0.000001, "xg_delta": 0.000001,
        "deflection_probability": 0.2,
    })
    # A SaveModel BEATEN snapshot followed by a committed outfield block is
    # replayable, but it is not a credited SAVE and must not be compared as
    # though BLOCK were the SaveModel's terminal category.
    block_source, block_fixture, block_shot_id = "match-8.log", fixtures[8], "888:889"
    shots.append({
        "source_file": block_source, "fixture_id": block_fixture, "shot_id": block_shot_id,
        "shooter_id": "888", "actual_result": "BLOCK",
        "observed_events": ["INPUT", "SAVE", "KEEPER_CONTACT", "BLOCK", "FATE"],
        "raw_events": [
            {"event": "INPUT", "shot_id": block_shot_id},
            {"event": "SAVE", "shot_id": block_shot_id, "result": "BEATEN"},
            {"event": "KEEPER_CONTACT", "shot_id": block_shot_id, "result": "MISS"},
            {"event": "BLOCK", "shot_id": block_shot_id, "result": "BLOCK"},
            {"event": "FATE", "shot_id": block_shot_id, "outcome": "claimed_attack"},
        ],
    })
    inputs.append({
        "source_file": block_source, "fixture_id": block_fixture, "shot_id": block_shot_id,
        "imputation": "none", "readiness": {"has_save_model_event": True},
    })
    replay.append({
        "match_key": f"{block_source}::{block_fixture}", "fixture_id": block_fixture,
        "shot_id": block_shot_id, "status": "CALCULATED",
        "save_physics_category_match": False,
        "save_probability_delta": 0.000001, "xg_delta": 0.000001,
    })
    stats_audit = {
        "status": "PASS", "fixtures_checked": 10, "stat_values_compared": 60,
        "mismatch_count": 0, "keeper_identity_mismatch_count": 0,
        "keeper_action_mismatch_count": 0,
    }
    result = validate(match, {"shots": shots}, inputs, replay, stats_audit)
    assert result["status"] == "PASS", result["errors"]
    assert result["outcome_counts"]["ATTACK_CLAIM"] == 1
    assert result["outcome_counts"]["SHOT_TIMEOUT"] == 1
    assert result["match_output_calibration"]["total_shots"] == 27
    assert result["match_output_calibration"]["total_goals"] == 9
    assert result["match_output_calibration"]["shots_per_match"] == 2.7
    assert result["match_output_calibration"]["goals_per_match"] == 0.9
    unknown_fixture_shots = shots + [{
        **shots[0], "fixture_id": "not-in-match-results", "shot_id": "unknown:fixture",
    }]
    unknown_fixture_result = validate(
        match, {"shots": unknown_fixture_shots}, inputs, replay, stats_audit
    )
    assert any("ledger contains fixture IDs absent" in error for error in unknown_fixture_result["errors"])
    broken_inputs = [dict(row) for row in inputs]
    broken_inputs[0] = {
        **broken_inputs[0],
        "readiness": {"has_save_model_event": False, "has_body_save_event": False, "has_handling_event": False},
    }
    failed = validate(match, {"shots": shots}, broken_inputs, replay, stats_audit)
    assert failed["status"] == "FAIL"
    assert any("neither a SaveModel snapshot nor a KeeperBody observation" in error for error in failed["errors"])
    no_path_shots = [dict(row) for row in shots]
    no_path_shots[0] = {**no_path_shots[0], "raw_events": [event for event in no_path_shots[0]["raw_events"] if event.get("event") != "SAVE_PATH"]}
    no_path_result = validate(match, {"shots": no_path_shots}, inputs, replay, stats_audit)
    assert any("exactly one keyed SAVE_PATH" in error for error in no_path_result["errors"])
    print("[PASS] every credited SAVE requires one keyed, classified physical save path")
    print("[PASS] complete 10-fixture ledger/input/replay acceptance path")
    print("[PASS] KeeperBody save remains OBSERVED_ONLY without fabricated SaveModel values")
    print("[PASS] zero-shot completed fixtures are permitted; unknown fixture IDs are rejected")
    print("[PASS] credited SAVE without a SaveModel or KeeperBody observation is a hard failure")
    print("[PASS] observed inputs are preserved without imputation; CALCULATED and OBSERVED_ONLY paths remain distinct")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--matches", default="Log/shot_outcome_live_validation/match_10_results.json")
    parser.add_argument("--ledger", default="Log/shot_outcome_live_validation/live_shot_ledger.json")
    parser.add_argument("--inputs", default="Log/shot_outcome_live_validation/live_calculation_inputs.jsonl")
    parser.add_argument("--replay", default="Log/shot_outcome_live_validation/live_calculation_results.jsonl")
    parser.add_argument("--stats-audit", default="Log/shot_outcome_live_validation/live_player_stats_audit.json")
    parser.add_argument("--output", default="Log/shot_outcome_live_validation/complete_validation_audit.json")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    paths = [Path(args.matches), Path(args.ledger), Path(args.inputs),
             Path(args.replay), Path(args.stats_audit)]
    if not all(path.is_file() for path in paths):
        missing = [str(path) for path in paths if not path.is_file()]
        print("[INCOMPLETE] missing inputs: " + ", ".join(missing))
        return 2
    match, ledger, inputs, replay, stats_audit = (
        json.loads(paths[0].read_text(encoding="utf-8")),
        json.loads(paths[1].read_text(encoding="utf-8")),
        read_jsonl(paths[2]), read_jsonl(paths[3]),
        json.loads(paths[4].read_text(encoding="utf-8")),
    )
    result = validate(match, ledger, inputs, replay, stats_audit)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[{result['status']}] FIXTURES={result['fixtures_completed']}/10 "
          f"SHOTS={result['shots']} SAVES={result['actual_save_count']} "
          f"CALCULATED_SAVES={result['actual_saves_with_save_model_calculation']} "
          f"ERRORS={result['error_count']}")
    for error in result["errors"]:
        print(f"[FAIL] {error}")
    print(f"[INFO] OUTPUT={output}")
    return 0 if result["status"] == "PASS" else 3


if __name__ == "__main__":
    raise SystemExit(main())

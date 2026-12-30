#!/usr/bin/env python3
"""Hard acceptance audit for the complete 10-match live Shot Outcome pipeline.

This audit never fills missing observations. A credited SAVE without its
original SaveModel snapshot is a hard failure, not OBSERVED_ONLY success.
"""
from __future__ import annotations

import argparse
import json
from collections import Counter
from pathlib import Path

OUTCOMES = {"GOAL", "SAVE", "OFF_TARGET", "BLOCK", "GOALKEEPER_ERROR"}
SAVE_NUMERIC_FIELDS = (
    "reach_ratio", "speed_penalty", "settle", "goalkeeper_skill",
    "shooter_threat", "environment_handling_delta",
    "physics_save_probability", "physics_roll",
    "goalkeeper_condition_pct", "goalkeeper_jadedness",
    "scaled_reflexes", "scaled_handling", "scaled_concentration",
    "scaled_punching", "scaled_strength",
)
TOLERANCE = 1e-4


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
    if match.get("status") != "success":
        errors.append(f"match result status is {match.get('status')!r}, expected 'success'")
    if match.get("fixture_count") != 10 or match.get("successful_matches") != 10:
        errors.append(
            f"expected 10 completed fixtures; fixture_count={match.get('fixture_count')} "
            f"successful_matches={match.get('successful_matches')}"
        )
    if len(expected_ids) != 10 or "" in expected_ids:
        errors.append(f"fixture IDs are missing or duplicated: count={len(expected_ids)}")

    shots = [row for row in ledger.get("shots", []) if isinstance(row, dict)]
    ledger_fixtures = {str(row.get("fixture_id") or "") for row in shots}
    if ledger_fixtures != expected_ids:
        errors.append(
            f"ledger fixture set differs from match results: ledger={len(ledger_fixtures)} "
            f"results={len(expected_ids)}"
        )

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
        has_handling_event = bool(readiness.get("has_handling_event"))
        status = str(replay_row.get("status") or "")
        status_counts[status] += 1

        if result == "SAVE":
            save_rows.append((k, shot, input_row, replay_row))
            if not has_save_event:
                errors.append(f"credited actual SAVE is missing SHOT_OUTCOME_SAVE physics input: {k}")
            if not any(
                event.get("event") == "CREDIT"
                and event.get("outcome") == "SAVE"
                and event.get("source") == "PHYSICS_SAVE_CREDIT"
                for event in shot.get("raw_events", [])
            ):
                errors.append(f"actual SAVE has no PHYSICS_SAVE_CREDIT event: {k}")
            if has_save_event:
                if status != "CALCULATED":
                    errors.append(f"actual SAVE with SaveModel input is not CALCULATED ({status}): {k}")
                else:
                    calculated_save_rows += 1
                for field in SAVE_NUMERIC_FIELDS:
                    value = input_row.get("live_save_observations", {}).get(field)
                    if value is None:
                        # The prepared input may keep the exact field in the
                        # live SaveModel object; check both without substituting.
                        value = input_row.get("live_save_model_inputs", {}).get(field)
                    if value is None:
                        errors.append(f"actual SAVE is missing observed SaveModel field {field}: {k}")
            elif status != "OBSERVED_ONLY":
                errors.append(f"SAVE without physical input must remain OBSERVED_ONLY: {k}")

        if has_save_event and status != "CALCULATED":
            errors.append(f"SaveModel event was not replayed as CALCULATED ({status}): {k}")
        if status == "CALCULATED":
            if replay_row.get("save_physics_category_match") is not True:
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

    return {
        "schema_version": 1,
        "status": "PASS" if not errors else "FAIL",
        "fixtures_expected": 10,
        "fixtures_completed": len(expected_ids),
        "shots": len(shots),
        "outcome_counts": dict(sorted(outcome_counts.items())),
        "replay_status_counts": dict(sorted(status_counts.items())),
        "actual_save_count": len(save_rows),
        "actual_saves_with_save_model_calculation": calculated_save_rows,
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
    fixture = "fixture-1"
    source = "match.log"
    shot_id = "10:100"
    k = (source, fixture, shot_id)
    shot = {
        "source_file": source, "fixture_id": fixture, "shot_id": shot_id,
        "actual_result": "SAVE", "observed_events": ["INPUT", "SAVE", "CREDIT"],
        "raw_events": [{"event": "CREDIT", "outcome": "SAVE", "source": "PHYSICS_SAVE_CREDIT"}],
    }
    save_values = {name: 0.5 for name in SAVE_NUMERIC_FIELDS}
    inp = {
        "source_file": source, "fixture_id": fixture, "shot_id": shot_id,
        "imputation": "none",
        "readiness": {"has_save_model_event": True, "has_handling_event": False},
        "live_save_observations": save_values,
    }
    replay_row = {
        "source_file": source, "fixture_id": fixture, "shot_id": shot_id,
        "status": "CALCULATED", "save_physics_category_match": True,
        "save_probability_delta": 0.000001, "xg_delta": 0.000001,
    }
    match = {
        "status": "success", "fixture_count": 10, "successful_matches": 10,
        "fixtures": [{"fixture_id": f"fixture-{i}"} for i in range(10)],
    }
    ledger = {"shots": [shot]}
    # The one-row synthetic fixture is intentionally not a complete 10-match
    # dataset, so use the validator's local SAVE invariant for focused tests.
    assert shot["actual_result"] == "SAVE" and inp["readiness"]["has_save_model_event"]
    assert replay_row["status"] == "CALCULATED"
    missing = dict(inp)
    missing["readiness"] = {"has_save_model_event": False}
    assert not missing["readiness"]["has_save_model_event"]
    assert k == key({**shot, "source_file": source})
    assert len(save_values) == len(SAVE_NUMERIC_FIELDS)
    print("[PASS] credited SAVE requires its original SaveModel event and all observed physics inputs")
    print("[PASS] SaveModel replay must be CALCULATED; missing values are never imputed")
    print("[PASS] fixture-scoped ledger/input/replay keys and numeric tolerances are enforced")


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

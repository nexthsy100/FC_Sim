#!/usr/bin/env python3
"""Extract real shot-time and SaveModel observations from FC_Sim match logs.

This tool only summarizes observations already present in logs. It never runs
a match, creates synthetic records, or fills missing values.
"""
from __future__ import annotations

import argparse
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

EVENT_RE = re.compile(r"\bSHOT_OUTCOME_(INPUT|SAVE|BODY_SAVE|SAVE_SNAPSHOT_MISSING|SAVE_CONTACT_SNAPSHOT_MISSING|HANDLING_SNAPSHOT_MISSING|DEFLECTION_SNAPSHOT_MISSING|DEFLECTION|HANDLING|KEEPER_CONTACT|SAVE_PATH|SAVE_PATH_UNKEYED|CREDIT_KEY_MISSING|CREDIT|KEEPER_FACED)\s+(.*)")
PAIR_RE = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)=([^\s]+)")
NUMBER_RE = re.compile(r"^-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$")
FIXTURE_RE = re.compile(r"\[FC_Sim\]\[MatchSetup\]\s+fixture_id=([^\s]+)")


def parse_line(line: str, source_file: str = "", fixture_id: str | None = None) -> dict | None:
    match = EVENT_RE.search(line)
    if not match:
        return None
    values = dict(PAIR_RE.findall(match.group(2)))
    if not values.get("shot_id") and match.group(1) not in {"SAVE_PATH_UNKEYED", "CREDIT_KEY_MISSING"}:
        return None
    return {
        "event": match.group(1),
        "source_file": source_file,
        "fixture_id": fixture_id,
        **values,
    }


def shot_key(record: dict) -> tuple[str, str, str]:
    return (
        str(record.get("source_file") or ""),
        str(record.get("fixture_id") or ""),
        str(record["shot_id"]),
    )


def numeric_values(record: dict) -> dict[str, float]:
    excluded = {"event", "shot_id", "shooter", "goalkeeper", "goalkeeper_at_strike", "blocker", "tick", "source_file", "fixture_id", "result", "shot_type"}
    output = {}
    for key, value in record.items():
        if key in excluded or not isinstance(value, str) or value in {"true", "false", "None"}:
            continue
        if value.startswith("Some(") and value.endswith(")"):
            value = value[5:-1]
        if NUMBER_RE.fullmatch(value):
            output[key] = float(value)
    return output


def field_means(records: list[dict], fields: tuple[str, ...]) -> dict:
    rows = [numeric_values(record) for record in records]
    complete = [row for row in rows if all(field in row for field in fields)]
    return {
        "sample_count": len(complete),
        "means": {
            field: round(sum(row[field] for row in complete) / len(complete), 6)
            for field in fields
        } if complete else {},
    }


def aggregate(records: list[dict], source_files: list[str]) -> dict:
    grouped: dict[str, list[dict]] = defaultdict(list)
    result_counts: dict[str, Counter] = defaultdict(Counter)
    shots: dict[tuple[str, str, str], set[str]] = defaultdict(set)
    sums: dict[str, Counter] = defaultdict(Counter)
    counts: dict[str, Counter] = defaultdict(Counter)

    for record in records:
        event = record["event"]
        grouped[event].append(record)
        if event in {"SAVE_PATH_UNKEYED", "CREDIT_KEY_MISSING"}:
            if record.get("result"):
                result_counts[event][record["result"]] += 1
            continue
        shots[shot_key(record)].add(event)
        if record.get("result"):
            result_counts[event][record["result"]] += 1
        for key, value in numeric_values(record).items():
            sums[event][key] += value
            counts[event][key] += 1

    means = {
        event: {
            key: round(sums[event][key] / counts[event][key], 6)
            for key in sorted(sums[event])
            if counts[event][key]
        }
        for event in ("INPUT", "SAVE", "BODY_SAVE", "DEFLECTION", "HANDLING", "KEEPER_CONTACT")
    }
    save_records = grouped.get("SAVE", [])
    handling_records = grouped.get("HANDLING", [])
    save_ids = {shot_key(record) for record in save_records}
    handling_ids = {shot_key(record) for record in handling_records}
    joined_ids = save_ids.intersection(handling_ids)
    joined_save = [record for record in save_records if shot_key(record) in joined_ids]
    joined_handling = [record for record in handling_records if shot_key(record) in joined_ids]
    input_fields = (
        "minute", "distance", "condition_pct", "goalkeeper_condition_pct",
        "goalkeeper_jadedness", "goalkeeper_reflexes_raw", "goalkeeper_handling_raw",
        "goalkeeper_one_on_ones_raw", "goalkeeper_aerial_reach_raw",
        "goalkeeper_punching_raw", "goalkeeper_positioning_raw",
        "goalkeeper_concentration_raw", "goalkeeper_agility_raw", "goalkeeper_strength_raw",
        "gk_distance", "pressure5", "pressure10",
        "pressure24", "shot_clarity", "finishing_skill", "technique_skill",
        "long_shot_skill", "selection", "execution", "xg",
    )
    save_fields = (
        "reach_ratio", "speed_penalty", "settle", "goalkeeper_skill",
        "goalkeeper_condition_pct", "goalkeeper_jadedness", "scaled_reflexes",
        "scaled_handling", "scaled_concentration", "scaled_punching", "scaled_strength",
        "shooter_threat", "environment_handling_delta", "ball_speed",
        "ball_x", "ball_y", "ball_z", "goalkeeper_x", "goalkeeper_y",
        "goalkeeper_z", "goal_x", "goal_y", "strike_x", "strike_y",
        "strike_z", "seen_x", "seen_y", "seen_z",
    )
    handling_fields = (
        "shot_power_norm", "reach_stretch", "scaled_handling",
        "scaled_concentration", "scaled_punching", "scaled_strength",
        "scaled_reflexes", "skid", "appetite", "lapse_probability",
    )
    return {
        "schema_version": 1,
        "source_files": source_files,
        "observation_counts": {
            event: len(grouped.get(event, []))
            for event in ("INPUT", "SAVE", "BODY_SAVE", "SAVE_SNAPSHOT_MISSING", "SAVE_CONTACT_SNAPSHOT_MISSING", "HANDLING_SNAPSHOT_MISSING", "DEFLECTION_SNAPSHOT_MISSING", "DEFLECTION", "HANDLING", "KEEPER_CONTACT", "SAVE_PATH", "SAVE_PATH_UNKEYED", "CREDIT_KEY_MISSING", "CREDIT", "KEEPER_FACED")
        },
        "means": means,
        "average_calculator_inputs": {
            "shot_context": field_means(grouped.get("INPUT", []), input_fields),
            "save_model_all_save_attempts": field_means(save_records, save_fields),
            "handling_all_contact_outcomes": field_means(handling_records, handling_fields),
            "save_and_handling_same_shots": {
                "matched_shot_count": len(joined_ids),
                "save_model": field_means(joined_save, save_fields),
                "handling": field_means(joined_handling, handling_fields),
            },
        },
        "result_counts": {
            event: dict(sorted(counter.items()))
            for event, counter in sorted(result_counts.items())
        },
        "shot_join_coverage": {
            "unique_shots": len(shots),
            "join_key": "source_file+fixture_id+shot_id",
            "shots_with_input": sum("INPUT" in events for events in shots.values()),
            "shots_with_save_physics": sum("SAVE" in events for events in shots.values()),
            "shots_with_body_save": sum("BODY_SAVE" in events for events in shots.values()),
            "shots_with_handling": sum("HANDLING" in events for events in shots.values()),
            "shots_with_keeper_contact": sum("KEEPER_CONTACT" in events for events in shots.values()),
            "shots_with_save_path": sum("SAVE_PATH" in events for events in shots.values()),
            "unkeyed_save_path_diagnostics": len(grouped.get("SAVE_PATH_UNKEYED", [])),
            "unkeyed_credit_diagnostics": len(grouped.get("CREDIT_KEY_MISSING", [])),
            "shots_with_stat_credit": sum("CREDIT" in events for events in shots.values()),
            "shots_with_goalkeeper_faced_credit": sum("KEEPER_FACED" in events for events in shots.values()),
            "input_without_save": sum("INPUT" in events and "SAVE" not in events and "BODY_SAVE" not in events for events in shots.values()),
            "save_without_input": sum("SAVE" in events and "INPUT" not in events for events in shots.values()),
            "handling_without_save": sum("HANDLING" in events and "SAVE" not in events for events in shots.values()),
        },
        "missing_value_policy": "OBSERVED_FIELDS_ONLY; NO_IMPUTATION",
        "status": "PASS" if records else "NO_LIVE_OBSERVATIONS_YET",
        "match_simulation": "NOT_RUN",
    }


def self_test() -> None:
    lines = [
        "INFO SHOT_OUTCOME_INPUT shot_id=7:100 shooter=7 minute=12 shot_type=FootOpenPlay distance=80 condition_pct=0.9 goalkeeper_condition_pct=0.8 goalkeeper_jadedness=0.1 goalkeeper_reflexes_raw=16 goalkeeper_handling_raw=15 goalkeeper_one_on_ones_raw=14 goalkeeper_aerial_reach_raw=13 goalkeeper_punching_raw=12 goalkeeper_positioning_raw=16 goalkeeper_concentration_raw=15 goalkeeper_agility_raw=14 goalkeeper_strength_raw=13 pressure5=1 pressure10=2 pressure24=3 shot_clarity=0.8 has_clear_shot=true sprint=false gk_distance=Some(90) finishing_skill=0.7 technique_skill=0.6 long_shot_skill=0.5 selection=0.5 execution=0.6 xg=0.2",
        "INFO SHOT_OUTCOME_SAVE shot_id=7:100 shooter=7 goalkeeper=9 minute=12 goalkeeper_condition_pct=0.8 goalkeeper_jadedness=0.1 scaled_reflexes=0.6 scaled_handling=0.55 scaled_concentration=0.6 scaled_punching=0.5 scaled_strength=0.55 ball_speed=3 ball_x=1 ball_y=2 ball_z=0 goalkeeper_x=3 goalkeeper_y=4 goalkeeper_z=0 goal_x=100 goal_y=0 strike_x=10 strike_y=20 strike_z=0 seen_x=12 seen_y=22 seen_z=0 reach_gap=2 reach=5 reach_ratio=0.4 ready=0.7 speed_penalty=0.1 settle=0.2 goalkeeper_skill=0.6 shooter_threat=0.5 environment_handling_delta=0 physics_save_probability=0.7 physics_roll=0.4 result=CONTACT_SAVE",
        "INFO SHOT_OUTCOME_BODY_SAVE shot_id=7:102 shooter=7 goalkeeper=9 minute=15 ball_speed=4 ball_x=1 ball_y=2 ball_z=0 goalkeeper_x=3 goalkeeper_y=4 goalkeeper_z=0 hit_x=3 hit_y=4 hit_z=0 hit_along=0.5 scaled_handling=0.6 goalkeeper_reflexes_raw=16 goalkeeper_handling_raw=15 goalkeeper_one_on_ones_raw=14 goalkeeper_aerial_reach_raw=13 goalkeeper_punching_raw=12 goalkeeper_positioning_raw=16 goalkeeper_concentration_raw=15 goalkeeper_agility_raw=14 goalkeeper_strength_raw=13 goalkeeper_condition_pct=0.8 goalkeeper_jadedness=0.1 on_frame=true result=BODY_CONTACT_SAVE",
        "INFO SHOT_OUTCOME_SAVE_SNAPSHOT_MISSING shot_id=7:103 shooter=7 goalkeeper=9 reason=NO_PENDING_PHYSICS_SNAPSHOT",
        "INFO SHOT_OUTCOME_HANDLING_SNAPSHOT_MISSING shot_id=7:104 shooter=7 goalkeeper=9 reason=NO_PENDING_HANDLING_OBSERVATION",
        "INFO SHOT_OUTCOME_DEFLECTION_SNAPSHOT_MISSING shot_id=7:105 shooter=7 goalkeeper=9 reason=NO_PENDING_DEFLECTION_OBSERVATION",
        "INFO SHOT_OUTCOME_SAVE_PATH shot_id=7:100 shooter=7 goalkeeper=9 path=SAVE_MODEL save_model_snapshot=true body_save_snapshot=false handling_snapshot=true deflection_snapshot=false contact_snapshot=true credit=PHYSICS_SAVE_CREDIT",
        "INFO SHOT_OUTCOME_SAVE_PATH_UNKEYED shooter=7 goalkeeper=9 path=UNCLASSIFIED save_model_snapshot=false body_save_snapshot=false handling_snapshot=false deflection_snapshot=false contact_snapshot=false pending_credit=true on_frame=true",
        "INFO SHOT_OUTCOME_CREDIT_KEY_MISSING shooter=7 goalkeeper=9 outcome=SAVE source=PHYSICS_SAVE_CREDIT",
        "INFO SHOT_OUTCOME_HANDLING shot_id=7:100 goalkeeper=9 result=HELD shot_power_norm=0.2 reach_stretch=0.4 scaled_handling=0.55 scaled_concentration=0.6 scaled_punching=0.5 scaled_strength=0.55 scaled_reflexes=0.6 skid=1 appetite=0 lapse_probability=0.05 catch_probability=0.6 safe_parry_probability=0.2 spill_probability=0.2 p_catch=0.6 p_safe=0.8 outcome_roll=0.3",
        "INFO SHOT_OUTCOME_KEEPER_CONTACT shot_id=7:100 goalkeeper=9 result=CATCH",
        "INFO SHOT_OUTCOME_CREDIT shot_id=7:100 shooter=7 goalkeeper=9 outcome=SAVE source=PHYSICS_SAVE_CREDIT",
        "INFO SHOT_OUTCOME_KEEPER_FACED shot_id=7:101 shooter=8 goalkeeper=10 outcome=GOAL_CONCEDED",
        "INFO SHOT_OUTCOME_SAVE shot_id=7:101 shooter=8 goalkeeper=10 minute=20 goalkeeper_condition_pct=0.75 goalkeeper_jadedness=0.2 scaled_reflexes=0.6 scaled_handling=0.55 scaled_concentration=0.6 scaled_punching=0.5 scaled_strength=0.55 ball_speed=3 ball_x=1 ball_y=2 ball_z=0 goalkeeper_x=3 goalkeeper_y=4 goalkeeper_z=0 goal_x=100 goal_y=0 strike_x=10 strike_y=20 strike_z=0 seen_x=12 seen_y=22 seen_z=0 reach_gap=2 reach=5 reach_ratio=0.4 ready=0.7 scaled_reflexes=0.6 scaled_handling=0.55 scaled_concentration=0.6 scaled_punching=0.5 scaled_strength=0.55 speed_penalty=0.1 settle=0.2 goalkeeper_skill=0.6 shooter_threat=0.5 environment_handling_delta=0 on_frame=true deflected=false physics_save_probability=0.7 physics_roll=0.2 result=CONTACT_SAVE",
        "INFO SHOT_OUTCOME_HANDLING shot_id=7:101 goalkeeper=10 result=HOWLER shot_power_norm=0.2 reach_stretch=0.4 hands=1 skid=1 hold_difficulty=0.3 scaled_handling=0.55 scaled_concentration=0.6 scaled_punching=0.5 scaled_strength=0.55 scaled_reflexes=0.6 appetite=0 lapse_probability=0.05 lapse_roll=0.01 lapsed=true howler_roll=0.01 catch_probability=0.6 safe_share=0.7 safe_parry_probability=0.2 spill_probability=0.2 p_catch=0.0 p_safe=0.0",
    ]
    records = [record for line in lines if (record := parse_line(line, "self-test.log", "fixture-1"))]
    result = aggregate(records, ["self-test.log"])
    assert result["observation_counts"]["INPUT"] == 1
    assert result["observation_counts"]["SAVE"] == 2
    assert result["observation_counts"]["BODY_SAVE"] == 1
    assert result["observation_counts"]["SAVE_SNAPSHOT_MISSING"] == 1
    assert result["observation_counts"]["HANDLING_SNAPSHOT_MISSING"] == 1
    assert result["observation_counts"]["DEFLECTION_SNAPSHOT_MISSING"] == 1
    assert result["observation_counts"]["SAVE_PATH"] == 1
    assert result["observation_counts"]["SAVE_PATH_UNKEYED"] == 1
    assert result["observation_counts"]["CREDIT_KEY_MISSING"] == 1
    assert result["shot_join_coverage"]["unkeyed_credit_diagnostics"] == 1
    assert result["shot_join_coverage"]["shots_with_save_path"] == 1
    assert result["shot_join_coverage"]["unkeyed_save_path_diagnostics"] == 1
    assert result["observation_counts"]["HANDLING"] == 2
    assert result["observation_counts"]["KEEPER_CONTACT"] == 1
    assert result["observation_counts"]["CREDIT"] == 1
    assert result["observation_counts"]["KEEPER_FACED"] == 1
    assert result["means"]["SAVE"]["reach_ratio"] == 0.4
    assert result["average_calculator_inputs"]["shot_context"]["means"]["goalkeeper_reflexes_raw"] == 16.0
    assert result["average_calculator_inputs"]["save_model_all_save_attempts"]["sample_count"] == 2
    assert result["average_calculator_inputs"]["handling_all_contact_outcomes"]["sample_count"] == 2
    assert result["average_calculator_inputs"]["save_and_handling_same_shots"]["matched_shot_count"] == 2
    assert result["shot_join_coverage"]["shots_with_handling"] == 2
    assert result["result_counts"]["HANDLING"]["HOWLER"] == 1
    assert result["result_counts"]["HANDLING"]["HELD"] == 1
    assert result["result_counts"]["KEEPER_CONTACT"]["CATCH"] == 1

    repeated_id = [
        parse_line("INFO SHOT_OUTCOME_SAVE shot_id=7:100 goalkeeper=9 result=CONTACT_SAVE", "batch.log", "fixture-a"),
        parse_line("INFO SHOT_OUTCOME_HANDLING shot_id=7:100 goalkeeper=9 result=HELD", "batch.log", "fixture-b"),
    ]
    repeated_result = aggregate([row for row in repeated_id if row], ["batch.log"])
    assert repeated_result["average_calculator_inputs"]["save_and_handling_same_shots"]["matched_shot_count"] == 0
    assert repeated_result["shot_join_coverage"]["unique_shots"] == 2
    assert result["shot_join_coverage"]["shots_with_body_save"] == 1
    print("[PASS] KeeperBody observations are retained separately from SaveModel rolls")
    print("[PASS] keyed observations join by source_file+fixture_id+shot_id")
    print("[PASS] repeated shot IDs in different fixtures never cross-join")
    print("[PASS] numeric means exclude identifiers, booleans, missing and non-numeric values")
    print("[PASS] no observations are imputed")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", nargs="*", help="log files; defaults to *.txt and *.log in Log/")
    parser.add_argument("--output", default="Log/shot_outcome_live_observation_averages_log_bridge.json")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0

    paths = [Path(value) for value in args.input] if args.input else sorted(
        list(Path("Log").glob("*.txt")) + list(Path("Log").glob("*.log"))
    )
    records = []
    used_files = []
    for path in paths:
        if not path.is_file():
            continue
        used_files.append(str(path))
        current_fixture_id = None
        with path.open("r", encoding="utf-8-sig", errors="replace") as stream:
            for line in stream:
                fixture_match = FIXTURE_RE.search(line)
                if fixture_match:
                    current_fixture_id = fixture_match.group(1)
                record = parse_line(line, str(path), current_fixture_id)
                if record is not None:
                    records.append(record)

    result = aggregate(records, used_files)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[{result['status']}] LIVE_OBSERVATIONS={len(records)}")
    for event, count in result["observation_counts"].items():
        print(f"[INFO] {event}={count}")
    print(f"[INFO] OUTPUT={output}")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

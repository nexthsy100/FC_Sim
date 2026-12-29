#!/usr/bin/env python3
"""Select only complete, keyed shot opportunities for the Outcome stage.

Missing or invalid fields exclude that opportunity only. No defaults or inferred
match context are introduced. This is an input gate, not an Outcome simulator.
"""
from __future__ import annotations

import argparse
import csv
import json
import math
from collections import Counter
from pathlib import Path

DEFAULT_INPUT = "Log/shot_player_decision_inputs.jsonl"
DEFAULT_JOINED = "Log/shot_outcome_joined_opportunities.csv"
DEFAULT_ROSTER = "data/k_league_2027/runtime_players.json"
DEFAULT_OUTPUT = "Log/shot_outcome_eligible_inputs.jsonl"
DEFAULT_REPORT = "Log/shot_outcome_eligibility_report.json"

REQUIRED_CONTEXT = (
    "shot_type", "minute", "condition_pct", "goalkeeper_condition_pct", "goalkeeper_jadedness",
    "pressure_count_5u", "pressure_count_10u",
    "shot_clarity", "has_clear_shot",
    "is_sprinting_or_recent_sprint",
)
OPTIONAL_OUTCOME_FACTS = ("on_target", "blocked")
SAVE_MODEL_INPUT_FIELDS = (
    "reach_ratio", "speed_penalty", "settle",
    "shooter_threat", "environment_handling_delta",
)
SHOT_TYPES = {
    "FootOpenPlay", "Header", "Volley", "OneVOne", "Cutback",
    "SetPieceHeader", "LongShot", "Rebound", "Penalty", "DirectFreeKick",
}
REQUIRED_ATTACKER = {
    "technical": {"finishing", "technique", "first_touch", "long_shots"},
    "mental": {"composure", "decisions", "concentration"},
    "physical": {"balance", "agility", "strength", "stamina", "natural_fitness"},
}
REQUIRED_KEEPER = {
    "goalkeeping": {"reflexes", "handling", "one_on_ones", "aerial_reach",
                   "punching", "kicking", "throwing", "rushing_out",
                   "command_of_area", "communication", "eccentricity"},
    "technical": {"passing", "first_touch"},
    "mental": {"positioning", "anticipation", "concentration", "decisions",
               "composure", "bravery", "teamwork", "vision", "determination"},
    "physical": {"agility", "acceleration", "pace", "jumping_reach",
                 "strength", "balance", "stamina", "natural_fitness"},
}


def present_number(value: object) -> bool:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return False
    return math.isfinite(float(value))


def valid_context(row: dict) -> list[str]:
    missing = []
    for key in REQUIRED_CONTEXT:
        value = row.get(key)
        if value is None:
            missing.append(key)
        elif key in {"minute", "pressure_count_5u", "pressure_count_10u"}:
            if not present_number(value) or float(value) < 0:
                missing.append(key)
        elif key in {"condition_pct", "goalkeeper_condition_pct", "shot_clarity"}:
            if not present_number(value) or not 0.0 <= float(value) <= 1.0:
                missing.append(key)
        elif key == "goalkeeper_jadedness":
            if not present_number(value) or not 0.0 <= float(value) <= 10000.0:
                missing.append(key)
        elif key in {"has_clear_shot", "is_sprinting_or_recent_sprint"}:
            if not isinstance(value, bool):
                missing.append(key)
        elif key == "shot_type" and value not in SHOT_TYPES:
            missing.append(key)
    if not present_number(row.get("distance")) or float(row.get("distance", -1)) < 0:
        missing.append("distance")
    save_inputs = row.get("save_model_inputs")
    if not isinstance(save_inputs, dict):
        missing.append("save_model_inputs")
    else:
        for key in SAVE_MODEL_INPUT_FIELDS:
            value = save_inputs.get(key)
            if not present_number(value):
                missing.append(f"save_model_inputs.{key}")
        for key in ("reach_ratio", "shooter_threat"):
            value = save_inputs.get(key)
            if present_number(value) and not 0.0 <= float(value) <= 1.0:
                missing.append(f"save_model_inputs.{key}")
    # These are post-shot facts, not pre-shot inputs. Preserve them when
    # present, but never exclude a calculable opportunity because the
    # trajectory/block resolver has not yet supplied its final facts.
    for key in OPTIONAL_OUTCOME_FACTS:
        if row.get(key) is not None and not isinstance(row.get(key), bool):
            missing.append(f"invalid_outcome_fact:{key}")
    return sorted(set(missing))


def skill_missing(attributes: object, required: dict[str, set[str]]) -> list[str]:
    if not isinstance(attributes, dict):
        return ["source_attributes"]
    missing = []
    for group, names in required.items():
        values = attributes.get(group)
        if not isinstance(values, dict):
            missing.extend(f"{group}.{name}" for name in sorted(names))
            continue
        missing.extend(f"{group}.{name}" for name in sorted(names - values.keys()))
        for name in names.intersection(values):
            if not present_number(values[name]):
                missing.append(f"{group}.{name}")
    return sorted(missing)


def prepare(input_path: Path, joined_path: Path, roster_path: Path,
            output_path: Path, report_path: Path) -> dict:
    roster_data = json.loads(roster_path.read_text(encoding="utf-8-sig"))
    roster = {str(p["player_id"]): p for p in roster_data["players"] if p.get("player_id") is not None}
    source = {}
    with input_path.open("r", encoding="utf-8-sig") as stream:
        for line_no, line in enumerate(stream, 1):
            if not line.strip():
                continue
            row = json.loads(line)
            key = row.get("opportunity_key")
            if not isinstance(key, str) or not key or key in source:
                raise ValueError(f"input line {line_no}: missing or duplicate opportunity_key")
            source[key] = row

    eligible = 0
    exclusions = Counter()
    seen = set()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with joined_path.open("r", encoding="utf-8-sig", newline="") as stream, \
            output_path.open("w", encoding="utf-8") as target:
        reader = csv.DictReader(stream)
        required_join = {"opportunity_key", "player_id", "decision_outcome",
                         "opponent_goalkeeper_id", "opponent_goalkeeper_status"}
        if not required_join.issubset(set(reader.fieldnames or [])):
            raise ValueError("joined CSV is missing required identity/decision columns")
        for line_no, joined in enumerate(reader, 2):
            key = joined["opportunity_key"]
            if key in seen:
                raise ValueError(f"joined line {line_no}: duplicate opportunity_key {key!r}")
            seen.add(key)
            row = source.get(key)
            if row is None:
                raise ValueError(f"joined line {line_no}: unknown source opportunity_key {key!r}")
            if str(row.get("player_id")) != joined["player_id"]:
                raise ValueError(f"joined line {line_no}: player_id mismatch for {key!r}")

            reasons = []
            if joined["decision_outcome"] != "SHOOT":
                reasons.append("DECISION_NOT_SHOOT")
            attacker = roster.get(joined["player_id"])
            if attacker is None:
                reasons.append("ATTACKER_NOT_IN_RUNTIME_ROSTER")
            else:
                attacker_missing = skill_missing(attacker.get("source_attributes"), REQUIRED_ATTACKER)
                if attacker_missing:
                    reasons.append("ATTACKER_SKILLS_INCOMPLETE")
            corpus_skills = row.get("attacker_source_skills")
            required_corpus_skills = {
                "finishing", "technique", "first_touch", "long_shots",
                "composure", "decisions", "concentration", "balance", "agility", "strength",
            }
            if not isinstance(corpus_skills, dict) or not required_corpus_skills.issubset(corpus_skills):
                reasons.append("ATTACKER_CORPUS_SKILL_SNAPSHOT_INCOMPLETE")
            if joined["opponent_goalkeeper_status"] != "MATCHED_RUNTIME_ROSTER_GK" or not joined["opponent_goalkeeper_id"]:
                reasons.append("OPPONENT_GOALKEEPER_UNRESOLVED")
                keeper = None
            else:
                keeper = roster.get(joined["opponent_goalkeeper_id"])
                if keeper is None or str(keeper.get("position", "")).upper() != "GK":
                    reasons.append("OPPONENT_GOALKEEPER_NOT_IN_RUNTIME_ROSTER")
                    keeper = None
                elif str(keeper.get("club_id")) != joined.get("opponent_club_id"):
                    reasons.append("OPPONENT_GOALKEEPER_CLUB_MISMATCH")
                    keeper = None
                if keeper is not None and skill_missing(keeper.get("source_attributes"), REQUIRED_KEEPER):
                    reasons.append("GOALKEEPER_SKILLS_INCOMPLETE")
            context_missing = valid_context(row)
            if context_missing:
                reasons.extend(f"MISSING_OR_INVALID_CONTEXT:{field}" for field in context_missing)

            if reasons:
                exclusions.update(reasons)
                continue

            # Keep source skills and context together with the exact keyed decision
            # and verified roster snapshots. No row-order joins or guessed values.
            record = {
                "schema_version": 1,
                "opportunity_key": key,
                "player_id": joined["player_id"],
                "decision_outcome": joined["decision_outcome"],
                "attacker_source_attributes": attacker["source_attributes"],
                "attacker_corpus_skill_snapshot": row["attacker_source_skills"],
                "goalkeeper_id": joined["opponent_goalkeeper_id"],
                "goalkeeper_source_attributes": keeper["source_attributes"],
                "context": {name: row[name] for name in REQUIRED_CONTEXT},
                "outcome_facts": {name: row.get(name) for name in OPTIONAL_OUTCOME_FACTS},
                "save_model_inputs": row["save_model_inputs"],
                "distance": row["distance"],
                "gk_distance": row.get("gk_distance"),
                "matchup_provenance": "PROVISIONAL_REFERENCE_FIXTURE",
                "outcome_calculation_status": "INPUT_GATE_ONLY_PHYSICS_STAGE_AVAILABLE_HANDLING_STAGE_PENDING",
            }
            target.write(json.dumps(record, ensure_ascii=False, separators=(",", ":")) + "\n")
            eligible += 1

    missing_joined = set(source) - seen
    if missing_joined:
        raise ValueError(f"joined CSV omitted {len(missing_joined)} source opportunities")
    report = {
        "input_opportunities": len(source),
        "joined_opportunities": len(seen),
        "eligible_opportunities": eligible,
        "excluded_opportunities": len(source) - eligible,
        "exclusion_reason_counts": dict(sorted(exclusions.items())),
        "eligible_output": str(output_path),
        "calculation_performed": False,
        "production_profile_adapter": "PHYSICS_SAVE_STAGE_ONLY_HANDLING_DISPOSITION_STAGE_NOT_IMPLEMENTED_REQUIRES_LIVE_MATCHPLAYER_AND_SAVE_SNAPSHOT",
        "match_simulation": "NOT_RUN",
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return report


def self_test() -> None:
    complete_pre_shot = {
        "shot_type": "FootOpenPlay", "minute": 20, "condition_pct": 0.9,
        "goalkeeper_condition_pct": 0.88, "goalkeeper_jadedness": 0,
        "pressure_count_5u": 1, "pressure_count_10u": 2,
        "shot_clarity": 0.8, "has_clear_shot": True,
        "is_sprinting_or_recent_sprint": False,
        "save_model_inputs": {"reach_ratio": 0.4, "speed_penalty": 0.08, "settle": 0.02,
                              "shooter_threat": 0.5,
                              "environment_handling_delta": 0.0},
        "distance": 88.0,
    }
    assert valid_context(complete_pre_shot) == []
    assert valid_context({**complete_pre_shot, "on_target": True, "blocked": False}) == []
    assert valid_context({**complete_pre_shot, "on_target": "yes"}) == ["invalid_outcome_fact:on_target"]
    missing = valid_context({"distance": 10})
    assert set(missing) == set(REQUIRED_CONTEXT) | {"save_model_inputs"}
    invalid_physics = valid_context({
        "shot_type": "FootOpenPlay", "minute": 20, "condition_pct": 0.9,
        "goalkeeper_condition_pct": 0.88, "goalkeeper_jadedness": 0,
        "pressure_count_5u": 1, "pressure_count_10u": 2,
        "shot_clarity": 0.8, "has_clear_shot": True,
        "is_sprinting_or_recent_sprint": False,
        "distance": 88.0, "save_model_inputs": {"reach_ratio": 0.4},
    })
    assert "save_model_inputs.speed_penalty" in invalid_physics
    assert skill_missing({"goalkeeping": {"reflexes": 12}}, REQUIRED_KEEPER)
    complete_keeper = {group: {key: 10 for key in keys} for group, keys in REQUIRED_KEEPER.items()}
    assert not skill_missing(complete_keeper, REQUIRED_KEEPER)
    print("[PASS] complete pre-shot context accepted without defaults")
    print("[PASS] post-shot facts are optional and validated when present")
    print("[PASS] missing context rejected with field-level reasons")
    print("[PASS] live trajectory/save-model inputs required without imputation")
    print("[PASS] goalkeeper skill completeness enforced")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default=DEFAULT_INPUT)
    parser.add_argument("--joined", default=DEFAULT_JOINED)
    parser.add_argument("--roster", default=DEFAULT_ROSTER)
    parser.add_argument("--output", default=DEFAULT_OUTPUT)
    parser.add_argument("--report", default=DEFAULT_REPORT)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    report = prepare(Path(args.input), Path(args.joined), Path(args.roster),
                     Path(args.output), Path(args.report))
    print("[PASS] OUTCOME_INPUT_ELIGIBILITY_FILTER")
    print(f"[INFO] INPUT={report['input_opportunities']} JOINED={report['joined_opportunities']}")
    print(f"[INFO] ELIGIBLE={report['eligible_opportunities']} EXCLUDED={report['excluded_opportunities']}")
    for reason, count in report["exclusion_reason_counts"].items():
        print(f"[EXCLUDED] {reason}={count}")
    print(f"[INFO] REPORT={args.report}")
    print("[INFO] OUTCOME_CALCULATION=NOT_RUN")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

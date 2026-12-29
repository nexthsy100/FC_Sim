#!/usr/bin/env python3
"""Join Rust shot-decision outcomes to source opportunities and reference matchups by key.

This is a keyed data join, never a row-order join. Unresolved goalkeeper rows
are retained with their explicit status and empty goalkeeper ID.
"""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

INPUT_DEFAULT = "Log/shot_player_decision_inputs.jsonl"
DECISION_DEFAULT = "Log/shot_outcome_decision_opportunities.csv"
MATCHUP_DEFAULT = "Log/shot_outcome_reference_matchups.csv"
OUTPUT_DEFAULT = "Log/shot_outcome_joined_opportunities.csv"
PROFILE_DEFAULT = "epl_reference"
FIELDS = [
    "profile", "opportunity_key", "player_id", "player_name", "player_position",
    "attacking_club_id", "reference_fixture_id", "fixture_date", "competition_id",
    "round_number", "opponent_club_id", "opponent_goalkeeper_id",
    "opponent_goalkeeper_name", "opponent_goalkeeper_lineup_id",
    "opponent_goalkeeper_status", "scenario_class", "distance",
    "decision_outcome", "decision_reason",
]


def load_input_keys(path: Path) -> dict[str, str]:
    keys: dict[str, str] = {}
    with path.open("r", encoding="utf-8-sig") as stream:
        for line_no, line in enumerate(stream, 1):
            if not line.strip():
                continue
            row = json.loads(line)
            key = row.get("opportunity_key")
            player_id = str(row.get("player_id", ""))
            if not isinstance(key, str) or not key.strip():
                raise ValueError(f"input line {line_no}: missing opportunity_key")
            if key in keys:
                raise ValueError(f"input line {line_no}: duplicate opportunity_key {key!r}")
            if not player_id:
                raise ValueError(f"input line {line_no}: missing player_id")
            keys[key] = player_id
    if not keys:
        raise ValueError("input corpus is empty")
    return keys


def load_matchups(path: Path) -> dict[str, dict[str, str]]:
    result = {}
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        for line_no, row in enumerate(csv.DictReader(stream), 2):
            player_id = row.get("player_id", "")
            if not player_id or player_id in result:
                raise ValueError(f"matchup line {line_no}: missing or duplicate player_id")
            result[player_id] = row
    return result


def join(input_keys: dict[str, str], decisions_path: Path,
         matchups: dict[str, dict[str, str]], output_path: Path,
         expected_profile: str) -> tuple[int, int]:
    seen = set()
    output_keys = set()
    unresolved_gk = 0
    rows = 0
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with decisions_path.open("r", encoding="utf-8-sig", newline="") as source, \
            output_path.open("w", encoding="utf-8", newline="") as target:
        reader = csv.DictReader(source)
        writer = csv.DictWriter(target, fieldnames=FIELDS)
        writer.writeheader()
        required = {"profile", "opportunity_key", "scenario_class", "distance", "outcome", "decision_reason"}
        if not required.issubset(set(reader.fieldnames or [])):
            raise ValueError("Rust decision CSV is missing required output columns")
        for line_no, decision in enumerate(reader, 2):
            profile = decision.get("profile", "")
            if profile != expected_profile:
                raise ValueError(f"decision CSV line {line_no}: expected profile {expected_profile!r}, got {profile!r}")
            key = decision.get("opportunity_key", "")
            if key not in input_keys:
                raise ValueError(f"decision CSV line {line_no}: unknown opportunity_key {key!r}")
            if key in output_keys:
                raise ValueError(f"decision CSV line {line_no}: duplicate opportunity_key {key!r} for profile")
            output_keys.add(key)
            player_id = input_keys[key]
            matchup = matchups.get(player_id)
            if matchup is None:
                raise ValueError(f"decision CSV line {line_no}: player {player_id!r} has no reference matchup row")
            keeper_status = matchup.get("opponent_goalkeeper_status", "")
            unresolved_gk += int(keeper_status != "MATCHED_RUNTIME_ROSTER_GK")
            writer.writerow({
                "profile": profile,
                "opportunity_key": key,
                "player_id": player_id,
                "player_name": matchup.get("player_name", ""),
                "player_position": matchup.get("player_position", ""),
                "attacking_club_id": matchup.get("attacking_club_id", ""),
                "reference_fixture_id": matchup.get("reference_fixture_id", ""),
                "fixture_date": matchup.get("fixture_date", ""),
                "competition_id": matchup.get("competition_id", ""),
                "round_number": matchup.get("round_number", ""),
                "opponent_club_id": matchup.get("opponent_club_id", ""),
                "opponent_goalkeeper_id": matchup.get("opponent_goalkeeper_id", ""),
                "opponent_goalkeeper_name": matchup.get("opponent_goalkeeper_name", ""),
                "opponent_goalkeeper_lineup_id": matchup.get("opponent_goalkeeper_lineup_id", ""),
                "opponent_goalkeeper_status": keeper_status,
                "scenario_class": decision.get("scenario_class", ""),
                "distance": decision.get("distance", ""),
                "decision_outcome": decision.get("outcome", ""),
                "decision_reason": decision.get("decision_reason", ""),
            })
            rows += 1
    missing = set(input_keys) - output_keys
    if missing:
        raise ValueError(f"Rust decision replay omitted {len(missing)} source opportunity keys")
    if rows != len(input_keys):
        raise ValueError(f"joined row count mismatch: expected {len(input_keys)}, got {rows}")
    return rows, unresolved_gk


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default=INPUT_DEFAULT)
    parser.add_argument("--decisions", default=DECISION_DEFAULT)
    parser.add_argument("--matchups", default=MATCHUP_DEFAULT)
    parser.add_argument("--output", default=OUTPUT_DEFAULT)
    parser.add_argument("--profile", default=PROFILE_DEFAULT)
    args = parser.parse_args()
    input_keys = load_input_keys(Path(args.input))
    matchups = load_matchups(Path(args.matchups))
    rows, unresolved = join(input_keys, Path(args.decisions), matchups, Path(args.output), args.profile)
    print(f"[PASS] KEYED_DECISION_MATCHUP_JOIN")
    print(f"[PASS] INPUT_OPPORTUNITY_KEYS={len(input_keys)}")
    print(f"[PASS] JOINED_ROWS={rows}")
    print(f"[INFO] PROFILE={args.profile}")
    print(f"[INFO] UNRESOLVED_OPPONENT_GK_ROWS={unresolved}")
    print("[INFO] JOIN_METHOD=OPPORTUNITY_KEY_NOT_ROW_ORDER")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    print(f"[PASS] OUTPUT={args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

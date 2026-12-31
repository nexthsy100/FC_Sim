#!/usr/bin/env python3
"""Audit whether the existing shot-decision corpus can safely feed a shot-outcome lab.

This is an input-contract check, not a match simulation and not a goal predictor.
It deliberately refuses to invent opponent keepers, shot geometry, or pressure counts.
"""
from __future__ import annotations

import argparse
import csv
import json
from collections import Counter
from pathlib import Path

from test_scope import EXCLUDED_TEST_CLUB_IDS, is_test_player_in_scope

SCENARIOS_PER_PLAYER = 480
REQUIRED_ATTACKER_SKILLS = {
    "finishing", "technique", "long_shots", "first_touch",
    "composure", "decisions", "concentration", "balance", "agility", "strength",
}
REQUIRED_PRE_SHOT_CONTEXT = {
    "shot_type", "condition_pct",
    "pressure_count_5u", "pressure_count_10u", "shot_clarity",
    "has_clear_shot", "save_model_inputs",
}
OPTIONAL_POST_SHOT_FACTS = {"on_target", "blocked"}


def audit(roster_path: Path, corpus_path: Path, matchups_path: Path) -> tuple[list[str], list[str], dict]:
    roster_data = json.loads(roster_path.read_text(encoding="utf-8-sig"))
    players = roster_data.get("players") if isinstance(roster_data, dict) else None
    if not isinstance(players, list) or not players:
        raise ValueError("runtime roster has no players array")
    roster = {str(p.get("player_id", "")): p for p in players if p.get("player_id") is not None}
    test_roster = [p for p in players if is_test_player_in_scope(p)]
    goalkeepers = [p for p in test_roster if str(p.get("position", "")).upper() == "GK"]
    missing_gk = [
        str(p.get("player_id", "")) for p in goalkeepers
        if not isinstance(p.get("source_attributes", {}).get("goalkeeping"), dict)
        or not {"reflexes", "handling", "one_on_ones", "aerial_reach"}.issubset(
            p.get("source_attributes", {}).get("goalkeeping", {})
        )
    ]
    errors: list[str] = []
    blockers: list[str] = []
    rows = 0
    block_count = Counter()
    missing_skill_fields = Counter()
    missing_context_fields = Counter()
    missing_post_shot_fields = Counter()
    first_player = None
    opportunity_keys = set()
    with corpus_path.open("r", encoding="utf-8-sig") as stream:
        for line_no, line in enumerate(stream, 1):
            if not line.strip():
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError as exc:
                errors.append(f"line {line_no}: invalid JSON: {exc}")
                continue
            pid = str(row.get("player_id", ""))
            opportunity_key = row.get("opportunity_key")
            if not isinstance(opportunity_key, str) or not opportunity_key.strip():
                errors.append(f"line {line_no}: missing opportunity_key")
            elif opportunity_key in opportunity_keys:
                errors.append(f"line {line_no}: duplicate opportunity_key {opportunity_key!r}")
            else:
                opportunity_keys.add(opportunity_key)
            if pid not in roster:
                errors.append(f"line {line_no}: player_id {pid!r} is not in runtime roster")
            elif not is_test_player_in_scope(roster[pid]):
                errors.append(f"line {line_no}: excluded test-scope club {roster[pid].get('club_id')!r} entered corpus")
            if rows % SCENARIOS_PER_PLAYER == 0:
                if first_player is not None and block_count[first_player] != SCENARIOS_PER_PLAYER:
                    errors.append(f"player block {first_player}: expected {SCENARIOS_PER_PLAYER}, got {block_count[first_player]}")
                first_player = pid
            elif pid != first_player:
                errors.append(f"line {line_no}: player rows are not contiguous 480-row blocks")
            block_count[pid] += 1
            skills = row.get("attacker_source_skills")
            if not isinstance(skills, dict):
                missing_skill_fields["attacker_source_skills"] += 1
            else:
                for key in REQUIRED_ATTACKER_SKILLS - skills.keys():
                    missing_skill_fields[key] += 1
            for key in REQUIRED_PRE_SHOT_CONTEXT:
                if key not in row or row[key] is None:
                    missing_context_fields[key] += 1
            for key in OPTIONAL_POST_SHOT_FACTS:
                if row.get(key) is None:
                    missing_post_shot_fields[key] += 1
                elif not isinstance(row[key], bool):
                    errors.append(f"line {line_no}: invalid post-shot fact {key!r}")
            rows += 1
    if first_player is not None and block_count[first_player] != SCENARIOS_PER_PLAYER:
        errors.append(f"player block {first_player}: expected {SCENARIOS_PER_PLAYER}, got {block_count[first_player]}")
    if rows == 0:
        errors.append("corpus is empty")
    if missing_gk:
        errors.append(f"{len(missing_gk)} roster goalkeepers lack required source stopping attributes")
    if missing_skill_fields:
        blockers.append("Attacker source-skill snapshot is incomplete; regenerate corpus with the updated generator.")
    if missing_context_fields:
        blockers.append("Pre-shot outcome inputs are missing: " + ", ".join(sorted(missing_context_fields)))
    if not goalkeepers:
        errors.append("runtime roster contains no goalkeepers")
    matchup_by_player = {}
    unresolved_keeper_players = set()
    with matchups_path.open("r", encoding="utf-8-sig", newline="") as stream:
        for line_no, row in enumerate(csv.DictReader(stream), 2):
            pid = row.get("player_id", "")
            if not pid or pid in matchup_by_player:
                errors.append(f"matchup CSV line {line_no}: missing or duplicate player_id {pid!r}")
                continue
            attacker = roster.get(pid)
            if row.get("attacking_club_id") in EXCLUDED_TEST_CLUB_IDS or row.get("opponent_club_id") in EXCLUDED_TEST_CLUB_IDS:
                errors.append(f"matchup CSV line {line_no}: excluded test-scope club entered reference matchup")
            if not attacker or str(attacker.get("club_id")) != row.get("attacking_club_id"):
                errors.append(f"matchup CSV line {line_no}: attacking player club mismatch")
            keeper_status = row.get("opponent_goalkeeper_status", "")
            keeper_id = row.get("opponent_goalkeeper_id", "")
            if keeper_status == "MATCHED_RUNTIME_ROSTER_GK":
                keeper = roster.get(keeper_id)
                if not keeper or str(keeper.get("position", "")).upper() != "GK":
                    errors.append(f"matchup CSV line {line_no}: matched opponent goalkeeper is not a runtime GK")
                elif str(keeper.get("club_id")) != row.get("opponent_club_id"):
                    errors.append(f"matchup CSV line {line_no}: opponent goalkeeper club mismatch")
            elif keeper_status in {"UNRESOLVED_SYNTHETIC_PLACEHOLDER", "LINEUP_GK_NOT_IN_RUNTIME_ROSTER"} and not keeper_id:
                unresolved_keeper_players.add(pid)
            else:
                errors.append(f"matchup CSV line {line_no}: invalid goalkeeper status/id combination")
            if row.get("matchup_mode") != "FIRST_SCHEDULED_FIXTURE_REFERENCE_NOT_LIVE_MATCH":
                errors.append(f"matchup CSV line {line_no}: unexpected matchup provenance")
            matchup_by_player[pid] = row
    missing_matchups = sorted(set(block_count) - set(matchup_by_player))
    individual_matchup_blockers = []
    if missing_matchups:
        individual_matchup_blockers.append(f"{len(missing_matchups)} corpus players have no reference fixture/opponent-GK mapping.")
    if unresolved_keeper_players.intersection(block_count):
        individual_matchup_blockers.append(f"{len(unresolved_keeper_players.intersection(block_count))} corpus players have an unresolved opponent goalkeeper in the provisional lineup/runtime roster.")
    report = {
        "roster_players": len(players),
        "test_scope_roster_players": len(test_roster),
        "excluded_roster_players": len(players) - len(test_roster),
        "excluded_test_clubs": sorted(EXCLUDED_TEST_CLUB_IDS),
        "roster_goalkeepers": len(goalkeepers),
        "corpus_rows": rows,
        "unique_corpus_players": len(block_count),
        "unique_opportunity_keys": len(opportunity_keys),
        "reference_matchup_players": len(matchup_by_player),
        "corpus_players_missing_reference_matchup": len(missing_matchups),
        "corpus_players_missing_reference_goalkeeper": len(unresolved_keeper_players.intersection(block_count)),
        "reference_matchup_mode": "FIRST_SCHEDULED_FIXTURE_REFERENCE_NOT_LIVE_MATCH",
        "expected_rows": len(block_count) * SCENARIOS_PER_PLAYER,
        "attacker_skill_missing_counts": dict(sorted(missing_skill_fields.items())),
        "pre_shot_context_missing_counts": dict(sorted(missing_context_fields.items())),
        "post_shot_fact_missing_counts": dict(sorted(missing_post_shot_fields.items())),
        "individual_matchup_blockers": individual_matchup_blockers,
        "errors": errors,
        "blockers": blockers,
        "average_profile_audit": "SEPARATE_RUNTIME_ROSTER_AGGREGATION",
        "outcome_ready": not errors and not blockers,
        "match_simulation": "NOT_RUN",
    }
    return errors, blockers, report


def self_test() -> None:
    assert "on_target" not in REQUIRED_PRE_SHOT_CONTEXT
    assert "blocked" not in REQUIRED_PRE_SHOT_CONTEXT
    assert OPTIONAL_POST_SHOT_FACTS == {"on_target", "blocked"}
    assert not is_test_player_in_scope({"club_id": "PAJU_FRONTIER"})
    assert is_test_player_in_scope({"club_id": "CHUNGNAM_ASAN"})
    print("[PASS] post-shot facts are not required pre-shot inputs")
    print("[PASS] post-shot facts are tracked separately")
    print("[PASS] excluded clubs are rejected from corpus and matchup audit")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--roster", default="data/k_league_2027/runtime_players.json")
    parser.add_argument("--corpus", default="Log/shot_player_decision_inputs.jsonl")
    parser.add_argument("--matchups", default="Log/shot_outcome_reference_matchups.csv")
    parser.add_argument("--report", default="Log/shot_outcome_input_audit.json")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    errors, blockers, report = audit(Path(args.roster), Path(args.corpus), Path(args.matchups))
    target = Path(args.report)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[{'PASS' if not errors else 'FAIL'}] ROSTER_AND_CORPUS_INTEGRITY")
    print(f"[INFO] PLAYERS={report['unique_corpus_players']} ROWS={report['corpus_rows']}")
    print(f"[INFO] GOALKEEPERS={report['roster_goalkeepers']}")
    print(f"[INFO] REFERENCE_MATCHUP_PLAYERS={report['reference_matchup_players']} UNRESOLVED_GK_PLAYERS={report['corpus_players_missing_reference_goalkeeper']}")
    print(f"[INFO] POST_SHOT_FACT_MISSING={sum(report['post_shot_fact_missing_counts'].values())} (OPTIONAL)")
    for item in errors:
        print(f"[ERROR] {item}")
    for item in blockers:
        print(f"[BLOCKED] {item}")
    print(f"[RESULT] OUTCOME_READY={'YES' if report['outcome_ready'] else 'NO'}")
    print(f"[INFO] MATCH_SIMULATION=NOT_RUN")
    print(f"[INFO] REPORT={target}")
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())

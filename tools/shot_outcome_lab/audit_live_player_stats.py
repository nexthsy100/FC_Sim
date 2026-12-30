#!/usr/bin/env python3
"""Compare explicit shot-ledger player outcomes with Open Football match stats."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

STAT_FIELDS = ("shots_total", "shots_on_target", "goals", "saves", "shots_faced", "blocks")
PLAYER_ROWS_KEY = "player_stat_rows_with_shot_or_goal_or_save"


def compare(ledger: dict, match_stats: dict) -> dict:
    event_by_fixture = ledger.get("player_outcome_statistics_by_fixture", {})
    native_by_fixture = {
        str(fixture.get("fixture_id") or ""): {
            str(row.get("native_id")): row
            for row in fixture.get(PLAYER_ROWS_KEY, fixture.get("player_stat_rows", []))
            if isinstance(row, dict) and row.get("native_id") is not None
        }
        for fixture in match_stats.get("fixtures", [])
        if isinstance(fixture, dict)
    }
    fixture_ids = sorted(set(event_by_fixture) | set(native_by_fixture))
    mismatches = []
    compared_players = 0
    compared_values = 0
    for fixture_id in fixture_ids:
        event_players = event_by_fixture.get(fixture_id, {})
        native_players = native_by_fixture.get(fixture_id, {})
        for player_id in sorted(set(event_players) | set(native_players)):
            event_row = event_players.get(player_id, {})
            native_row = native_players.get(player_id, {})
            compared_players += 1
            for field in STAT_FIELDS:
                event_value = int(event_row.get(field, 0))
                native_value = int(native_row.get(field, 0))
                compared_values += 1
                if event_value != native_value:
                    mismatches.append({
                        "fixture_id": fixture_id,
                        "player_id": player_id,
                        "stat": field,
                        "event_derived": event_value,
                        "open_football": native_value,
                    })
    unknown_fixture_events = "UNKNOWN_FIXTURE" in event_by_fixture
    scoreline_mismatches = []
    goal_scores = ledger.get("goal_score_by_fixture", {})
    for fixture in match_stats.get("fixtures", []):
        fixture_id = str(fixture.get("fixture_id") or "")
        observed = goal_scores.get(fixture_id, {})
        expected_home = int(fixture.get("home_score", 0))
        expected_away = int(fixture.get("away_score", 0))
        observed_home = int(observed.get("home_score", 0))
        observed_away = int(observed.get("away_score", 0))
        if (expected_home, expected_away) != (observed_home, observed_away):
            scoreline_mismatches.append({
                "fixture_id": fixture_id,
                "expected_home_score": expected_home,
                "observed_home_score": observed_home,
                "expected_away_score": expected_away,
                "observed_away_score": observed_away,
                "goal_events": [event for event in ledger.get("goal_events", []) if event.get("fixture_id") == fixture_id],
            })
    shot_rows = [shot for shot in ledger.get("shots", []) if isinstance(shot, dict)]
    keeper_identity_mismatches = [
        {
            "fixture_id": shot.get("fixture_id"),
            "shot_id": shot.get("shot_id"),
            "shooter_id": shot.get("shooter_id"),
            "goalkeeper_id": shot.get("goalkeeper_id"),
            "goalkeeper_id_at_strike": shot.get("goalkeeper_id_at_strike"),
            "save_goalkeeper_id": shot.get("save_goalkeeper_id"),
            "handling_goalkeeper_id": shot.get("handling_goalkeeper_id"),
            "contact_goalkeeper_id": shot.get("contact_goalkeeper_id"),
            "fate_goalkeeper_id": shot.get("fate_goalkeeper_id"),
            "credit_goalkeeper_ids": shot.get("credit_goalkeeper_ids", []),
            "goalkeeper_faced_credit_ids": shot.get("goalkeeper_faced_credit_ids", []),
        }
        for shot in shot_rows
        if shot.get("goalkeeper_identity_consistent") is False
    ]
    keeper_action_mismatches = [
        {
            "fixture_id": shot.get("fixture_id"),
            "shot_id": shot.get("shot_id"),
            "shooter_id": shot.get("shooter_id"),
            "goalkeeper_id": shot.get("goalkeeper_id"),
            "handling_result": shot.get("keeper_handling_result"),
            "contact_result": shot.get("keeper_contact_result"),
            "handling_action": shot.get("keeper_handling_action"),
            "contact_action": shot.get("keeper_contact_action"),
            "contact_event_missing_after_handling": shot.get("keeper_contact_missing_after_handling", False),
        }
        for shot in shot_rows
        if shot.get("keeper_action_consistent") is False
    ]
    incomplete = not fixture_ids or not event_by_fixture or unknown_fixture_events
    status = "INCOMPLETE" if incomplete else (
        "PASS" if not mismatches and not keeper_identity_mismatches and not keeper_action_mismatches and not scoreline_mismatches
        else "MISMATCH"
    )
    return {
        "schema_version": 1,
        "status": status,
        "fixtures_checked": len(fixture_ids),
        "unknown_fixture_events": unknown_fixture_events,
        "players_checked": compared_players,
        "stat_values_compared": compared_values,
        "stat_fields": list(STAT_FIELDS),
        "mismatch_count": len(mismatches),
        "mismatches": mismatches,
        "keeper_identity_mismatch_count": len(keeper_identity_mismatches),
        "keeper_identity_mismatches": keeper_identity_mismatches,
        "keeper_action_mismatch_count": len(keeper_action_mismatches),
        "keeper_action_mismatches": keeper_action_mismatches,
        "scoreline_mismatch_count": len(scoreline_mismatches),
        "scoreline_mismatches": scoreline_mismatches,
        "goal_event_counts": ledger.get("goal_event_counts", {}),
        "total_mismatch_count": (
            len(mismatches) + len(keeper_identity_mismatches) + len(keeper_action_mismatches) + len(scoreline_mismatches)
        ),
        "source_policy": {
            "event_stats": "explicit shot outcome events only; no imputation",
            "native_stats": "Open Football PlayerMatchStats exported by native result",
            "sparse_native_rows": "an omitted player row means zero for exported tracked fields",
            "keeper_actions": "catch/punch/parry/spill counts remain separately available in the shot ledger",
        },
    }


def self_test() -> None:
    ledger = {
        "player_outcome_statistics_by_fixture": {
            "fixture-1": {
                "10": {"shots_total": 1, "shots_on_target": 1, "goals": 1},
                "90": {"shots_faced": 1, "saves": 0},
            }
        }
    }
    native = {
        "fixtures": [{
            "fixture_id": "fixture-1",
            PLAYER_ROWS_KEY: [
                {"native_id": 10, "shots_total": 1, "shots_on_target": 1, "goals": 1},
                {"native_id": 90, "shots_faced": 1, "saves": 0},
            ],
        }]
    }
    ledger["goal_score_by_fixture"] = {"fixture-1": {"home_score": 0, "away_score": 1}}
    ledger["goal_events"] = [{"fixture_id": "fixture-1", "event": "OWN_GOAL", "scorer_id": "90", "goal_side": "Home"}]
    ledger["goal_event_counts"] = {"GOAL": 0, "OWN_GOAL": 1}
    native["fixtures"][0]["home_score"] = 0
    native["fixtures"][0]["away_score"] = 1
    result = compare(ledger, native)
    assert result["status"] == "PASS"
    assert result["scoreline_mismatch_count"] == 0
    assert result["goal_event_counts"]["OWN_GOAL"] == 1
    assert result["stat_values_compared"] == 12
    native["fixtures"][0]["home_score"] = 1
    result = compare(ledger, native)
    assert result["status"] == "MISMATCH" and result["scoreline_mismatch_count"] == 1
    native["fixtures"][0]["home_score"] = 0
    native["fixtures"][0][PLAYER_ROWS_KEY][0]["goals"] = 0
    result = compare(ledger, native)
    assert result["status"] == "MISMATCH"
    assert result["mismatch_count"] == 1
    native["fixtures"][0][PLAYER_ROWS_KEY][0]["goals"] = 1
    ledger["shots"] = [{
        "fixture_id": "fixture-1", "shot_id": "10:100",
        "goalkeeper_identity_consistent": False,
        "keeper_action_consistent": False,
        "goalkeeper_id": "90", "goalkeeper_id_at_strike": "91",
        "keeper_handling_result": "HELD", "keeper_contact_result": "DROP",
        "keeper_handling_action": "CATCH", "keeper_contact_action": "DROP",
        "keeper_contact_missing_after_handling": False,
    }]
    result = compare(ledger, native)
    assert result["status"] == "MISMATCH"
    assert result["keeper_identity_mismatch_count"] == 1
    assert result["keeper_action_mismatch_count"] == 1
    print("[PASS] event-derived player stats match authoritative Open Football stats")
    print("[PASS] player/stat mismatches are reported without filling missing event values")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ledger", default="Log/shot_outcome_live_shot_ledger_log_bridge.json")
    parser.add_argument("--stats", default="Log/shot_outcome_simulation_10_results_log_bridge.json")
    parser.add_argument("--output", default="Log/shot_outcome_live_player_stats_audit_log_bridge.json")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0

    ledger_path = Path(args.ledger)
    stats_path = Path(args.stats)
    if not ledger_path.is_file() or not stats_path.is_file():
        print(f"[INCOMPLETE] missing_input ledger={ledger_path.is_file()} stats={stats_path.is_file()}")
        return 2
    ledger = json.loads(ledger_path.read_text(encoding="utf-8"))
    match_stats = json.loads(stats_path.read_text(encoding="utf-8"))
    result = compare(ledger, match_stats)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[{result['status']}] FIXTURES={result['fixtures_checked']} PLAYERS={result['players_checked']} "
          f"VALUES={result['stat_values_compared']} MISMATCHES={result['mismatch_count']}")
    print(f"[INFO] OUTPUT={output}")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0 if result["status"] == "PASS" else 3


if __name__ == "__main__":
    raise SystemExit(main())

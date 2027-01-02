#!/usr/bin/env python3
"""Compare explicit shot-ledger player outcomes with Open Football match stats."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

STAT_FIELDS = ("shots_total", "shots_on_target", "goals", "own_goals", "saves", "shots_faced", "blocks")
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
    scoreline_resolution_errors = []
    derived_goal_score_by_fixture = {}
    goal_events_by_fixture: dict[str, list[dict]] = {}
    for event in ledger.get("goal_events", []):
        goal_events_by_fixture.setdefault(str(event.get("fixture_id") or "UNKNOWN_FIXTURE"), []).append(event)
    known_fixture_ids = set(native_by_fixture)
    for goal_fixture_id, events in goal_events_by_fixture.items():
        if goal_fixture_id == "UNKNOWN_FIXTURE" or goal_fixture_id not in known_fixture_ids:
            scoreline_resolution_errors.append({
                "fixture_id": goal_fixture_id,
                "reason": "GOAL_EVENT_FIXTURE_NOT_FOUND_IN_MATCH_RESULTS",
                "event_count": len(events),
            })

    for fixture in match_stats.get("fixtures", []):
        fixture_id = str(fixture.get("fixture_id") or "")
        rows = fixture.get(PLAYER_ROWS_KEY, fixture.get("player_stat_rows", []))
        player_team_ids: dict[str, str] = {}
        conflicting_player_ids: set[str] = set()
        for row in rows:
            if not isinstance(row, dict) or row.get("native_id") is None:
                continue
            player_id = str(row["native_id"])
            team_id = str(row.get("team_id", ""))
            if player_id in player_team_ids and player_team_ids[player_id] != team_id:
                conflicting_player_ids.add(player_id)
            else:
                player_team_ids[player_id] = team_id

        home_team_id = str(fixture.get("home_team_id", ""))
        away_team_id = str(fixture.get("away_team_id", ""))
        if not home_team_id or not away_team_id or home_team_id == away_team_id:
            scoreline_resolution_errors.append({
                "fixture_id": fixture_id,
                "reason": "MISSING_OR_INVALID_HOME_AWAY_TEAM_ID",
                "home_team_id": home_team_id,
                "away_team_id": away_team_id,
            })
            continue

        score = {"home_score": 0, "away_score": 0}
        for event in goal_events_by_fixture.get(fixture_id, []):
            scorer_id = str(event.get("scorer_id", ""))
            if not scorer_id or scorer_id == "0":
                scoreline_resolution_errors.append({
                    "fixture_id": fixture_id,
                    "reason": "GOAL_EVENT_MISSING_SCORER_ID",
                    "event": event,
                })
                continue
            if scorer_id in conflicting_player_ids:
                scoreline_resolution_errors.append({
                    "fixture_id": fixture_id,
                    "reason": "SCORER_HAS_CONFLICTING_TEAM_IDS",
                    "scorer_id": scorer_id,
                    "event": event,
                })
                continue
            scorer_team_id = player_team_ids.get(scorer_id)
            if scorer_team_id not in {home_team_id, away_team_id}:
                scoreline_resolution_errors.append({
                    "fixture_id": fixture_id,
                    "reason": "SCORER_TEAM_ID_NOT_FOUND_IN_MATCH_ROSTER",
                    "scorer_id": scorer_id,
                    "scorer_team_id": scorer_team_id,
                    "event": event,
                })
                continue

            scoring_team_id = scorer_team_id
            if event.get("event") == "OWN_GOAL":
                scoring_team_id = away_team_id if scorer_team_id == home_team_id else home_team_id
            elif event.get("event") != "GOAL":
                scoreline_resolution_errors.append({
                    "fixture_id": fixture_id,
                    "reason": "UNSUPPORTED_GOAL_EVENT_TYPE",
                    "event": event,
                })
                continue

            scoring_side = "home_score" if scoring_team_id == home_team_id else "away_score"
            score[scoring_side] += 1

        derived_goal_score_by_fixture[fixture_id] = score
        expected_home = int(fixture.get("home_score", 0))
        expected_away = int(fixture.get("away_score", 0))
        if (expected_home, expected_away) != (score["home_score"], score["away_score"]):
            scoreline_mismatches.append({
                "fixture_id": fixture_id,
                "expected_home_score": expected_home,
                "observed_home_score": score["home_score"],
                "expected_away_score": expected_away,
                "observed_away_score": score["away_score"],
                "goal_events": goal_events_by_fixture.get(fixture_id, []),
            })
    shot_rows = [shot for shot in ledger.get("shots", []) if isinstance(shot, dict)]
    def is_unattributed_goal_without_keeper(shot: dict) -> bool:
        # Goal-credit-only records can legitimately have goalkeeper=0 and no
        # keeper lifecycle events. Missing keeper identity is not a mismatch
        # when no goalkeeper action or save credit was involved.
        keeper_ids = (
            shot.get("goalkeeper_id"), shot.get("goalkeeper_id_at_strike"),
            shot.get("save_goalkeeper_id"), shot.get("handling_goalkeeper_id"),
            shot.get("contact_goalkeeper_id"), shot.get("fate_goalkeeper_id"),
        )
        keeper_events = {
            "SAVE", "HANDLING", "KEEPER_CONTACT", "BODY_SAVE", "SAVE_PATH"
        }
        return (
            shot.get("actual_result") == "GOAL"
            and not any(value not in (None, "", "0") for value in keeper_ids)
            and not keeper_events.intersection(shot.get("observed_events", []))
        )

    def is_compatible_howler_body_block(shot: dict) -> bool:
        # HOWLER is the SaveModel handling diagnosis; BLOCK is the later
        # physical keeper-body contact. With an observed body-save path these
        # are separate compatible stages, not contradictory actions.
        return (
            shot.get("keeper_handling_result") == "HOWLER"
            and shot.get("keeper_contact_result") == "BLOCK"
            and shot.get("body_save_observed") is True
            and shot.get("keeper_contact_observed") is True
            and shot.get("save_path_observed") is True
        )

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
        and not is_unattributed_goal_without_keeper(shot)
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
        and not is_compatible_howler_body_block(shot)
    ]
    incomplete = not fixture_ids or not event_by_fixture or unknown_fixture_events or bool(scoreline_resolution_errors)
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
        "scoreline_resolution_error_count": len(scoreline_resolution_errors),
        "scoreline_resolution_errors": scoreline_resolution_errors,
        "derived_goal_score_by_fixture": derived_goal_score_by_fixture,
        "goal_event_counts": ledger.get("goal_event_counts", {}),
        "total_mismatch_count": (
            len(mismatches) + len(keeper_identity_mismatches) + len(keeper_action_mismatches)
            + len(scoreline_mismatches) + len(scoreline_resolution_errors)
        ),
        "source_policy": {
            "event_stats": "explicit shot outcome events only; no imputation",
            "native_stats": "Open Football PlayerMatchStats exported by native result",
            "sparse_native_rows": "an omitted player row means zero for exported tracked fields",
            "keeper_actions": "catch/punch/parry/spill counts remain separately available in the shot ledger",
            "scoreline": "regular goals use scorer team_id; own goals credit the opposing team; goal_side is not used for score attribution",
            "team_ids": "home_team_id and away_team_id are exported explicitly by the native fixture runner",
        },
    }


def self_test() -> None:
    ledger = {
        "player_outcome_statistics_by_fixture": {
            "fixture-1": {
                "10": {"shots_total": 1, "shots_on_target": 1, "goals": 1},
                "11": {"shots_total": 1, "shots_on_target": 1, "goals": 1},
                "90": {"own_goals": 1},
            }
        },
        "goal_events": [
            # goal_side intentionally disagrees with the credited scoring team.
            {"fixture_id": "fixture-1", "event": "GOAL", "scorer_id": "10", "goal_side": "Away"},
            {"fixture_id": "fixture-1", "event": "GOAL", "scorer_id": "11", "goal_side": "Home"},
            {"fixture_id": "fixture-1", "event": "OWN_GOAL", "scorer_id": "90", "goal_side": "Home"},
        ],
        "goal_event_counts": {"GOAL": 2, "OWN_GOAL": 1},
    }
    native = {
        "fixtures": [{
            "fixture_id": "fixture-1",
            "home_team_id": 1,
            "away_team_id": 2,
            "home_score": 2,
            "away_score": 1,
            PLAYER_ROWS_KEY: [
                {"native_id": 10, "team_id": 1, "shots_total": 1, "shots_on_target": 1, "goals": 1},
                {"native_id": 11, "team_id": 2, "shots_total": 1, "shots_on_target": 1, "goals": 1},
                {"native_id": 90, "team_id": 2, "own_goals": 1},
            ],
        }]
    }
    result = compare(ledger, native)
    assert result["status"] == "PASS", result
    assert result["scoreline_mismatch_count"] == 0
    assert result["scoreline_resolution_error_count"] == 0
    assert result["derived_goal_score_by_fixture"]["fixture-1"] == {"home_score": 2, "away_score": 1}
    assert result["goal_event_counts"]["OWN_GOAL"] == 1
    assert result["stat_values_compared"] == 21

    native["fixtures"][0]["home_score"] = 1
    result = compare(ledger, native)
    assert result["status"] == "MISMATCH" and result["scoreline_mismatch_count"] == 1
    native["fixtures"][0]["home_score"] = 2

    ledger["goal_events"].append({
        "fixture_id": "fixture-1", "event": "GOAL", "scorer_id": "999",
    })
    result = compare(ledger, native)
    assert result["status"] == "INCOMPLETE"
    assert result["scoreline_resolution_error_count"] == 1
    ledger["goal_events"].pop()
    ledger["goal_events"].append({
        "fixture_id": "fixture-not-in-results", "event": "GOAL", "scorer_id": "10",
    })
    result = compare(ledger, native)
    assert result["status"] == "INCOMPLETE"
    assert any(
        error["reason"] == "GOAL_EVENT_FIXTURE_NOT_FOUND_IN_MATCH_RESULTS"
        for error in result["scoreline_resolution_errors"]
    )
    ledger["goal_events"].pop()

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
    print("[PASS] score attribution uses scorer team identity, never goal_side")
    print("[PASS] own goals are credited to the opponent and compared as player statistics")
    print("[PASS] missing scorer/team identity remains INCOMPLETE; no scoreline imputation")
    # A goal-credit-only row with goalkeeper=0 has no keeper identity to audit.
    ledger["shots"] = [{
        "fixture_id": "fixture-1", "shot_id": "goal-only",
        "actual_result": "GOAL", "goalkeeper_identity_consistent": False,
        "goalkeeper_id": None, "goalkeeper_id_at_strike": None,
        "save_goalkeeper_id": None, "handling_goalkeeper_id": None,
        "contact_goalkeeper_id": None, "fate_goalkeeper_id": None,
        "observed_events": ["CREDIT"],
    }]
    result = compare(ledger, native)
    assert result["status"] == "PASS", result

    # HOWLER handling followed by an observed body BLOCK is a compatible
    # SaveModel + KeeperBody sequence, not a contradictory keeper action.
    ledger["shots"] = [{
        "fixture_id": "fixture-1", "shot_id": "howler-body-block",
        "goalkeeper_identity_consistent": True, "keeper_action_consistent": False,
        "keeper_handling_result": "HOWLER", "keeper_contact_result": "BLOCK",
        "body_save_observed": True, "keeper_contact_observed": True,
        "save_path_observed": True,
    }]
    result = compare(ledger, native)
    assert result["status"] == "PASS", result
    print("[PASS] goal-credit-only records without keeper events do not invent a keeper mismatch")
    print("[PASS] HOWLER handling followed by observed KeeperBody BLOCK is accepted")
    print("[PASS] player/stat and goalkeeper mismatches remain independently audited")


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

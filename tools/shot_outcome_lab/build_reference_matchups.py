#!/usr/bin/env python3
"""Build deterministic player-to-opponent-GK reference matchups from FC_Sim data.

The source lineups are explicitly review-only/provisional. These are reference
fixture assignments for offline experiments, not confirmed matchday lineups.
No shot geometry, pressure, fatigue, or keeper position is inferred here.
"""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

from test_scope import EXCLUDED_TEST_CLUB_IDS, is_test_club_in_scope, is_test_player_in_scope

DEFAULT_ROSTER = "data/k_league_2027/runtime_players.json"
DEFAULT_LINEUPS = "docs/data/k_league_2027/provisional_team_lineups_review.json"
DEFAULT_SCHEDULE = "data/k_league_2027/season_schedule_2027.json"
DEFAULT_OUTPUT = "Log/shot_outcome_reference_matchups.csv"
FIELDS = [
    "player_id", "player_name", "player_position", "attacking_club_id",
    "reference_fixture_id", "fixture_date", "competition_id", "round_number",
    "opponent_club_id", "opponent_goalkeeper_id", "opponent_goalkeeper_name", "opponent_goalkeeper_lineup_id",
    "opponent_goalkeeper_status", "matchup_source_status", "matchup_mode",
]


def build_matchups(roster: dict, lineups: dict, schedule: dict) -> list[dict]:
    players = roster.get("players")
    teams = lineups.get("teams")
    fixtures = schedule.get("fixtures")
    if not isinstance(players, list) or not isinstance(teams, list) or not isinstance(fixtures, dict):
        raise ValueError("roster, lineup review, or schedule schema is invalid")
    # Experiment-only exclusion: source runtime data is left untouched.
    players = [p for p in players if is_test_player_in_scope(p)]
    teams = [team for team in teams if is_test_club_in_scope(team.get("club_id", ""))]
    fixtures = {key: fixture for key, fixture in fixtures.items()
        if is_test_club_in_scope(fixture.get("home_club_id", ""))
        and is_test_club_in_scope(fixture.get("away_club_id", ""))}
    status = lineups.get("status", "")
    if status != "REVIEW_ONLY_NOT_APPLIED_TO_RUNTIME_DATABASE":
        raise ValueError(f"unexpected lineup status; refusing to treat as reviewed reference data: {status!r}")

    team_by_id = {}
    for team in teams:
        club_id = str(team.get("club_id", ""))
        if not club_id or club_id in team_by_id:
            raise ValueError(f"missing or duplicate lineup club_id: {club_id!r}")
        keepers = [p for p in team.get("players", []) if p.get("slot") == "GK"]
        if len(keepers) != 1:
            raise ValueError(f"{club_id}: expected exactly one provisional GK, found {len(keepers)}")
        team_by_id[club_id] = (team, keepers[0])

    scheduled = [f for f in fixtures.values() if f.get("status") == "scheduled"]
    first_fixture = {}
    for fixture in sorted(scheduled, key=lambda f: (
        int(f.get("round_number", 9999)), str(f.get("date", "")), str(f.get("fixture_id", ""))
    )):
        for club_id, opponent_id in (
            (fixture.get("home_club_id"), fixture.get("away_club_id")),
            (fixture.get("away_club_id"), fixture.get("home_club_id")),
        ):
            if club_id and club_id not in first_fixture:
                first_fixture[club_id] = (fixture, opponent_id)

    roster_by_id = {str(p.get("player_id")): p for p in players if p.get("player_id") is not None}
    rows = []
    seen = set()
    for player in sorted(players, key=lambda p: str(p.get("player_id", ""))):
        player_id = str(player.get("player_id", ""))
        club_id = str(player.get("club_id", ""))
        if not player_id or player_id in seen:
            raise ValueError(f"missing or duplicate roster player_id: {player_id!r}")
        seen.add(player_id)
        if club_id not in team_by_id:
            raise ValueError(f"{player_id}: no provisional lineup for club {club_id!r}")
        if club_id not in first_fixture:
            raise ValueError(f"{club_id}: no scheduled fixture found")
        fixture, opponent_id = first_fixture[club_id]
        if opponent_id not in team_by_id:
            raise ValueError(f"{fixture.get('fixture_id')}: no lineup for opponent {opponent_id!r}")
        opponent_team, keeper = team_by_id[opponent_id]
        lineup_keeper_id = str(keeper.get("player_id", ""))
        roster_keeper = roster_by_id.get(lineup_keeper_id)
        if roster_keeper is None:
            goalkeeper_id = ""
            goalkeeper_name = ""
            goalkeeper_status = (
                "UNRESOLVED_SYNTHETIC_PLACEHOLDER"
                if keeper.get("fit") == "SYNTHETIC_PLACEHOLDER" or keeper.get("is_real_player") is False
                else "LINEUP_GK_NOT_IN_RUNTIME_ROSTER"
            )
        else:
            if str(roster_keeper.get("club_id")) != opponent_id or str(roster_keeper.get("position", "")).upper() != "GK":
                raise ValueError(f"{opponent_id}: lineup GK {lineup_keeper_id} does not match runtime roster club/position")
            goalkeeper_id = lineup_keeper_id
            goalkeeper_name = roster_keeper.get("name", keeper.get("name", ""))
            goalkeeper_status = "MATCHED_RUNTIME_ROSTER_GK"
        rows.append({
            "player_id": player_id,
            "player_name": player.get("name", ""),
            "player_position": player.get("position", ""),
            "attacking_club_id": club_id,
            "reference_fixture_id": fixture.get("fixture_id", ""),
            "fixture_date": fixture.get("date", ""),
            "competition_id": fixture.get("competition_id", ""),
            "round_number": fixture.get("round_number", ""),
            "opponent_club_id": opponent_id,
            "opponent_goalkeeper_id": goalkeeper_id,
            "opponent_goalkeeper_name": goalkeeper_name,
            "opponent_goalkeeper_lineup_id": lineup_keeper_id,
            "opponent_goalkeeper_status": goalkeeper_status,
            "matchup_source_status": status,
            "matchup_mode": "FIRST_SCHEDULED_FIXTURE_REFERENCE_NOT_LIVE_MATCH",
        })
    return rows


def self_test() -> None:
    roster = {"players": [
        {"player_id": "A0", "club_id": "A", "name": "Keeper A", "position": "GK"},
        {"player_id": "A1", "club_id": "A", "name": "Attacker", "position": "FW"},
        {"player_id": "B1", "club_id": "B", "name": "Keeper B", "position": "GK"},
    ]}
    lineups = {"status": "REVIEW_ONLY_NOT_APPLIED_TO_RUNTIME_DATABASE", "teams": [
        {"club_id": "A", "players": [{"slot": "GK", "player_id": "A0", "name": "Keeper A"}]},
        {"club_id": "B", "players": [{"slot": "GK", "player_id": "B1", "name": "Keeper"}]},
    ]}
    schedule = {"fixtures": {"F1": {"fixture_id": "F1", "status": "scheduled",
        "home_club_id": "A", "away_club_id": "B", "date": "2027-01-01",
        "competition_id": "K1", "round_number": 1}}}
    rows = build_matchups(roster, lineups, schedule)
    assert len(rows) == 3
    by_id = {row["player_id"]: row for row in rows}
    assert by_id["A1"]["opponent_goalkeeper_id"] == "B1"
    assert by_id["A1"]["opponent_goalkeeper_status"] == "MATCHED_RUNTIME_ROSTER_GK"
    assert by_id["B1"]["opponent_goalkeeper_id"] == "A0"
    assert rows[0]["matchup_mode"] == "FIRST_SCHEDULED_FIXTURE_REFERENCE_NOT_LIVE_MATCH"

    placeholder_roster = {"players": [
        {"player_id": "A0", "club_id": "A", "name": "Keeper A", "position": "GK"},
        {"player_id": "A1", "club_id": "A", "name": "Attacker A", "position": "FW"},
        {"player_id": "B1", "club_id": "B", "name": "Attacker B", "position": "FW"},
    ]}
    placeholder_lineups = {"status": "REVIEW_ONLY_NOT_APPLIED_TO_RUNTIME_DATABASE", "teams": [
        {"club_id": "A", "players": [{"slot": "GK", "player_id": "A0", "name": "Keeper A"}]},
        {"club_id": "B", "players": [{"slot": "GK", "player_id": "test_1", "name": "test_1",
            "fit": "SYNTHETIC_PLACEHOLDER", "is_real_player": False}]},
    ]}
    placeholder_schedule = {"fixtures": {"F1": {"fixture_id": "F1", "status": "scheduled",
        "home_club_id": "A", "away_club_id": "B", "date": "2027-01-01",
        "competition_id": "K1", "round_number": 1}}}
    unresolved = build_matchups(placeholder_roster, placeholder_lineups, placeholder_schedule)
    unresolved_by_id = {row["player_id"]: row for row in unresolved}
    assert unresolved_by_id["A1"]["opponent_goalkeeper_id"] == ""
    assert unresolved_by_id["A1"]["opponent_goalkeeper_status"] == "UNRESOLVED_SYNTHETIC_PLACEHOLDER"
    assert unresolved_by_id["B1"]["opponent_goalkeeper_id"] == "A0"
    print("[PASS] unresolved placeholder goalkeeper is not fabricated")
    print("[PASS] deterministic fixture-to-opponent-GK mapping")
    print("[PASS] lineup review-only provenance retained")

    scoped = build_matchups(
        {"players": [
            {"player_id": "A1", "club_id": "A", "name": "A", "position": "FW"},
            {"player_id": "B1", "club_id": "B", "name": "B", "position": "FW"},
            {"player_id": "P1", "club_id": "PAJU_FRONTIER", "name": "Paju", "position": "FW"},
        ]},
        {"status": "REVIEW_ONLY_NOT_APPLIED_TO_RUNTIME_DATABASE", "teams": [
            {"club_id": "A", "players": [{"slot": "GK", "player_id": "A0", "name": "Keeper A"}]},
            {"club_id": "B", "players": [{"slot": "GK", "player_id": "B0", "name": "Keeper B"}]},
            {"club_id": "PAJU_FRONTIER", "players": [{"slot": "GK", "player_id": "P0", "name": "Paju GK"}]},
        ]},
        {"fixtures": {
            "P": {"fixture_id": "P", "status": "scheduled", "home_club_id": "A", "away_club_id": "PAJU_FRONTIER", "date": "2027-01-01", "round_number": 1},
            "AB": {"fixture_id": "AB", "status": "scheduled", "home_club_id": "A", "away_club_id": "B", "date": "2027-01-02", "round_number": 2},
        }},
    )
    assert len(scoped) == 2
    assert all(row["attacking_club_id"] != "PAJU_FRONTIER" for row in scoped)
    assert all(row["opponent_club_id"] != "PAJU_FRONTIER" for row in scoped)
    assert all(row["reference_fixture_id"] != "P" for row in scoped)
    print("[PASS] excluded clubs, players and fixtures cannot enter reference matchups")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--roster", default=DEFAULT_ROSTER)
    parser.add_argument("--lineups", default=DEFAULT_LINEUPS)
    parser.add_argument("--schedule", default=DEFAULT_SCHEDULE)
    parser.add_argument("--output", default=DEFAULT_OUTPUT)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    roster = json.loads(Path(args.roster).read_text(encoding="utf-8-sig"))
    lineups = json.loads(Path(args.lineups).read_text(encoding="utf-8-sig"))
    schedule = json.loads(Path(args.schedule).read_text(encoding="utf-8-sig"))
    rows = build_matchups(roster, lineups, schedule)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=FIELDS)
        writer.writeheader()
        writer.writerows(rows)
    print(f"[PASS] SOURCE_ROSTER_PLAYERS={len(roster['players'])}")
    print(f"[INFO] EXCLUDED_TEST_CLUBS={','.join(sorted(EXCLUDED_TEST_CLUB_IDS))}")
    print(f"[PASS] MATCHUP_ROWS={len(rows)}")
    print(f"[PASS] CLUBS={len({r['attacking_club_id'] for r in rows})}")
    unresolved_gk = sum(row["opponent_goalkeeper_status"] != "MATCHED_RUNTIME_ROSTER_GK" for row in rows)
    print(f"[INFO] UNRESOLVED_OPPONENT_GK_ROWS={unresolved_gk}")
    print("[INFO] MATCHUP_MODE=FIRST_SCHEDULED_FIXTURE_REFERENCE_NOT_LIVE_MATCH")
    print(f"[INFO] LINEUP_STATUS={lineups['status']}")
    print("[INFO] SHOT_GEOMETRY_PRESSURE_CONDITION=NOT_INFERRED")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    print(f"[PASS] OUTPUT={output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

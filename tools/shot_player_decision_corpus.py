#!/usr/bin/env python3
"""Build a controlled player x opportunity corpus for the production Rust shot-decision math.

Every real roster player receives the same deterministic opportunity matrix.
Player-specific Selection, Execution, Boldness, striking range, reach and
body-control inputs are derived from the roster skills. The Rust replay then
runs the shared production ShotDecisionMath. This is an offline experiment,
not a match simulation.
"""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

import shot_player_skill_lab as skill_lab
from shot_outcome_lab.test_scope import EXCLUDED_TEST_CLUB_IDS, is_test_player_in_scope

DISTANCES_M = (5.0, 15.0, 20.0, 25.0, 35.0)
ANGLE_QUALITY = (0.35, 0.90)
PRESSURE = (0.05, 0.65)
FIRST_TIME = (0.0, 0.65)
SPRINT_PACE = (0.80,)
GATES = ("NO_OUTLET", "BETTER_PLACED", "MARKED_OUTLET", "RELEASE_ELIGIBLE", "BACKWARD_OUTLET", "NO_PRESSURE")
MATCH_TIMES_MS = (0, 900_000)


def norm(value: float) -> float:
    return max(0.0, min(1.0, value / 20.0))


def player_inputs(player: dict, state: dict) -> dict:
    _, skills = skill_lab.skill_values(player, state)
    first = skill_lab.calculate(skills, 120.0, 0.0)
    power = (
        norm(skills["long_shots"]) * 0.45
        + norm(skills["technique"]) * 0.30
        + norm(skills["strength"]) * 0.25
    )
    striking_range = 200.0 + max(0.0, min(1.0, power)) * 190.0
    physical_balance = (
        norm(skills["strength"]) + norm(skills["agility"])
        + norm(skills["first_touch"]) + norm(skills["composure"])
    ) / 4.0
    return {
        "skills": skills,
        "striking_range": striking_range,
        "physical_balance": physical_balance,
        "selection": first["selection"],
        "skill_source": (
            "career_of_player_skills_override"
            if state.get("of_player_skills") else "runtime_source_attributes"
        ),
    }


def build_scenarios(player: dict, state: dict) -> list[dict]:
    derived = player_inputs(player, state)
    skills = derived["skills"]
    rows = []
    scenario_index = 0
    for distance_m in DISTANCES_M:
        distance_units = distance_m * 8.0  # Open Football: 1u = 0.125m.
        skill = skill_lab.calculate(skills, distance_units, 0.0)
        comfortable = derived["striking_range"] * 0.45
        for angle in ANGLE_QUALITY:
            for pressure in PRESSURE:
                for first_time in FIRST_TIME:
                    for sprint in SPRINT_PACE:
                        raw_body = skill["body_control"]
                        body_control = (
                            raw_body * max(0.55, min(1.0, 1.0 - (1.0 - raw_body) * 0.35))
                            if sprint > 0.0 else raw_body
                        )
                        stretched = sprint * (1.0 - body_control)
                        for gate in GATES:
                            # Exercise the production release predicate with a physically
                            # valid range. It requires 132u < distance <= comfortable.
                            gate_distance_units = distance_units
                            if gate == "RELEASE_ELIGIBLE" and comfortable > 132.0:
                                gate_distance_units = min(max(distance_units, 133.0), comfortable)
                            gate_skill = (
                                skill if gate_distance_units == distance_units
                                else skill_lab.calculate(skills, gate_distance_units, 0.0)
                            )
                            if gate == "NO_OUTLET":
                                outlet_available, outlet_goal_distance, outlet_unmarked, immediate_pressure = False, -1.0, False, False
                            elif gate == "BETTER_PLACED":
                                outlet_available, outlet_goal_distance, outlet_unmarked, immediate_pressure = True, max(0.0, distance_units * 0.50), True, False
                            elif gate == "MARKED_OUTLET":
                                outlet_available, outlet_goal_distance, outlet_unmarked, immediate_pressure = True, max(0.0, distance_units * 0.50), False, False
                            elif gate == "RELEASE_ELIGIBLE":
                                outlet_available, outlet_goal_distance, outlet_unmarked, immediate_pressure = True, gate_distance_units, False, True
                            elif gate == "BACKWARD_OUTLET":
                                outlet_available, outlet_goal_distance, outlet_unmarked, immediate_pressure = True, distance_units + 24.0, False, True
                            else:  # NO_PRESSURE
                                outlet_available, outlet_goal_distance, outlet_unmarked, immediate_pressure = True, max(0.0, distance_units - 1.0), False, False
                            for match_time_ms in MATCH_TIMES_MS:
                                scenario_index += 1
                                rows.append({
                                    "schema_version": 2,
                                    "opportunity_key": f'{player.get("player_id","")}-{scenario_index:03d}',
                                    "scenario_source": "controlled_real_player_skill_matrix_v2_live_pass_gates",
                                    "player_id": str(player.get("player_id", "")),
                                    "player_name": player.get("name", ""),
                                    "club_id": player.get("club_id", ""),
                                    "position": player.get("position", ""),
                                    "skill_source": derived["skill_source"],
                                    "attacker_source_skills": {key: float(value) for key, value in skills.items()},
                                    "distance": gate_distance_units,
                                    "distance_m": gate_distance_units / 8.0,
                                    "angle_clarity": angle,
                                    "angle_quality": 0.30 + 0.70 * angle,
                                    "corridor_clarity": 0.15 + 0.85 * angle,
                                    "reach": (
                                        1.0 if gate_distance_units <= derived["striking_range"] * 0.45
                                        else max(
                                            1.0 - (
                                                (gate_distance_units - derived["striking_range"] * 0.45)
                                                / max(derived["striking_range"] * 0.55, 1.0)
                                            ) ** 1.6,
                                            0.70,
                                        )
                                    ),
                                    "stretched": stretched,
                                    "physical_balance": derived["physical_balance"],
                                    "first_time": first_time,
                                    "sight_cover": 1.0 - angle,
                                    "pressure": pressure,
                                    "selection": gate_skill["selection"],
                                    "boldness": gate_skill["boldness_neutral_context"],
                                    "risk": 0.50,
                                    "striking_range": derived["striking_range"],
                                    "shots_so_far": 0,
                                    "spread": 0.20 if scenario_index % 2 else 0.80,
                                    "bar_population": 1.0,
                                    "match_time_ms": match_time_ms,
                                    "opponent_recently_conceded": False,
                                    "own_recently_conceded": False,
                                    "gate_model_version": 1,
                                    "gate_case": gate,
                                    "outlet_available": outlet_available,
                                    "outlet_goal_distance": outlet_goal_distance,
                                    "outlet_unmarked": outlet_unmarked,
                                    "decisions": 0.5,
                                    "comfortable": comfortable,
                                    "immediate_pressure": immediate_pressure,
                                    "better_placed": False,
                                    "release_eligible": False,
                                    "expected_release_eligible": (
                                        gate == "RELEASE_ELIGIBLE"
                                        and gate_distance_units > 132.0
                                        and gate_distance_units <= comfortable
                                        and immediate_pressure
                                        and outlet_available
                                        and outlet_goal_distance <= gate_distance_units
                                    ),
                                })
    return rows


def load_players(path: str, states_path: str | None) -> tuple[list[dict], dict]:
    data = json.loads(Path(path).read_text(encoding="utf-8-sig"))
    players = data.get("players") if isinstance(data, dict) else None
    if not isinstance(players, list) or not players:
        raise ValueError("runtime roster must contain a non-empty players array")
    states = skill_lab.read_states(states_path)
    real_players = [p for p in players if p.get("is_real_player") is not False and is_test_player_in_scope(p)]
    if not real_players:
        raise ValueError("no real players found in runtime roster")
    return real_players, states


def self_test() -> int:
    low = dict(skill_lab.PROFILES["low_allround"])
    high = dict(skill_lab.PROFILES["elite_allround"])
    # Test the exact player-to-decision composites independently of roster I/O.
    low_skills = {k: float(v) for k, v in low.items()}
    high_skills = {k: float(v) for k, v in high.items()}
    low_result = skill_lab.calculate(low_skills, 120.0)
    high_result = skill_lab.calculate(high_skills, 120.0)
    assert high_result["selection"] > low_result["selection"]
    assert high_result["boldness_neutral_context"] > low_result["boldness_neutral_context"]
    assert high_result["execution_skill"] > low_result["execution_skill"]
    assert 200.0 <= 200.0 + 190.0 * (
        norm(10) * 0.45 + norm(10) * 0.30 + norm(10) * 0.25
    ) <= 390.0
    fake_player = {"player_id": "self-test", "name": "Self Test", "club_id": "TEST", "position": "FW", "source_attributes": {"technical": {}, "mental": {}, "physical": {}}}
    scenarios = build_scenarios(fake_player, {})
    assert len(scenarios) == 480
    assert not is_test_player_in_scope({"club_id": "PAJU_FRONTIER"})
    assert is_test_player_in_scope({"club_id": "TEST_CLUB"})
    assert all(row["distance"] == row["distance_m"] * 8.0 for row in scenarios)
    assert {row["gate_model_version"] for row in scenarios} == {1}
    assert all("finishing" in row["attacker_source_skills"] for row in scenarios)
    assert {row["gate_case"] for row in scenarios} == set(GATES)
    assert {row["outlet_available"] for row in scenarios} == {False, True}
    assert {row["immediate_pressure"] for row in scenarios} == {False, True}
    release_rows = [row for row in scenarios if row["gate_case"] == "RELEASE_ELIGIBLE"]
    assert any(row["expected_release_eligible"] for row in release_rows), (
        "release-gate corpus must contain at least one physically eligible case"
    )
    assert all(
        row["expected_release_eligible"] == (
            row["distance"] > 132.0
            and row["distance"] <= row["comfortable"]
            and row["outlet_available"]
            and row["outlet_goal_distance"] <= row["distance"]
            and row["immediate_pressure"]
        )
        for row in release_rows
    )
    elite_source = {
        "technical": {"finishing": 99, "long_shots": 99, "technique": 99, "first_touch": 99},
        "mental": {"composure": 99, "decisions": 99, "flair": 99, "concentration": 99},
        "physical": {"balance": 99, "agility": 99, "strength": 99},
    }
    elite_rows = build_scenarios({
        "player_id": "release-self-test", "name": "Release Self Test",
        "club_id": "TEST", "position": "FW", "source_attributes": elite_source,
    }, {})
    assert any(row["expected_release_eligible"] for row in elite_rows)
    print("[PASS] player skills change Selection, Execution and neutral Boldness")
    print("[PASS] engine distance units and player striking-range bounds")
    print("[PASS] 480-case matrix covers distances, pressure, first-time, sprint, gates and settle time")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default="data/k_league_2027/runtime_players.json")
    parser.add_argument("--states", help="optional career-state JSON with of_player_skills")
    parser.add_argument("--output", default="Log/shot_player_decision_inputs.jsonl")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()

    players, states = load_players(args.input, args.states)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    total = 0
    per_player = None
    with output.open("w", encoding="utf-8", newline="\n") as stream:
        for player in players:
            state = states.get(str(player.get("player_id", ""))) or {}
            rows = build_scenarios(player, state)
            if per_player is None:
                per_player = len(rows)
            elif per_player != len(rows):
                raise ValueError("player opportunity matrix is not uniform")
            for row in rows:
                stream.write(json.dumps(row, separators=(",", ":"), sort_keys=True) + "\n")
                total += 1
    # Count gate eligibility from the generated corpus without retaining the full matrix.
    release_eligible_count = 0
    release_gate_count = 0
    with output.open("r", encoding="utf-8") as verify_stream:
        for line in verify_stream:
            row = json.loads(line)
            if row.get("gate_case") == "RELEASE_ELIGIBLE":
                release_gate_count += 1
                release_eligible_count += int(bool(row.get("expected_release_eligible")))
    if release_eligible_count == 0:
        raise ValueError("release-gate corpus contains no physically eligible opportunities")
    print(f"[PASS] REAL_PLAYERS={len(players)}")
    print(f"[INFO] EXCLUDED_TEST_CLUBS={','.join(sorted(EXCLUDED_TEST_CLUB_IDS))}")
    print(f"[PASS] SCENARIOS_PER_PLAYER={per_player}")
    print(f"[PASS] PLAYER_OPPORTUNITY_ROWS={total}")
    print(f"[INFO] CAREER_STATE_OVERRIDE={'YES' if args.states else 'NO'}")
    print(f"[PASS] RELEASE_GATE_CASES={release_gate_count}")
    print(f"[PASS] RELEASE_ELIGIBLE_CASES={release_eligible_count}")
    print(f"[INFO] SOURCE=RUNTIME_PLAYER_ATTRIBUTES")
    print(f"[INFO] MATCH_SIMULATION=NOT_RUN")
    print(f"[INFO] OUTPUT={output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

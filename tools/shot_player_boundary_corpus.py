#!/usr/bin/env python3
"""Generate small, targeted settle-window and shot-history boundary corpora.

The two corpora deliberately vary one dimension at a time and are replayed by
the shared production Rust ShotDecisionMath. No match simulation is performed.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import shot_player_skill_lab as skill_lab

SETTLE_TIMES_MS = (
    0, 449_999, 450_000, 450_001,
    779_999, 780_000, 780_001,
    899_999, 900_000, 900_001,
    1_199_999, 1_200_000, 1_200_001,
)
HISTORY_SHOTS = (0, 12, 13, 15, 16, 18, 19, 25, 40)
DISTANCES = (120.0, 200.0)
SPREADS = (0.05, 0.50, 0.95)


def norm(value: float) -> float:
    return max(0.0, min(1.0, value / 20.0))


def choose_representatives(players: list[dict], states: dict) -> list[tuple[dict, dict]]:
    enriched = []
    for player in players:
        state = states.get(str(player.get("player_id", ""))) or {}
        _, skills = skill_lab.skill_values(player, state)
        snapshot = skill_lab.calculate(skills, 120.0, 0.0)
        enriched.append((float(snapshot["selection"]), player, state))
    enriched.sort(key=lambda item: item[0])
    indices = sorted({0, len(enriched) // 2, len(enriched) - 1})
    return [(enriched[i][1], enriched[i][2]) for i in indices]


def make_base(player: dict, state: dict, distance: float, spread: float,
              match_time_ms: int, shots_so_far: int, label: str) -> dict:
    _, skills = skill_lab.skill_values(player, state)
    skill = skill_lab.calculate(skills, distance, 0.0)
    power = (
        norm(skills["long_shots"]) * 0.45
        + norm(skills["technique"]) * 0.30
        + norm(skills["strength"]) * 0.25
    )
    striking_range = 200.0 + max(0.0, min(1.0, power)) * 190.0
    body = skill["body_control"]
    return {
        "schema_version": 2,
        "opportunity_key": f'{player.get("player_id","")}-{label}',
        "scenario_source": "targeted_settle_history_boundary_v1",
        "player_id": str(player.get("player_id", "")),
        "player_name": player.get("name", ""),
        "position": player.get("position", ""),
        "distance": distance,
        "angle_clarity": 0.88,
        "angle_quality": 0.92,
        "corridor_clarity": 0.90,
        "reach": 1.0 if distance <= striking_range * 0.45 else 0.82,
        "stretched": 0.12,
        "physical_balance": (
            norm(skills["strength"]) + norm(skills["agility"])
            + norm(skills["first_touch"]) + norm(skills["composure"])
        ) / 4.0,
        "first_time": 0.20,
        "sight_cover": 0.12,
        "pressure": 0.35,
        "selection": skill["selection"],
        "boldness": skill["boldness_neutral_context"],
        "risk": 0.50,
        "striking_range": striking_range,
        "shots_so_far": shots_so_far,
        "spread": spread,
        "bar_population": 1.0,
        "match_time_ms": match_time_ms,
        "opponent_recently_conceded": False,
        "own_recently_conceded": False,
        "better_placed": False,
        "release_eligible": False,
    }


def write_jsonl(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        for row in rows:
            stream.write(json.dumps(row, separators=(",", ":"), sort_keys=True) + "\n")


def self_test() -> int:
    assert len(SETTLE_TIMES_MS) == 13
    assert 779_999 in SETTLE_TIMES_MS and 780_000 in SETTLE_TIMES_MS and 780_001 in SETTLE_TIMES_MS
    assert 899_999 in SETTLE_TIMES_MS and 900_000 in SETTLE_TIMES_MS and 900_001 in SETTLE_TIMES_MS
    assert HISTORY_SHOTS == (0, 12, 13, 15, 16, 18, 19, 25, 40)
    print("[PASS] settle corpus brackets 450000, 780000, 900000 and 1200000 ms")
    print("[PASS] history corpus includes threshold-1, threshold, threshold+1 and floor-reaching counts")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default="data/k_league_2027/runtime_players.json")
    parser.add_argument("--settle-output", default="Log/shot_player_settle_boundary_inputs.jsonl")
    parser.add_argument("--history-output", default="Log/shot_player_history_boundary_inputs.jsonl")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()

    data = json.loads(Path(args.input).read_text(encoding="utf-8-sig"))
    players = data.get("players") if isinstance(data, dict) else None
    if not isinstance(players, list) or not players:
        raise ValueError("runtime roster must contain a non-empty players array")
    states = skill_lab.read_states(None)
    real_players = [p for p in players if p.get("is_real_player") is not False]
    representatives = choose_representatives(real_players, states)

    settle_rows: list[dict] = []
    history_rows: list[dict] = []
    for player, state in representatives:
        for distance in DISTANCES:
            for at_ms in SETTLE_TIMES_MS:
                for spread in SPREADS:
                    label = f"settle-{distance:g}-{at_ms}-{spread:g}"
                    settle_rows.append(make_base(
                        player, state, distance, spread, at_ms, 0, label
                    ))
            for shots in HISTORY_SHOTS:
                for spread in SPREADS:
                    label = f"history-{distance:g}-{shots}-{spread:g}"
                    history_rows.append(make_base(
                        player, state, distance, spread, 1_800_001, shots, label
                    ))

    write_jsonl(Path(args.settle_output), settle_rows)
    write_jsonl(Path(args.history_output), history_rows)
    print(f"[PASS] REPRESENTATIVE_PLAYERS={len(representatives)}")
    print(f"[PASS] SETTLE_BOUNDARY_ROWS={len(settle_rows)}")
    print(f"[PASS] HISTORY_BOUNDARY_ROWS={len(history_rows)}")
    print(f"[INFO] SETTLE_INPUT={args.settle_output}")
    print(f"[INFO] HISTORY_INPUT={args.history_output}")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Offline player-skill contribution lab for FC_Sim's canonical runtime roster.

Reads data/k_league_2027/runtime_players.json (FM 1..99 source attributes),
applies native/src/lib.rs's exact 1..99 -> 1..20 conversion, then replays the
production ShotSkillReads selection/execution/body-control composites.
Optional --states JSON applies saved of_player_skills overrides by player ID.
Fatigue/effective-skill transforms and match context are not simulated.
No match is started and no career save is modified.
"""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

SKILL_KEYS = (
    "finishing", "long_shots", "composure", "decisions", "flair",
    "technique", "first_touch", "concentration", "balance", "agility", "strength",
)
DISTANCES_M = (5.0, 15.0, 25.0, 35.0)
GROUPS = {
    "finishing": ("technical", "finishing"),
    "long_shots": ("technical", "long_shots"),
    "composure": ("mental", "composure"),
    "decisions": ("mental", "decisions"),
    "flair": ("mental", "flair"),
    "technique": ("technical", "technique"),
    "first_touch": ("technical", "first_touch"),
    "concentration": ("mental", "concentration"),
    "balance": ("physical", "balance"),
    "agility": ("physical", "agility"),
    "strength": ("physical", "strength"),
}

# Fixtures are used only by --self-test, never as substitutes for roster data.
PROFILES = {
    "low_allround": dict(finishing=6, long_shots=5, composure=6, decisions=6, flair=5,
        technique=6, first_touch=6, concentration=6, balance=6, agility=6, strength=6),
    "average_allround": dict(finishing=10, long_shots=10, composure=10, decisions=10, flair=10,
        technique=10, first_touch=10, concentration=10, balance=10, agility=10, strength=10),
    "elite_allround": dict(finishing=18, long_shots=18, composure=18, decisions=18, flair=18,
        technique=18, first_touch=18, concentration=18, balance=18, agility=18, strength=18),
}


def curve(value: float, exponent: float) -> float:
    return max(0.0, min(1.0, value)) ** exponent


def norm(value: float) -> float:
    return max(0.0, min(1.0, value / 20.0))


def native_skill(raw: float) -> float:
    # Exact native/src/lib.rs::fm_skill_from_raw conversion.
    return 1.0 + (max(1.0, min(99.0, raw)) - 1.0) * (19.0 / 98.0)


def skill_values(player: dict, state: dict | None = None) -> tuple[dict, dict]:
    source = player.get("source_attributes") or {}
    saved = (state or {}).get("of_player_skills") or {}
    raw_values, mapped = {}, {}
    for key, (group, attr) in GROUPS.items():
        raw = source.get(group, {}).get(attr, 50)
        if isinstance(raw, bool) or not isinstance(raw, (int, float)):
            raise ValueError(f'{player.get("player_id")}: invalid source skill {group}.{attr}')
        raw_values[key] = raw
        # Match build_fm_skills(), then the career-state merge in native/src/lib.rs.
        saved_value = saved.get(group, {}).get(attr)
        if isinstance(saved_value, (int, float)) and not isinstance(saved_value, bool):
            mapped[key] = float(saved_value)
        else:
            mapped[key] = native_skill(float(raw))
    return raw_values, mapped


def calculate(sk: dict[str, float], distance_units: float, sprinting: float = 0.0) -> dict:
    n = {key: norm(sk[key]) for key in SKILL_KEYS}
    selection = (
        curve(n["composure"], 1.30) * 0.32
        + curve(n["decisions"], 1.30) * 0.28
        + curve(n["finishing"], 1.45) * 0.18
        + curve(n["long_shots"], 1.45) * 0.10
        + curve(n["concentration"], 1.20) * 0.07
        + curve(n["technique"], 1.20) * 0.05
    )
    if distance_units <= 30.0:
        execution = (
            curve(n["finishing"], 1.65) * 0.42
            + curve(n["composure"], 1.45) * 0.22
            + curve(n["first_touch"], 1.45) * 0.13
            + curve(n["technique"], 1.45) * 0.10
            + curve(n["decisions"], 1.35) * 0.08
            + curve(n["balance"], 1.25) * 0.05
        )
    elif distance_units <= 80.0:
        execution = (
            curve(n["finishing"], 1.65) * 0.30
            + curve(n["technique"], 1.55) * 0.22
            + curve(n["long_shots"], 1.65) * 0.18
            + curve(n["composure"], 1.45) * 0.14
            + curve(n["decisions"], 1.35) * 0.10
            + curve(n["balance"], 1.25) * 0.06
        )
    else:
        execution = (
            curve(n["long_shots"], 1.75) * 0.38
            + curve(n["technique"], 1.60) * 0.24
            + curve(n["composure"], 1.45) * 0.13
            + curve(n["decisions"], 1.40) * 0.11
            + curve(n["strength"], 1.25) * 0.07
            + curve(n["balance"], 1.25) * 0.07
        )
    composure_skill = curve(n["composure"], 1.45)
    temperament = n["flair"] * 0.45 + composure_skill * 0.25 + execution * 0.30
    boldness = max(0.70, min(1.30, 1.0 + (temperament - 0.5) * 0.55))
    physical_balance = (n["strength"] + n["agility"] + n["first_touch"] + n["composure"]) / 4.0
    body_control = (
        curve(n["balance"], 1.25) * 0.30
        + curve(n["agility"], 1.25) * 0.22
        + curve(n["first_touch"], 1.30) * 0.22
        + curve(n["composure"], 1.30) * 0.16
        + curve(n["strength"], 1.10) * 0.10
    )
    stretched = max(0.0, min(1.0, sprinting * (1.0 - body_control)))
    return {
        "selection": selection, "execution_skill": execution,
        "composure_skill": composure_skill, "temperament": temperament,
        "boldness_neutral_context": boldness,
        "physical_balance_skill_component": physical_balance,
        "body_control": body_control, "stretched_at_sprint_0_1": stretched,
    }


def read_states(path: str | None) -> dict:
    if not path:
        return {}
    data = json.loads(Path(path).read_text(encoding="utf-8-sig"))
    states = data.get("player_states", data) if isinstance(data, dict) else {}
    if not isinstance(states, dict):
        raise ValueError("states file must be an object keyed by player ID or contain player_states")
    return states


def self_test() -> int:
    low = calculate(PROFILES["low_allround"], 15.0 * 8.0)
    elite = calculate(PROFILES["elite_allround"], 15.0 * 8.0)
    flair_low = dict(PROFILES["average_allround"], flair=1)
    flair_high = dict(PROFILES["average_allround"], flair=20)
    assert elite["selection"] > low["selection"]
    assert calculate(flair_high, 25.0 * 8.0)["boldness_neutral_context"] > calculate(flair_low, 25.0 * 8.0)["boldness_neutral_context"]
    assert abs(native_skill(1) - 1.0) < 1e-9 and abs(native_skill(99) - 20.0) < 1e-9
    # Engine distances are 1/8 metre. The production composites branch at 30u/80u.
    assert calculate(PROFILES["average_allround"], 5.0 * 8.0)["execution_skill"] != calculate(PROFILES["average_allround"], 15.0 * 8.0)["execution_skill"]
    print("[PASS] selection responds to player skills")
    print("[PASS] boldness responds to Flair in neutral context")
    print("[PASS] FM source scale conversion matches native 1..20 endpoints")
    print("[PASS] metre-to-engine-unit conversion selects production execution bands")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default="data/k_league_2027/runtime_players.json")
    parser.add_argument("--states", help="optional saved career state JSON with of_player_skills")
    parser.add_argument("--output", default="Log/shot_player_skill_effects.csv")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    data = json.loads(Path(args.input).read_text(encoding="utf-8-sig"))
    players = data.get("players") if isinstance(data, dict) else None
    if not isinstance(players, list) or not players:
        raise ValueError("runtime roster must contain a non-empty players array")
    states = read_states(args.states)
    fields = ["player_id", "name", "club_id", "position", "distance_m", "engine_distance_units",
              *[f"source_{k}" for k in SKILL_KEYS],
              *[f"mapped_{k}" for k in SKILL_KEYS],
              "selection", "execution_skill", "composure_skill", "temperament",
              "boldness_neutral_context", "physical_balance_skill_component",
              "body_control", "stretched_at_sprint_0_1", "skill_source"]
    rows = []
    for player in players:
        if player.get("is_real_player") is False:
            continue
        pid = str(player.get("player_id", ""))
        state = states.get(pid) or {}
        raw, mapped = skill_values(player, state)
        for distance in DISTANCES_M:
            engine_distance = distance * 8.0  # Open Football: 1 engine unit = 0.125 m
            result = calculate(mapped, engine_distance)
            rows.append({
                "player_id": pid, "name": player.get("name", ""),
                "club_id": player.get("club_id", ""), "position": player.get("position", ""),
                "distance_m": distance, "engine_distance_units": engine_distance,
                **{f"source_{k}": raw[k] for k in SKILL_KEYS},
                **{f"mapped_{k}": f"{mapped[k]:.4f}" for k in SKILL_KEYS},
                **result,
                "skill_source": "career_of_player_skills_override" if state.get("of_player_skills") else "runtime_source_attributes",
            })
    if not rows:
        raise ValueError("no real players found in runtime roster")
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        for row in rows:
            writer.writerow({k: (f"{v:.6f}" if isinstance(v, float) else v) for k, v in row.items()})
    print(f"[PASS] PLAYERS={len(rows) // len(DISTANCES_M)}")
    print(f"[PASS] DISTANCE_BANDS={len(DISTANCES_M)}")
    print(f"[PASS] ROWS={len(rows)}")
    print(f"[INFO] STATES_OVERRIDE={'YES' if args.states else 'NO'}")
    print(f"[INFO] OUTPUT={output}")
    print("[INFO] FATIGUE_TRANSFORM=NOT_SIMULATED")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

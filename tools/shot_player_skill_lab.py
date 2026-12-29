#!/usr/bin/env python3
"""Offline player-skill contribution lab for FC_Sim shot selection.

Replays the production ShotSkillReads composites from shot_skill.rs using
explicit effective skill values (0..20). No match is started and no player
save is modified. Fatigue/effective-skill transforms are intentionally not
simulated here; inputs are labelled as effective values so they can later be
fed from an actual FC_Sim roster snapshot.
"""
from __future__ import annotations

import argparse
import csv
import math
from pathlib import Path

SKILLS = (
    "finishing", "long_shots", "composure", "decisions", "flair",
    "technique", "first_touch", "concentration", "balance", "agility",
    "strength",
)

# Deliberately broad test fixtures, not claims about actual FC_Sim players.
PROFILES = {
    "low_allround": dict(finishing=6, long_shots=5, composure=6, decisions=6, flair=5,
        technique=6, first_touch=6, concentration=6, balance=6, agility=6, strength=6),
    "average_allround": dict(finishing=10, long_shots=10, composure=10, decisions=10, flair=10,
        technique=10, first_touch=10, concentration=10, balance=10, agility=10, strength=10),
    "elite_allround": dict(finishing=18, long_shots=18, composure=18, decisions=18, flair=18,
        technique=18, first_touch=18, concentration=18, balance=18, agility=18, strength=18),
    "clinical_finisher": dict(finishing=19, long_shots=8, composure=15, decisions=14, flair=10,
        technique=16, first_touch=15, concentration=15, balance=13, agility=13, strength=14),
    "long_shot_specialist": dict(finishing=13, long_shots=19, composure=15, decisions=14, flair=17,
        technique=18, first_touch=14, concentration=14, balance=14, agility=14, strength=16),
    "poor_decisions": dict(finishing=16, long_shots=15, composure=9, decisions=3, flair=16,
        technique=15, first_touch=14, concentration=8, balance=13, agility=13, strength=13),
    "low_composure": dict(finishing=16, long_shots=15, composure=3, decisions=15, flair=15,
        technique=15, first_touch=14, concentration=14, balance=13, agility=13, strength=13),
    "high_flair": dict(finishing=12, long_shots=13, composure=12, decisions=12, flair=20,
        technique=14, first_touch=13, concentration=12, balance=12, agility=14, strength=12),
    "low_flair": dict(finishing=12, long_shots=13, composure=12, decisions=12, flair=1,
        technique=14, first_touch=13, concentration=12, balance=12, agility=14, strength=12),
    "low_technique": dict(finishing=15, long_shots=15, composure=14, decisions=14, flair=12,
        technique=2, first_touch=12, concentration=14, balance=12, agility=12, strength=14),
    "low_first_touch": dict(finishing=15, long_shots=15, composure=14, decisions=14, flair=12,
        technique=14, first_touch=2, concentration=14, balance=12, agility=12, strength=14),
    "low_body_control": dict(finishing=14, long_shots=14, composure=12, decisions=12, flair=12,
        technique=12, first_touch=5, concentration=12, balance=4, agility=5, strength=7),
}

DISTANCES_M = (5.0, 15.0, 25.0, 35.0)


def curve(value: float, exponent: float) -> float:
    return max(0.0, min(1.0, value)) ** exponent


def norm(value: float) -> float:
    return max(0.0, min(1.0, value / 20.0))


def calculate(sk: dict[str, float], distance_m: float, sprinting: float = 0.0) -> dict:
    n = {key: norm(sk[key]) for key in SKILLS}
    selection = (
        curve(n["composure"], 1.30) * 0.32
        + curve(n["decisions"], 1.30) * 0.28
        + curve(n["finishing"], 1.45) * 0.18
        + curve(n["long_shots"], 1.45) * 0.10
        + curve(n["concentration"], 1.20) * 0.07
        + curve(n["technique"], 1.20) * 0.05
    )
    if distance_m <= 30.0:
        execution = (
            curve(n["finishing"], 1.65) * 0.42
            + curve(n["composure"], 1.45) * 0.22
            + curve(n["first_touch"], 1.45) * 0.13
            + curve(n["technique"], 1.45) * 0.10
            + curve(n["decisions"], 1.35) * 0.08
            + curve(n["balance"], 1.25) * 0.05
        )
    elif distance_m <= 80.0:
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

    # Production poise inputs: strength, agility, first touch and composure
    # form physical_balance; body_control includes balance/agility/first touch/
    # composure/strength. Sprinting is an explicit situational input.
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
        "selection": selection,
        "execution_skill": execution,
        "composure_skill": composure_skill,
        "temperament": temperament,
        "boldness_neutral_context": boldness,
        "physical_balance_skill_component": physical_balance,
        "body_control": body_control,
        "stretched_at_sprint_0_1": stretched,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", default="Log/shot_player_skill_effects.csv")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        low = calculate(PROFILES["low_allround"], 15.0)
        elite = calculate(PROFILES["elite_allround"], 15.0)
        long_low = calculate(PROFILES["clinical_finisher"], 35.0)
        long_high = calculate(PROFILES["long_shot_specialist"], 35.0)
        assert elite["selection"] > low["selection"]
        assert long_high["execution_skill"] > long_low["execution_skill"]
        assert calculate(PROFILES["high_flair"], 25.0)["boldness_neutral_context"] > calculate(PROFILES["low_flair"], 25.0)["boldness_neutral_context"]
        assert len(PROFILES) == 12 and len(DISTANCES_M) == 4
        print("[PASS] selection responds to player skills")
        print("[PASS] long-range execution responds to Long Shots")
        print("[PASS] neutral-context boldness responds to Flair")
        print("[PASS] profile and distance coverage")
        return 0
    path = Path(args.output)
    path.parent.mkdir(parents=True, exist_ok=True)
    fields = ["profile", "distance_m", *SKILLS, "selection", "execution_skill",
              "composure_skill", "temperament", "boldness_neutral_context",
              "physical_balance_skill_component", "body_control",
              "stretched_at_sprint_0_1"]
    rows = []
    for profile, skills in PROFILES.items():
        for distance in DISTANCES_M:
            result = calculate(skills, distance)
            rows.append({"profile": profile, "distance_m": distance, **skills, **result})
    with path.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        for row in rows:
            writer.writerow({k: (f"{v:.6f}" if isinstance(v, float) else v)
                             for k, v in row.items()})
    print(f"[PASS] PLAYER_SKILL_PROFILES={len(PROFILES)}")
    print(f"[PASS] DISTANCE_BANDS={len(DISTANCES_M)}")
    print(f"[PASS] ROWS={len(rows)}")
    print(f"[INFO] OUTPUT={path}")
    print("[INFO] INPUTS=EXPLICIT_EFFECTIVE_SKILL_VALUES_0_TO_20")
    print("[INFO] FATIGUE_TRANSFORM=NOT_SIMULATED")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

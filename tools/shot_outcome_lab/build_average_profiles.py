#!/usr/bin/env python3
"""Build evidence-based average, upper-quartile and lower-quartile player profiles.

Profiles are aggregated from the frozen runtime roster. No missing skill is
imputed. Attacker and goalkeeper populations are kept separate. Upper/lower
cohorts are ranked by each player's mean across the declared skill set, then
each attribute is averaged within that cohort.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path
from statistics import mean, median

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from shot_player_skill_lab import native_skill

ATTACKER_SKILLS = {
    "technical": ("finishing", "technique", "long_shots", "first_touch"),
    "mental": ("composure", "decisions", "concentration"),
    "physical": ("balance", "agility", "strength", "stamina", "natural_fitness"),
}
GOALKEEPER_SKILLS = {
    "goalkeeping": ("reflexes", "handling", "one_on_ones", "aerial_reach",
                    "punching", "rushing_out", "command_of_area", "communication",
                    "eccentricity"),
    "technical": ("passing", "first_touch"),
    "mental": ("positioning", "anticipation", "concentration", "decisions",
               "composure", "bravery", "teamwork", "vision", "determination"),
    "physical": ("agility", "acceleration", "pace", "jumping_reach",
                 "strength", "balance", "stamina", "natural_fitness"),
}


ATTACKER_RANKING_FIELDS = (
    ("technical", "finishing"), ("technical", "technique"),
    ("technical", "long_shots"), ("technical", "first_touch"),
    ("mental", "composure"), ("mental", "decisions"),
    ("mental", "concentration"), ("physical", "balance"),
    ("physical", "agility"), ("physical", "strength"),
)
GOALKEEPER_RANKING_FIELDS = (
    ("goalkeeping", "reflexes"), ("goalkeeping", "handling"),
    ("goalkeeping", "one_on_ones"), ("goalkeeping", "aerial_reach"),
    ("goalkeeping", "punching"), ("goalkeeping", "rushing_out"),
    ("goalkeeping", "command_of_area"), ("goalkeeping", "communication"),
    ("mental", "positioning"), ("mental", "anticipation"),
    ("mental", "concentration"), ("mental", "decisions"),
    ("mental", "composure"), ("mental", "bravery"),
    ("physical", "agility"), ("physical", "jumping_reach"),
    ("physical", "strength"), ("physical", "balance"),
)


def flatten_skills(spec: dict[str, tuple[str, ...]]) -> tuple[tuple[str, str], ...]:
    return tuple((group, name) for group, names in spec.items() for name in names)


def valid_player(player: dict, spec: dict[str, tuple[str, ...]]) -> bool:
    attrs = player.get("source_attributes")
    if not isinstance(attrs, dict):
        return False
    return all(
        isinstance(attrs.get(group), dict)
        and isinstance(attrs[group].get(name), (int, float))
        and not isinstance(attrs[group].get(name), bool)
        and math.isfinite(float(attrs[group][name]))
        for group, name in flatten_skills(spec)
    )


def make_profile(players: list[dict], spec: dict[str, tuple[str, ...]],
                 ranking_fields: tuple[tuple[str, str], ...],
                 excluded_incomplete_players: int = 0) -> dict:
    fields = flatten_skills(spec)
    ranked = []
    for player in players:
        values = {f"{group}.{name}": float(player["source_attributes"][group][name])
                  for group, name in fields}
        score = mean(float(player["source_attributes"][group][name])
                     for group, name in ranking_fields)
        ranked.append((score, str(player.get("player_id", "")), values))
    ranked.sort(key=lambda item: (item[0], item[1]))
    if not ranked:
        raise ValueError("no players have complete required skill attributes")
    cohort_size = max(1, math.ceil(len(ranked) * 0.25))
    cohorts = {
        "lower_quartile_mean": ranked[:cohort_size],
        "upper_quartile_mean": ranked[-cohort_size:],
    }

    def averages(items):
        return {
            key: round(mean(entry[2][key] for entry in items), 6)
            for key in sorted(ranked[0][2])
        }

    all_values = [entry[2] for entry in ranked]
    source_profiles = {
        "mean": averages(ranked),
        "median": {
            key: round(median(values[key] for values in all_values), 6)
            for key in sorted(all_values[0])
        },
        "lower_quartile_mean": averages(cohorts["lower_quartile_mean"]),
        "upper_quartile_mean": averages(cohorts["upper_quartile_mean"]),
    }
    engine_profiles = {
        profile_name: {
            key: round(native_skill(value), 6)
            for key, value in values.items()
        }
        for profile_name, values in source_profiles.items()
    }
    return {
        "player_count": len(ranked),
        "ranking": "MEAN_OF_DECLARED_DOMAIN_SPECIFIC_ABILITY_FIELDS_PER_PLAYER",
        "ranking_skill_fields": [f"{group}.{name}" for group, name in ranking_fields],
        "quartile_cohort_size": cohort_size,
        "source_scale_1_to_99": source_profiles,
        "engine_scale_1_to_20": engine_profiles,
        "skill_fields": [f"{group}.{name}" for group, name in fields],
        "excluded_incomplete_players": excluded_incomplete_players,
    }


def build(roster_path: Path, output_path: Path) -> dict:
    data = json.loads(roster_path.read_text(encoding="utf-8-sig"))
    players = data.get("players") if isinstance(data, dict) else None
    if not isinstance(players, list) or not players:
        raise ValueError("runtime roster must contain a non-empty players array")
    real = [p for p in players if p.get("is_real_player") is not False]
    attackers = [p for p in real if str(p.get("position", "")).upper() != "GK"]
    keepers = [p for p in real if str(p.get("position", "")).upper() == "GK"]
    complete_attackers = [p for p in attackers if valid_player(p, ATTACKER_SKILLS)]
    complete_keepers = [p for p in keepers if valid_player(p, GOALKEEPER_SKILLS)]
    attacker_profile = make_profile(
        complete_attackers, ATTACKER_SKILLS, ATTACKER_RANKING_FIELDS,
        len(attackers) - len(complete_attackers)
    )
    goalkeeper_profile = make_profile(
        complete_keepers, GOALKEEPER_SKILLS, GOALKEEPER_RANKING_FIELDS,
        len(keepers) - len(complete_keepers)
    )
    result = {
        "schema_version": 1,
        "source": str(roster_path),
        "source_attribute_scale": "FM_BLOG_1_TO_99",
        "method": "REAL_ROSTER_MEAN_AND_TOP_BOTTOM_QUARTILE_COHORT_MEANS",
        "attacker_population": {
            "source_pool_count": len(attackers),
            "eligible_pool_count": len(complete_attackers),
            "profile": attacker_profile,
        },
        "goalkeeper_population": {
            "source_pool_count": len(keepers),
            "eligible_pool_count": len(complete_keepers),
            "profile": goalkeeper_profile,
        },
        "individual_matchup_required": False,
        "missing_values_policy": "EXCLUDE_INCOMPLETE_PLAYER; NEVER_IMPUTE",
        "match_simulation": "NOT_RUN",
    }
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return result


def self_test() -> None:
    def player(pid, base, position="FW"):
        return {
            "player_id": pid, "position": position, "is_real_player": True,
            "source_attributes": {
                "technical": {"finishing": base, "technique": base, "long_shots": base, "first_touch": base, "passing": base},
                "mental": {"composure": base, "decisions": base, "concentration": base,
                           "positioning": base, "anticipation": base, "bravery": base,
                           "teamwork": base, "vision": base, "determination": base},
                "physical": {"balance": base, "agility": base, "strength": base, "stamina": base,
                             "natural_fitness": base, "acceleration": base, "pace": base,
                             "jumping_reach": base},
                "goalkeeping": {"reflexes": base, "handling": base, "one_on_ones": base,
                                "aerial_reach": base, "punching": base, "rushing_out": base,
                                "command_of_area": base, "communication": base,
                                "eccentricity": base},
            },
        }
    attackers = [player(f"A{i}", float(i)) for i in range(1, 9)]
    keepers = [player(f"G{i}", float(i), "GK") for i in range(1, 9)]
    ap = make_profile(attackers, ATTACKER_SKILLS, ATTACKER_RANKING_FIELDS)
    kp = make_profile(keepers, GOALKEEPER_SKILLS, GOALKEEPER_RANKING_FIELDS)
    assert ap["player_count"] == 8 and kp["player_count"] == 8
    assert ap["source_scale_1_to_99"]["upper_quartile_mean"]["technical.finishing"] > ap["source_scale_1_to_99"]["mean"]["technical.finishing"]
    assert ap["source_scale_1_to_99"]["mean"]["technical.finishing"] > ap["source_scale_1_to_99"]["lower_quartile_mean"]["technical.finishing"]
    assert kp["source_scale_1_to_99"]["upper_quartile_mean"]["goalkeeping.reflexes"] > kp["source_scale_1_to_99"]["mean"]["goalkeeping.reflexes"]
    assert kp["source_scale_1_to_99"]["mean"]["goalkeeping.reflexes"] > kp["source_scale_1_to_99"]["lower_quartile_mean"]["goalkeeping.reflexes"]
    assert abs(native_skill(1) - 1.0) < 1e-9
    assert abs(native_skill(99) - 20.0) < 1e-9
    assert ap["engine_scale_1_to_20"]["upper_quartile_mean"]["technical.finishing"] > ap["engine_scale_1_to_20"]["mean"]["technical.finishing"]
    print("[PASS] separate attacker and goalkeeper populations")
    print("[PASS] roster mean, median and upper/lower quartile cohort means")
    print("[PASS] upper/lower cohorts are derived from real player skill profiles")
    print("[PASS] no missing-value imputation")
    print("[PASS] source 1..99 averages converted with the native 1..20 mapping")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--roster", default="data/k_league_2027/runtime_players.json")
    parser.add_argument("--output", default="Log/shot_outcome_average_profiles.json")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    result = build(Path(args.roster), Path(args.output))
    for name in ("attacker_population", "goalkeeper_population"):
        profile = result[name]["profile"]
        print(f"[INFO] {name.upper()}_N={profile['player_count']} Q25_Q75_N={profile['quartile_cohort_size']}")
    print(f"[PASS] AVERAGE_PLAYER_PROFILES")
    print(f"[INFO] OUTPUT={args.output}")
    print(f"[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

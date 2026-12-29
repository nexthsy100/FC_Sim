#!/usr/bin/env python3
"""Generate balanced deterministic synthetic shot opportunities for offline replay."""
from __future__ import annotations
import argparse
import json
from pathlib import Path
from collections import Counter

DISTANCE_BANDS = (
    ("CLOSE", (42.0, 62.0, 82.0, 98.0)),
    ("BOX", (112.0, 136.0, 160.0, 182.0)),
    ("MID_RANGE", (194.0, 210.0, 224.0, 230.0)),
    ("LONG_RANGE", (242.0, 258.0, 274.0, 290.0)),
)
QUALITY = (0.25, 0.50, 0.75, 0.95)
PRESSURE = (0.05, 0.35, 0.65, 0.95)
COMPOSURE = (0.0, 0.5, 1.0)
TIMES = (0, 180_000, 600_000, 900_000, 1_500_000)
SHOTS = (0, 4, 10, 14, 18, 24)

def build(count: int) -> list[dict]:
    rows = []
    for i in range(count):
        band_index = i % len(DISTANCE_BANDS)
        band_name, distances = DISTANCE_BANDS[band_index]
        cycle = i // len(DISTANCE_BANDS)
        quality = QUALITY[cycle % len(QUALITY)]
        pressure = PRESSURE[(cycle // 4) % len(PRESSURE)]
        composure = COMPOSURE[(cycle // 16) % len(COMPOSURE)]
        release_eligible = bool((cycle // 3) % 2)
        better_placed = bool((cycle // 6) % 2) if cycle % 5 == 0 else False
        gate = "BETTER_PLACED" if better_placed else ("RELEASE_ELIGIBLE" if release_eligible else "NO_RELEASE")
        rows.append({
            "schema_version": 2,
            "opportunity_key": f"synthetic-{i + 1:06d}",
            "scenario_source": "synthetic_stratified_v2",
            "scenario_class": f"{band_name}_{gate}",
            "baseline_profile": "fc_sim_default",
            "distance": distances[cycle % len(distances)],
            "angle_clarity": quality,
            "angle_quality": 0.30 + 0.70 * quality,
            "corridor_clarity": 0.15 + 0.85 * quality,
            "reach": 0.40 + 0.60 * quality,
            "stretched": composure,
            "physical_balance": 1.0 - composure * 0.55,
            "first_time": 1.0 - quality if cycle % 3 == 0 else composure * 0.35,
            "sight_cover": 1.0 - quality,
            "pressure": pressure,
            "selection": 0.30 + 0.90 * quality,
            "boldness": 0.70 + 0.60 * quality,
            "risk": (quality + 1.0 - pressure) / 2.0,
            "striking_range": 220.0 + 60.0 * QUALITY[(cycle // 2) % len(QUALITY)],
            "shots_so_far": SHOTS[(cycle // 8) % len(SHOTS)],
            "spread": 0.15 + 0.75 * QUALITY[(cycle // 3) % len(QUALITY)],
            "bar_population": 0.85 + 0.30 * QUALITY[(cycle // 5) % len(QUALITY)],
            "match_time_ms": TIMES[(cycle // 12) % len(TIMES)],
            "opponent_recently_conceded": bool((cycle // 7) % 2),
            "own_recently_conceded": bool((cycle // 11) % 2),
            "better_placed": better_placed,
            "release_eligible": release_eligible,
        })
    return rows

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", type=int, default=1320)
    parser.add_argument("--output", default="Log/shot_decision_synthetic_v2.jsonl")
    args = parser.parse_args()
    if not 100 <= args.count <= 100000:
        parser.error("--count must be between 100 and 100000")
    path = Path(args.output)
    path.parent.mkdir(parents=True, exist_ok=True)
    rows = build(args.count)
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        for row in rows:
            stream.write(json.dumps(row, separators=(",", ":"), sort_keys=True) + "\n")
    print(f"[PASS] SYNTHETIC_SCENARIOS={len(rows)}")
    print(f"[INFO] RELEASE_ELIGIBLE={sum(row['release_eligible'] for row in rows)}")
    print(f"[INFO] BETTER_PLACED={sum(row['better_placed'] for row in rows)}")
    print(f"[INFO] SCENARIO_CLASSES={dict(sorted(Counter(row['scenario_class'] for row in rows).items()))}")
    print("[INFO] SOURCE=DETERMINISTIC_SYNTHETIC_NOT_MATCH_TELEMETRY")
    print("[INFO] STRATA=DISTANCExRELEASE_GATExQUALITYxPRESSURExCOMPOSURE")
    print(f"[INFO] INPUT={path}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

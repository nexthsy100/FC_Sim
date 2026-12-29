#!/usr/bin/env python3
"""Generate deterministic synthetic shot opportunities for offline Rust replay."""
from __future__ import annotations
import argparse, json
from pathlib import Path

DISTANCES = [38.0, 58.0, 82.0, 108.0, 128.0, 150.0, 174.0, 184.0, 205.0, 235.0, 270.0]
LEVELS = [0.15, 0.40, 0.65, 0.90]
TIMES = [0, 180_000, 600_000, 900_000, 1_500_000]
SHOTS = [0, 4, 10, 14, 18, 24]
BOOLS = [False, True]

def build(count: int) -> list[dict]:
    rows = []
    for i in range(count):
        level = LEVELS[(i // 3) % 4]
        row = {
            "schema_version": 2, "opportunity_key": f"synthetic-{i+1:06d}",
            "scenario_source": "synthetic_stratified", "baseline_profile": "fc_sim_default",
            "distance": DISTANCES[i % len(DISTANCES)],
            "angle_clarity": LEVELS[(i // 7) % 4],
            "angle_quality": 0.35 + 0.65 * level,
            "corridor_clarity": 0.20 + 0.80 * LEVELS[(i // 5) % 4],
            "reach": 0.45 + 0.55 * LEVELS[(i // 9) % 4],
            "stretched": LEVELS[(i // 13) % 4],
            "physical_balance": 1.0 - LEVELS[(i // 17) % 4] * 0.65,
            "first_time": LEVELS[(i // 19) % 4],
            "sight_cover": LEVELS[(i // 23) % 4],
            "pressure": LEVELS[(i // 11) % 4],
            "selection": 0.30 + 0.90 * LEVELS[(i // 29) % 4],
            "boldness": 0.70 + 0.60 * LEVELS[(i // 31) % 4],
            "risk": LEVELS[(i // 37) % 4],
            "striking_range": 220.0 + 60.0 * LEVELS[(i // 41) % 4],
            "shots_so_far": SHOTS[(i // 43) % len(SHOTS)],
            "spread": 0.15 + 0.75 * LEVELS[(i // 47) % 4],
            "bar_population": 0.85 + 0.30 * LEVELS[(i // 53) % 4],
            "match_time_ms": TIMES[(i // 59) % len(TIMES)],
            "opponent_recently_conceded": BOOLS[(i // 61) % 2],
            "own_recently_conceded": BOOLS[(i // 67) % 2],
            "better_placed": BOOLS[(i // 71) % 2] if i % 5 == 0 else False,
            "release_eligible": BOOLS[(i // 73) % 2] if i % 7 == 0 else False,
        }
        rows.append(row)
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
    with path.open("w", encoding="utf-8", newline="\\n") as stream:
        for row in rows:
            stream.write(json.dumps(row, separators=(",", ":"), sort_keys=True) + "\\n")
    print(f"[PASS] SYNTHETIC_SCENARIOS={len(rows)}")
    print("[INFO] SOURCE=DETERMINISTIC_SYNTHETIC_NOT_MATCH_TELEMETRY")
    print(f"[INFO] INPUT={path}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

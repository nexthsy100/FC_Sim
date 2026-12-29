#!/usr/bin/env python3
"""Summarize targeted settle/history boundary replays from production Rust output."""
from __future__ import annotations

import argparse
import csv
from collections import defaultdict
from pathlib import Path


def read_rows(path: Path) -> list[dict]:
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    if not rows:
        raise ValueError(f"{path}: no replay rows")
    required = {"profile", "match_time_ms", "shots_so_far", "situational",
                "shot_history", "appetite", "threshold", "outcome"}
    missing = required - set(rows[0])
    if missing:
        raise ValueError(f"{path}: missing columns {sorted(missing)}")
    return rows


def aggregate(kind: str, rows: list[dict]) -> list[dict]:
    groups: dict[tuple[str, str], list[dict]] = defaultdict(list)
    for row in rows:
        axis = row["match_time_ms"] if kind == "SETTLE" else row["shots_so_far"]
        groups[(row["profile"], axis)].append(row)
    output = []
    for (profile, axis), items in sorted(groups.items(), key=lambda x: (x[0][0], int(x[0][1]))):
        counts = {name: sum(row["outcome"] == name for row in items)
                  for name in ("SHOOT", "PASS", "HOLD")}
        n = len(items)
        output.append({
            "experiment": kind,
            "profile": profile,
            "boundary_value": axis,
            "opportunities": n,
            "shoot": counts["SHOOT"],
            "pass": counts["PASS"],
            "hold": counts["HOLD"],
            "shoot_rate_pct": f'{100.0 * counts["SHOOT"] / n:.3f}',
            "mean_situational": f'{sum(float(r["situational"]) for r in items) / n:.6f}',
            "mean_shot_history": f'{sum(float(r["shot_history"]) for r in items) / n:.6f}',
            "mean_appetite": f'{sum(float(r["appetite"]) for r in items) / n:.6f}',
            "mean_threshold": f'{sum(float(r["threshold"]) for r in items) / n:.6f}',
        })
    return output


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--settle", default="Log/shot_player_settle_boundary_opportunities.csv")
    parser.add_argument("--history", default="Log/shot_player_history_boundary_opportunities.csv")
    parser.add_argument("--output", default="Log/shot_player_boundary_summary.csv")
    args = parser.parse_args()

    rows = aggregate("SETTLE", read_rows(Path(args.settle)))
    rows += aggregate("HISTORY", read_rows(Path(args.history)))
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    fields = ["experiment", "profile", "boundary_value", "opportunities",
              "shoot", "pass", "hold", "shoot_rate_pct", "mean_situational",
              "mean_shot_history", "mean_appetite", "mean_threshold"]
    with output.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    if not any(r["experiment"] == "SETTLE" for r in rows):
        raise ValueError("settle boundary summary is empty")
    if not any(r["experiment"] == "HISTORY" for r in rows):
        raise ValueError("history boundary summary is empty")
    print(f"[PASS] SUMMARY_ROWS={len(rows)}")
    print(f"[INFO] OUTPUT={output}")
    print("[INFO] SETTLE_AND_HISTORY_REPLAY=PRODUCTION_RUST_MATH")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

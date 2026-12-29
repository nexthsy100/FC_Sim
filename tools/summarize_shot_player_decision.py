#!/usr/bin/env python3
"""Aggregate the production Rust replay into per-player and per-position reports."""
from __future__ import annotations

import argparse
import csv
import json
import math
from collections import defaultdict
from pathlib import Path


PROFILES = ("candidate_default", "fc_sim_default_reference")
BANDS = (
    ("close_le_100u", lambda d: d <= 100.0),
    ("box_101_184u", lambda d: 100.0 < d <= 184.0),
    ("mid_185_230u", lambda d: 184.0 < d <= 230.0),
    ("long_gt_230u", lambda d: d > 230.0),
)


def pearson(xs: list[float], ys: list[float]) -> float:
    if len(xs) != len(ys) or len(xs) < 2:
        return 0.0
    mx = sum(xs) / len(xs)
    my = sum(ys) / len(ys)
    vx = sum((x - mx) ** 2 for x in xs) / len(xs)
    vy = sum((y - my) ** 2 for y in ys) / len(ys)
    if vx <= 0.0 or vy <= 0.0:
        return 0.0
    cov = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / len(xs)
    return cov / math.sqrt(vx * vy)


def load_inputs(path: Path) -> list[dict]:
    rows = []
    with path.open("r", encoding="utf-8-sig") as stream:
        for line_no, line in enumerate(stream, 1):
            if not line.strip():
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError as exc:
                raise ValueError(f"{path}:{line_no}: {exc}") from exc
            if not isinstance(row, dict):
                raise ValueError(f"{path}:{line_no}: record must be an object")
            rows.append(row)
    if not rows:
        raise ValueError("player decision input JSONL is empty")
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input-jsonl", default="Log/shot_player_decision_inputs.jsonl")
    parser.add_argument("--opportunities", default="Log/shot_player_decision_opportunities.csv")
    parser.add_argument("--output", default="Log/shot_player_decision_effects.csv")
    parser.add_argument("--positions-output", default="Log/shot_player_decision_positions.csv")
    args = parser.parse_args()

    inputs = load_inputs(Path(args.input_jsonl))
    player_first_rows: dict[str, dict] = {}
    player_order: list[str] = []
    player_boldness_sums: dict[str, float] = defaultdict(float)
    player_boldness_counts: dict[str, int] = defaultdict(int)
    for row in inputs:
        pid = str(row.get("player_id", ""))
        if not pid:
            raise ValueError("input record missing player_id")
        if pid not in player_first_rows:
            player_first_rows[pid] = row
            player_order.append(pid)
        player_boldness_sums[pid] += float(row["boldness"])
        player_boldness_counts[pid] += 1
    if len(inputs) % len(player_order) != 0:
        raise ValueError("input rows are not evenly distributed across players")
    per_player = len(inputs) // len(player_order)
    for i, row in enumerate(inputs):
        expected = player_order[i // per_player]
        if str(row.get("player_id")) != expected:
            raise ValueError("input rows must be grouped contiguously by player")

    stats = {
        profile: {
            pid: {
                "counts": {"SHOOT": 0, "PASS": 0, "HOLD": 0},
                "bands": {name: {"SHOOT": 0, "PASS": 0, "HOLD": 0} for name, _ in BANDS},
                "appetite_sum": 0.0,
                "threshold_sum": 0.0,
                "reasons": {"APPETITE_REACHED_SHOOT": 0, "BETTER_PLACED_PASS": 0, "RELEASE_ELIGIBLE_PASS": 0, "NO_RELEASE_GATE_HOLD": 0},
                "rows": 0,
            }
            for pid in player_order
        }
        for profile in PROFILES
    }

    with Path(args.opportunities).open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        required = {"profile", "opportunity_index", "distance", "appetite", "threshold", "outcome"}
        if not required.issubset(set(reader.fieldnames or [])):
            raise ValueError(f"Rust opportunity CSV missing fields: {sorted(required - set(reader.fieldnames or []))}")
        seen = {profile: 0 for profile in PROFILES}
        for row in reader:
            profile = row["profile"]
            if profile not in stats:
                continue
            index = int(row["opportunity_index"])
            if not 1 <= index <= len(inputs):
                raise ValueError(f"opportunity_index outside input range: {index}")
            player_index = (index - 1) // per_player
            pid = player_order[player_index]
            outcome = row["outcome"]
            if outcome not in ("SHOOT", "PASS", "HOLD"):
                raise ValueError(f"invalid outcome: {outcome}")
            bucket = stats[profile][pid]
            bucket["counts"][outcome] += 1
            distance = float(row["distance"])
            for band_name, predicate in BANDS:
                if predicate(distance):
                    bucket["bands"][band_name][outcome] += 1
                    break
            bucket["appetite_sum"] += float(row["appetite"])
            bucket["threshold_sum"] += float(row["threshold"])
            reason = row.get("decision_reason", "")
            if reason in bucket["reasons"]:
                bucket["reasons"][reason] += 1
            bucket["rows"] += 1
            seen[profile] += 1

    for profile in PROFILES:
        if seen[profile] != len(inputs):
            raise ValueError(f"{profile}: expected {len(inputs)} replay rows, found {seen[profile]}")
    expected_rows = len(inputs) * len(PROFILES)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "player_id", "name", "club_id", "position", "skill_source",
        "selection", "mean_boldness", "striking_range_units", "scenario_count",
        "candidate_shoot", "candidate_pass", "candidate_hold", "candidate_shoot_rate_pct",
        "reference_shoot", "reference_pass", "reference_hold", "reference_shoot_rate_pct",
        "shoot_delta", "shoot_rate_delta_pp", "candidate_mean_appetite", "candidate_mean_threshold",
        "candidate_appetite_reached_shoot", "candidate_better_placed_pass",
        "candidate_release_eligible_pass", "candidate_no_release_gate_hold",
        "reference_appetite_reached_shoot", "reference_better_placed_pass",
        "reference_release_eligible_pass", "reference_no_release_gate_hold",
    ]
    for band_name, _ in BANDS:
        fieldnames.extend([
            f"candidate_{band_name}_shoot", f"candidate_{band_name}_pass",
            f"candidate_{band_name}_hold",
        ])

    player_rows = []
    for pid in player_order:
        meta = player_first_rows[pid]
        candidate = stats["candidate_default"][pid]
        reference = stats["fc_sim_default_reference"][pid]
        n = candidate["rows"]
        if n != per_player or reference["rows"] != per_player:
            raise ValueError(f"{pid}: incomplete player replay")
        cs, rs = candidate["counts"], reference["counts"]
        row = {
            "player_id": pid,
            "name": meta.get("player_name", ""),
            "club_id": meta.get("club_id", ""),
            "position": meta.get("position", ""),
            "skill_source": meta.get("skill_source", ""),
            "selection": f'{float(meta["selection"]):.6f}',
            "mean_boldness": f'{player_boldness_sums[pid] / player_boldness_counts[pid]:.6f}',
            "striking_range_units": f'{float(meta["striking_range"]):.3f}',
            "scenario_count": n,
            "candidate_shoot": cs["SHOOT"],
            "candidate_pass": cs["PASS"],
            "candidate_hold": cs["HOLD"],
            "candidate_shoot_rate_pct": f'{100.0 * cs["SHOOT"] / n:.3f}',
            "reference_shoot": rs["SHOOT"],
            "reference_pass": rs["PASS"],
            "reference_hold": rs["HOLD"],
            "reference_shoot_rate_pct": f'{100.0 * rs["SHOOT"] / n:.3f}',
            "shoot_delta": cs["SHOOT"] - rs["SHOOT"],
            "shoot_rate_delta_pp": f'{100.0 * (cs["SHOOT"] - rs["SHOOT"]) / n:.3f}',
            "candidate_mean_appetite": f'{candidate["appetite_sum"] / n:.6f}',
            "candidate_mean_threshold": f'{candidate["threshold_sum"] / n:.6f}',
            "candidate_appetite_reached_shoot": candidate["reasons"]["APPETITE_REACHED_SHOOT"],
            "candidate_better_placed_pass": candidate["reasons"]["BETTER_PLACED_PASS"],
            "candidate_release_eligible_pass": candidate["reasons"]["RELEASE_ELIGIBLE_PASS"],
            "candidate_no_release_gate_hold": candidate["reasons"]["NO_RELEASE_GATE_HOLD"],
            "reference_appetite_reached_shoot": reference["reasons"]["APPETITE_REACHED_SHOOT"],
            "reference_better_placed_pass": reference["reasons"]["BETTER_PLACED_PASS"],
            "reference_release_eligible_pass": reference["reasons"]["RELEASE_ELIGIBLE_PASS"],
            "reference_no_release_gate_hold": reference["reasons"]["NO_RELEASE_GATE_HOLD"],
        }
        for band_name, _ in BANDS:
            for outcome in ("SHOOT", "PASS", "HOLD"):
                row[f"candidate_{band_name}_{outcome.lower()}"] = candidate["bands"][band_name][outcome]
        player_rows.append(row)

    with output.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(player_rows)

    position_groups = defaultdict(list)
    for row in player_rows:
        position_groups[row["position"]].append(row)
    pos_path = Path(args.positions_output)
    pos_path.parent.mkdir(parents=True, exist_ok=True)
    with pos_path.open("w", encoding="utf-8-sig", newline="") as stream:
        fields = [
            "position", "players", "scenarios", "candidate_shoot", "candidate_pass",
            "candidate_hold", "candidate_shoot_rate_pct", "candidate_no_release_gate_hold", "reference_shoot",
            "reference_shoot_rate_pct", "reference_no_release_gate_hold", "shoot_rate_delta_pp",
        ]
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        for position, group in sorted(position_groups.items()):
            total = sum(int(r["scenario_count"]) for r in group)
            cshoot = sum(int(r["candidate_shoot"]) for r in group)
            cpass = sum(int(r["candidate_pass"]) for r in group)
            chold = sum(int(r["candidate_hold"]) for r in group)
            rshoot = sum(int(r["reference_shoot"]) for r in group)
            c_no_release_hold = sum(int(r["candidate_no_release_gate_hold"]) for r in group)
            r_no_release_hold = sum(int(r["reference_no_release_gate_hold"]) for r in group)
            writer.writerow({
                "position": position, "players": len(group), "scenarios": total,
                "candidate_shoot": cshoot, "candidate_pass": cpass, "candidate_hold": chold,
                "candidate_shoot_rate_pct": f"{100.0 * cshoot / total:.3f}",
                "candidate_no_release_gate_hold": c_no_release_hold,
                "reference_shoot": rshoot,
                "reference_shoot_rate_pct": f"{100.0 * rshoot / total:.3f}",
                "reference_no_release_gate_hold": r_no_release_hold,
                "shoot_rate_delta_pp": f"{100.0 * (cshoot - rshoot) / total:.3f}",
            })

    selections = [float(r["selection"]) for r in player_rows]
    shoot_rates = [float(r["candidate_shoot_rate_pct"]) for r in player_rows]
    boldness = [float(r["mean_boldness"]) for r in player_rows]
    print(f"[PASS] PLAYER_COUNT={len(player_rows)}")
    print(f"[PASS] SCENARIOS_PER_PLAYER={per_player}")
    print(f"[PASS] RUST_REPLAY_ROWS={expected_rows}")
    print(f"[INFO] SELECTION_VS_SHOOT_RATE_CORRELATION={pearson(selections, shoot_rates):.4f}")
    print(f"[INFO] BOLDNESS_VS_SHOOT_RATE_CORRELATION={pearson(boldness, shoot_rates):.4f}")
    print(f"[INFO] PLAYER_REPORT={output}")
    print(f"[INFO] POSITION_REPORT={pos_path}")
    print("[INFO] CONTEXT=CONTROLLED_SYNTHETIC_OPPORTUNITIES_NOT_MATCH_TELEMETRY")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

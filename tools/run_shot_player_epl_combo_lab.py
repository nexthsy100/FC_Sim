#!/usr/bin/env python3
"""Run EPL-anchored 2^4 shot-decision combinations through production Rust math.

This is a controlled offline replay over synthetic opportunities derived from
real player skills. It is not a match simulation and its SHOOT share is not a
shots-per-team-per-match estimate.
"""
from __future__ import annotations

import argparse
import csv
import json
import shutil
import subprocess
from collections import defaultdict
from pathlib import Path

PROFILES = (
    ("epl_reference", 0),
    ("epl_shot_bar", 1),
    ("epl_box_relief", 2),
    ("epl_shot_bar_box_relief", 3),
    ("epl_stretch_cost", 4),
    ("epl_shot_bar_stretch_cost", 5),
    ("epl_box_relief_stretch_cost", 6),
    ("epl_shot_bar_box_relief_stretch_cost", 7),
    ("epl_first_time_cost", 8),
    ("epl_shot_bar_first_time_cost", 9),
    ("epl_box_relief_first_time_cost", 10),
    ("epl_shot_bar_box_relief_first_time_cost", 11),
    ("epl_stretch_cost_first_time_cost", 12),
    ("epl_shot_bar_stretch_cost_first_time_cost", 13),
    ("epl_box_relief_stretch_cost_first_time_cost", 14),
    ("epl_all_four", 15),
)
BASE = {
    "shot_bar_base": 0.855, "box_relief": 0.220,
    "stretch_cost": 0.450, "first_time_cost": 0.800,
    "shot_settle_ms": 900000, "history_start_shots": 14,
    "history_step_penalty": 0.040, "history_floor": 0.350,
}
VARIANTS = {
    "shot_bar_base": 0.840,
    "box_relief": 0.260,
    "stretch_cost": 0.350,
    "first_time_cost": 0.600,
}
SCENARIOS_PER_PLAYER = 480
OUTCOMES = ("SHOOT", "PASS", "HOLD")


def profile_parameters(mask: int) -> dict:
    values = dict(BASE)
    for bit, key in enumerate(VARIANTS):
        if mask & (1 << bit):
            values[key] = VARIANTS[key]
    return values


def read_player_index(path: Path) -> list[dict]:
    players: list[dict] = []
    current_id = None
    row_count = 0
    row_index = 0
    with path.open("r", encoding="utf-8-sig") as stream:
        for line_no, line in enumerate(stream, 1):
            if not line.strip():
                continue
            row = json.loads(line)
            pid = str(row.get("player_id", ""))
            if row_index % SCENARIOS_PER_PLAYER == 0:
                if current_id is not None and row_count != SCENARIOS_PER_PLAYER:
                    raise ValueError(f"{current_id}: expected {SCENARIOS_PER_PLAYER} input rows, got {row_count}")
                players.append({
                    "player_id": pid, "name": row.get("player_name", ""),
                    "club_id": row.get("club_id", ""), "position": row.get("position", ""),
                })
                current_id, row_count = pid, 0
            elif pid != current_id:
                raise ValueError("input rows must be grouped in contiguous 480-row player blocks")
            row_count += 1
            row_index += 1
    if not players or row_count != SCENARIOS_PER_PLAYER:
        raise ValueError("input corpus has an incomplete final player block")
    return players


def replay_one(args: argparse.Namespace, profile: str, baseline: bool,
               temp_dir: Path, log_stream) -> tuple[dict, list[dict], list[dict]]:
    profiles_csv = temp_dir / f"{profile}_profiles.csv"
    opportunities_csv = temp_dir / f"{profile}_opportunities.csv"
    effects_csv = (Path(args.effects_output) if baseline
                   else temp_dir / f"{profile}_effects_unused.csv")
    command = [
        "cargo", "run", "--manifest-path", args.manifest,
        "--", "--input", args.input, "--profiles", profile,
        "--baseline-profile", "epl_reference",
        "--require-release-gate", "true",
        "--skip-parameter-effects", "false" if baseline else "true",
        "--output", str(profiles_csv),
        "--effects-output", str(effects_csv),
        "--opportunities-output", str(opportunities_csv),
    ]
    result = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", errors="replace")
    log_stream.write(f"\n===== {profile} =====\n")
    log_stream.write(result.stdout)
    log_stream.write(result.stderr)
    log_stream.flush()
    if result.returncode:
        raise RuntimeError(f"Rust replay failed for {profile} (exit {result.returncode}); see {args.log}")
    with profiles_csv.open("r", encoding="utf-8-sig", newline="") as stream:
        summary_rows = list(csv.DictReader(stream))
    if len(summary_rows) != 1 or summary_rows[0]["profile"] != profile:
        raise ValueError(f"{profile}: expected exactly one matching Rust profile summary")
    player_counts = [
        {"SHOOT": 0, "PASS": 0, "HOLD": 0, "rows": 0}
        for _ in args.players
    ]
    position_counts: dict[str, dict] = defaultdict(
        lambda: {"SHOOT": 0, "PASS": 0, "HOLD": 0, "rows": 0, "players": set()}
    )
    with opportunities_csv.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        required = {"opportunity_index", "outcome"}
        if not required.issubset(reader.fieldnames or []):
            raise ValueError(f"{profile}: opportunity report is missing required columns")
        seen = 0
        for row in reader:
            index = int(row["opportunity_index"])
            if not 1 <= index <= len(args.players) * SCENARIOS_PER_PLAYER:
                raise ValueError(f"{profile}: opportunity index out of range: {index}")
            player_index = (index - 1) // SCENARIOS_PER_PLAYER
            meta = args.players[player_index]
            outcome = row["outcome"]
            if outcome not in OUTCOMES:
                raise ValueError(f"{profile}: invalid outcome {outcome!r}")
            player_counts[player_index][outcome] += 1
            player_counts[player_index]["rows"] += 1
            pos = str(meta["position"] or "UNKNOWN")
            position_counts[pos][outcome] += 1
            position_counts[pos]["rows"] += 1
            position_counts[pos]["players"].add(meta["player_id"])
            seen += 1
    expected = len(args.players) * SCENARIOS_PER_PLAYER
    if seen != expected or any(x["rows"] != SCENARIOS_PER_PLAYER for x in player_counts):
        raise ValueError(f"{profile}: expected {expected} opportunity rows, found {seen}")
    del profiles_csv
    opportunities_csv.unlink(missing_ok=True)
    if not baseline:
        effects_csv.unlink(missing_ok=True)
    return summary_rows[0], player_counts, [
        {"position": pos, **values} for pos, values in sorted(position_counts.items())
    ]


def write_csv(path: Path, fields: list[str], rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def run(args: argparse.Namespace) -> int:
    args.players = read_player_index(Path(args.input))
    output = Path(args.output_dir)
    output.mkdir(parents=True, exist_ok=True)
    args.effects_output = output / "shot_player_epl_single_variable_effects.csv"
    log_path = Path(args.log)
    log_path.parent.mkdir(parents=True, exist_ok=True)
    temp_dir = output / ".epl_combo_work"
    if temp_dir.exists():
        shutil.rmtree(temp_dir)
    temp_dir.mkdir(parents=True)
    summaries: list[dict] = []
    per_profile_players: dict[str, list[dict]] = {}
    per_profile_positions: dict[str, list[dict]] = {}
    try:
        with log_path.open("w", encoding="utf-8") as log_stream:
            log_stream.write("EPL 2^4 shot decision combination replay\n")
            log_stream.write("BASELINE=production defaults; SHOT_BAR_BASE=0.855\n")
            log_stream.write("MATCH_SIMULATION=NOT_RUN\n")
            for index, (profile, mask) in enumerate(PROFILES):
                summary, player_counts, position_counts = replay_one(
                    args, profile, index == 0, temp_dir, log_stream
                )
                summaries.append({
                    **summary, "combination_mask": mask,
                    "changed_variables": ";".join(
                        key for bit, key in enumerate(VARIANTS) if mask & (1 << bit)
                    ) or "NONE",
                    **{f"parameter_{k}": v for k, v in profile_parameters(mask).items()},
                    "epl_shots_per_team_per_match_target": "12.505",
                    "shoot_rate_unit": "SYNTHETIC_OPPORTUNITY_PERCENT",
                    "epl_comparison": "NOT_DIRECTLY_COMPARABLE",
                })
                per_profile_players[profile] = player_counts
                per_profile_positions[profile] = position_counts
                log_stream.write(
                    f"[PASS] PROFILE={profile} MASK={mask} "
                    f"SHOOT={summary['shoot']} PASS={summary['pass']} HOLD={summary['hold']}\n"
                )
        reference_summary = summaries[0]
        for summary in summaries:
            for outcome in ("shoot", "pass", "hold"):
                summary[f"{outcome}_delta_vs_epl_reference"] = (
                    int(summary[outcome]) - int(reference_summary[outcome])
                )
            summary["shoot_rate_delta_pp"] = (
                float(summary["shoot_rate_pct"]) - float(reference_summary["shoot_rate_pct"])
            )
        reference_players = per_profile_players["epl_reference"]
        player_rows = []
        for profile, _mask in PROFILES:
            for i, counts in enumerate(per_profile_players[profile]):
                meta = args.players[i]
                ref = reference_players[i]
                n = counts["rows"]
                player_rows.append({
                    "profile": profile, **meta, "opportunities": n,
                    "shoot": counts["SHOOT"], "pass": counts["PASS"], "hold": counts["HOLD"],
                    "shoot_rate_pct": f"{100.0 * counts['SHOOT'] / n:.4f}",
                    "shoot_delta_vs_epl_reference": counts["SHOOT"] - ref["SHOOT"],
                    "pass_delta_vs_epl_reference": counts["PASS"] - ref["PASS"],
                    "hold_delta_vs_epl_reference": counts["HOLD"] - ref["HOLD"],
                    "shoot_rate_delta_pp": f"{100.0 * (counts['SHOOT'] - ref['SHOOT']) / n:.4f}",
                })
        position_rows = []
        for profile, _mask in PROFILES:
            current = {r["position"]: r for r in per_profile_positions[profile]}
            reference = {r["position"]: r for r in per_profile_positions["epl_reference"]}
            for position, counts in sorted(current.items()):
                ref = reference[position]
                n = counts["rows"]
                position_rows.append({
                    "profile": profile, "position": position,
                    "players": len(counts["players"]), "opportunities": n,
                    "shoot": counts["SHOOT"], "pass": counts["PASS"], "hold": counts["HOLD"],
                    "shoot_rate_pct": f"{100.0 * counts['SHOOT'] / n:.4f}",
                    "shoot_delta_vs_epl_reference": counts["SHOOT"] - ref["SHOOT"],
                    "pass_delta_vs_epl_reference": counts["PASS"] - ref["PASS"],
                    "hold_delta_vs_epl_reference": counts["HOLD"] - ref["HOLD"],
                    "shoot_rate_delta_pp": f"{100.0 * (counts['SHOOT'] - ref['SHOOT']) / n:.4f}",
                })
        write_csv(output / "shot_player_epl_combo_profiles.csv",
                  list(summaries[0].keys()), summaries)
        write_csv(output / "shot_player_epl_combo_players.csv", list(player_rows[0].keys()), player_rows)
        write_csv(output / "shot_player_epl_combo_positions.csv", list(position_rows[0].keys()), position_rows)
        if not (output / "shot_player_epl_single_variable_effects.csv").is_file():
            raise ValueError("baseline Rust run did not create the single-variable effects report")
        print(f"[PASS] EPL_COMBINATIONS={len(PROFILES)}")
        print(f"[PASS] PLAYER_ROWS={len(player_rows)}")
        print(f"[PASS] POSITION_ROWS={len(position_rows)}")
        print(f"[INFO] EPL_REFERENCE_SHOT_BAR=0.855")
        print(f"[INFO] EPL_TARGET_SHOTS_PER_TEAM_PER_MATCH=12.505")
        print("[INFO] SYNTHETIC_SHOOT_RATE_IS_NOT_SHOTS_PER_TEAM_PER_MATCH")
        print("[INFO] MATCH_SIMULATION=NOT_RUN")
        print(f"[PASS] PROFILE_REPORT={output / 'shot_player_epl_combo_profiles.csv'}")
        print(f"[PASS] PLAYER_REPORT={output / 'shot_player_epl_combo_players.csv'}")
        print(f"[PASS] POSITION_REPORT={output / 'shot_player_epl_combo_positions.csv'}")
        print(f"[PASS] OAT_REPORT={output / 'shot_player_epl_single_variable_effects.csv'}")
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)
    return 0


def self_test() -> int:
    assert len(PROFILES) == 16
    assert len({name for name, _ in PROFILES}) == 16
    assert [mask for _, mask in PROFILES] == list(range(16))
    assert profile_parameters(0) == BASE
    assert profile_parameters(15)["shot_bar_base"] == 0.840
    assert profile_parameters(15)["box_relief"] == 0.260
    assert profile_parameters(15)["stretch_cost"] == 0.350
    assert profile_parameters(15)["first_time_cost"] == 0.600
    print("[PASS] EPL baseline plus complete 2^4 factorial matrix")
    print("[PASS] four variables are independently switchable")
    print("[INFO] MATCH_SIMULATION=NOT_RUN")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default="Log/shot_player_decision_inputs.jsonl")
    parser.add_argument("--manifest", default="tools/shot_decision_lab_rs/Cargo.toml")
    parser.add_argument("--output-dir", default="Log")
    parser.add_argument("--log", default="Log/shot_player_epl_combo_lab.txt")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    try:
        return run(args)
    except (OSError, ValueError, RuntimeError, json.JSONDecodeError) as exc:
        print(f"[FAIL] {exc}")
        return 2


if __name__ == "__main__":
    raise SystemExit(main())

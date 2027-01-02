#!/usr/bin/env python3
"""Bounded real-engine EPL shot-volume calibration using actual match outputs."""
from __future__ import annotations

import argparse
import json
import math
import shutil
import statistics
import subprocess
import sys
from pathlib import Path


SHOTS_TARGET = 25.01
GOALS_TARGET = 2.75
SHOTS_TOLERANCE = 1.25
GOALS_TOLERANCE = 0.30
SHOT_BAR_MIN = 0.500
SHOT_BAR_MAX = 1.200
SHOT_BAR_STEP = 0.005


def snap_bar(value: float) -> float:
    return round(round(value / SHOT_BAR_STEP) * SHOT_BAR_STEP, 3)


def within(value: float, target: float, tolerance: float) -> bool:
    return abs(value - target) <= tolerance


def confidence_interval(values: list[float]) -> tuple[float, float]:
    if not values:
        raise ValueError("empty sample")
    mean = statistics.mean(values)
    if len(values) < 2:
        return mean, mean
    half_width = 1.96 * statistics.stdev(values) / math.sqrt(len(values))
    return mean - half_width, mean + half_width


def choose_next_bar(current: float, shots_per_match: float, target: float,
                    lower: float, upper: float) -> tuple[float, float, float]:
    # Higher shot_bar_base raises the decision threshold and suppresses attempts.
    if shots_per_match > target:
        lower = max(lower, current)
    else:
        upper = min(upper, current)
    candidate = snap_bar((lower + upper) / 2.0)
    if candidate <= lower + 1e-9 or candidate >= upper - 1e-9:
        candidate = snap_bar(current + (SHOT_BAR_STEP if shots_per_match > target else -SHOT_BAR_STEP))
    candidate = min(SHOT_BAR_MAX, max(SHOT_BAR_MIN, candidate))
    return candidate, lower, upper


def load_and_measure(path: Path, expected_count: int) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("status") != "PASS":
        raise RuntimeError(f"engine result status is not PASS: {data}")
    if data.get("simulation_mode") != "REAL_OPEN_FOOTBALL_ENGINE_NO_MATCH_STUB":
        raise RuntimeError(f"not a real Open Football engine run: {data.get('simulation_mode')}")
    if data.get("fixture_count") != expected_count or data.get("successful_matches") != expected_count:
        raise RuntimeError(
            f"fixture count mismatch expected={expected_count} "
            f"actual={data.get('fixture_count')}/{data.get('successful_matches')}"
        )
    fixtures = data.get("fixtures")
    if not isinstance(fixtures, list) or len(fixtures) != expected_count:
        raise RuntimeError("fixture rows missing or incomplete")
    if any(int(row.get("player_count", 0)) < 22 for row in fixtures):
        raise RuntimeError("one or more fixtures do not contain at least 22 player-stat rows")
    shot_values = [float(row.get("shots_from_player_stats", -1)) for row in fixtures]
    goal_values = [float(row.get("goals", -1)) for row in fixtures]
    if any(value < 0 for value in shot_values + goal_values):
        raise RuntimeError("actual player-stat shots or scoreline goals are missing")
    total_shots = int(data.get("player_stat_shots", -1))
    total_goals = int(data.get("total_goals", -1))
    if sum(shot_values) != total_shots or sum(goal_values) != total_goals:
        raise RuntimeError("per-fixture actual stats do not reconcile to batch totals")
    if total_shots <= 0:
        raise RuntimeError("no actual shots recorded")
    return {
        "data": data,
        "shots": total_shots,
        "goals": total_goals,
        "shots_per_match": total_shots / expected_count,
        "goals_per_match": total_goals / expected_count,
        "shots_ci95": confidence_interval(shot_values),
        "goals_ci95": confidence_interval(goal_values),
        "fixture_shots": shot_values,
        "fixture_goals": goal_values,
    }


def run_iteration(args, iteration: int, fixture_count: int, shot_bar: float) -> dict:
    log_path = args.output_dir / f"iteration_{iteration:02d}_{fixture_count}matches_godot.log"
    result_path = args.output_dir / f"iteration_{iteration:02d}_{fixture_count}matches_results.json"
    run_log_path = args.output_dir / f"iteration_{iteration:02d}_{fixture_count}matches_engine.txt"
    result_res = "res://" + result_path.as_posix().removeprefix(args.project_dir.as_posix().rstrip("/") + "/")
    runlog_res = "res://" + run_log_path.as_posix().removeprefix(args.project_dir.as_posix().rstrip("/") + "/")
    command = [
        str(args.godot), "--headless", "--path", str(args.project_dir),
        "--script", "res://tools/run_outcome_simulation_10.gd", "--verbose", "--",
        "--fixture-count", str(fixture_count), "--fixture-offset", "0",
        "--shot-bar-base", f"{shot_bar:.3f}",
        "--output", result_res, "--run-log", runlog_res,
    ]
    print(f"[ITERATION {iteration}/{args.max_iterations}] START matches={fixture_count} shot_bar_base={shot_bar:.3f}", flush=True)
    with log_path.open("w", encoding="utf-8") as log:
        completed = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, check=False)
    if completed.returncode != 0:
        tail = log_path.read_text(encoding="utf-8", errors="replace")[-5000:]
        raise RuntimeError(
            f"Godot simulation failed iteration={iteration} exit_code={completed.returncode}\n{tail}"
        )
    if not result_path.is_file() or result_path.stat().st_size == 0:
        raise RuntimeError(f"Godot did not produce result JSON: {result_path}")
    measured = load_and_measure(result_path, fixture_count)
    print(
        f"[ITERATION {iteration}/{args.max_iterations}] RESULT "
        f"matches={fixture_count} shots={measured['shots']} "
        f"shots_per_match={measured['shots_per_match']:.3f} "
        f"goals={measured['goals']} goals_per_match={measured['goals_per_match']:.3f} "
        f"shot_bar_base={shot_bar:.3f}",
        flush=True,
    )
    return {
        "iteration": iteration,
        "fixture_count": fixture_count,
        "fixture_offset": 0,
        "shot_bar_base": shot_bar,
        "result_path": str(result_path),
        "godot_log_path": str(log_path),
        "engine_log_path": str(run_log_path),
        "total_shots": measured["shots"],
        "total_goals": measured["goals"],
        "shots_per_match": measured["shots_per_match"],
        "goals_per_match": measured["goals_per_match"],
        "shots_ci95": list(measured["shots_ci95"]),
        "goals_ci95": list(measured["goals_ci95"]),
        "data": measured["data"],
        "_fixture_shots": measured["fixture_shots"],
        "_fixture_goals": measured["fixture_goals"],
    }


def self_test() -> None:
    assert snap_bar(0.852) == 0.850
    assert snap_bar(0.853) == 0.855
    assert within(25.0, 25.01, 1.25)
    assert not within(22.0, 25.01, 1.25)
    next_bar, low, high = choose_next_bar(0.855, 30.0, 25.01, 0.5, 1.2)
    assert next_bar > 0.855 and low == 0.855 and high == 1.2
    next_bar, low, high = choose_next_bar(0.855, 20.0, 25.01, 0.5, 1.2)
    assert next_bar < 0.855 and low == 0.5 and high == 0.855
    assert confidence_interval([2.0, 2.0, 2.0])[0] == 2.0
    print("[PASS] AUTO_TUNE_SELF_TEST")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--godot", type=Path)
    parser.add_argument("--project-dir", type=Path, default=Path("."))
    parser.add_argument("--output-dir", type=Path, default=Path("Log/shot_outcome_auto_tune"))
    parser.add_argument("--initial-shot-bar", type=float, default=0.855)
    parser.add_argument("--max-iterations", type=int, default=5)
    parser.add_argument("--base-fixtures", type=int, default=30)
    parser.add_argument("--expanded-fixtures", type=int, default=50)
    parser.add_argument("--shots-target", type=float, default=SHOTS_TARGET)
    parser.add_argument("--goals-target", type=float, default=GOALS_TARGET)
    parser.add_argument("--shots-tolerance", type=float, default=SHOTS_TOLERANCE)
    parser.add_argument("--goals-tolerance", type=float, default=GOALS_TOLERANCE)
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    if args.godot is None:
        parser.error("--godot is required unless --self-test is used")
    if not 1 <= args.max_iterations <= 5:
        parser.error("--max-iterations must be between 1 and 5")
    if args.base_fixtures != 30 or args.expanded_fixtures != 50:
        parser.error("this calibration policy requires 30-match batches and 50-match expansion")
    args.project_dir = args.project_dir.resolve()
    args.godot = args.godot.resolve()
    args.output_dir = args.output_dir.resolve()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    if not args.godot.is_file():
        parser.error(f"Godot executable not found: {args.godot}")
    if not (args.project_dir / "project.godot").is_file():
        parser.error(f"Godot project not found: {args.project_dir}")

    current = snap_bar(args.initial_shot_bar)
    lower, upper = SHOT_BAR_MIN, SHOT_BAR_MAX
    history: list[dict] = []
    best: dict | None = None
    force_expanded = False
    previous: dict | None = None
    status = "MAX_ITERATIONS_REACHED"
    for iteration in range(1, args.max_iterations + 1):
        fixture_count = args.expanded_fixtures if force_expanded else args.base_fixtures
        force_expanded = False
        run = run_iteration(args, iteration, fixture_count, current)
        public_run = {key: value for key, value in run.items() if not key.startswith("_") and key != "data"}
        history.append(public_run)
        # Shot volume is the only tuned control. Rank candidates by shot error
        # first; prefer a 50-match estimate over a 30-match estimate on a tie,
        # and use goal error only as the final tie-breaker.
        score = (
            abs(run["shots_per_match"] - args.shots_target) / args.shots_tolerance,
            -fixture_count,
            abs(run["goals_per_match"] - args.goals_target) / args.goals_tolerance,
        )
        if best is None or score < best["_score"]:
            best = {**run, "_score": score}

        shots_ok = within(run["shots_per_match"], args.shots_target, args.shots_tolerance)
        goals_ok = within(run["goals_per_match"], args.goals_target, args.goals_tolerance)
        if shots_ok and goals_ok:
            if fixture_count == args.base_fixtures:
                shots_low, shots_high = run["shots_ci95"]
                goals_low, goals_high = run["goals_ci95"]
                shots_band = (args.shots_target - args.shots_tolerance, args.shots_target + args.shots_tolerance)
                goals_band = (args.goals_target - args.goals_tolerance, args.goals_target + args.goals_tolerance)
                ci_stable = (
                    shots_low >= shots_band[0] and shots_high <= shots_band[1]
                    and goals_low >= goals_band[0] and goals_high <= goals_band[1]
                )
                if not ci_stable:
                    print("[WARN] 30_MATCH_CONFIDENCE_INTERVAL_CROSSES_TARGET_BAND; expanding to 50 matches.", flush=True)
                    force_expanded = True
                    previous = run
                    continue
            status = "TARGET_TOLERANCE_REACHED"
            break

        if shots_ok and not goals_ok:
            # Shot volume is the only safe tuning dial in this loop. Do not
            # distort xG or shot execution to force a goal-rate match.
            if fixture_count == args.base_fixtures:
                print("[INFO] GOAL_RATE_UNCERTAIN_OR_MISALIGNED; expanding to 50 matches before diagnosing conversion.", flush=True)
                force_expanded = True
                previous = run
                continue
            status = "CONVERSION_GAP_REQUIRES_DIAGNOSIS"
            break

        if previous is not None:
            delta_bar = current - previous["shot_bar_base"]
            delta_shots = run["shots_per_match"] - previous["shots_per_match"]
            response_wrong_way = (
                (delta_bar > 0 and delta_shots > 1.5)
                or (delta_bar < 0 and delta_shots < -1.5)
            )
            if response_wrong_way and fixture_count == args.base_fixtures:
                print("[WARN] SHOT_RESPONSE_UNSTABLE; expanding next iteration to 50 matches at the same setting.", flush=True)
                force_expanded = True
                previous = run
                continue

        previous = run
        current, lower, upper = choose_next_bar(
            current, run["shots_per_match"], args.shots_target, lower, upper
        )
        if history and any(abs(current - float(row["shot_bar_base"])) < 0.002 for row in history):
            status = "SHOT_BAR_SEARCH_RESOLUTION_EXHAUSTED"
            break

    if best is None:
        raise RuntimeError("no successful simulation iteration was completed")

    selected = best
    # Preserve all iteration records while exposing one canonical final result/log
    # for the existing live-ledger, player-stat, and Rust Outcome Lab audits.
    shutil.copy2(selected["result_path"], args.project_dir / "Log/shot_outcome_simulation_30_results.json")
    shutil.copy2(selected["godot_log_path"], args.project_dir / "Log/shot_outcome_simulation_30_godot.log")
    summary = {
        "status": status,
        "max_iterations": args.max_iterations,
        "iterations_completed": len(history),
        "targets": {
            "shots_per_match": args.shots_target,
            "goals_per_match": args.goals_target,
            "shots_tolerance": args.shots_tolerance,
            "goals_tolerance": args.goals_tolerance,
        },
        "selected_iteration": selected["iteration"],
        "selected_fixture_count": selected["fixture_count"],
        "selected_shot_bar_base": selected["shot_bar_base"],
        "selected_shots_per_match": selected["shots_per_match"],
        "selected_goals_per_match": selected["goals_per_match"],
        "selected_total_shots": selected["total_shots"],
        "selected_total_goals": selected["total_goals"],
        "selected_shots_ci95": selected["shots_ci95"],
        "selected_goals_ci95": selected["goals_ci95"],
        "selection_score": list(selected["_score"]),
        "history": history,
        "safety_policy": {
            "actual_shots_source": "OpenFootball player_match_stats.shots_total",
            "actual_goals_source": "final fixture scorelines",
            "opportunity_counts_used_as_shots": False,
            "xg_or_shot_execution_formula_modified": False,
            "game_settings_persistently_modified": False,
            "shot_bar_bounds": [SHOT_BAR_MIN, SHOT_BAR_MAX],
            "shot_bar_step": SHOT_BAR_STEP,
        },
    }
    summary_path = args.output_dir / "auto_tune_summary.json"
    summary_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(
        f"[AUTO_TUNE] {status} iterations={len(history)} "
        f"selected_iteration={selected['iteration']} "
        f"shot_bar_base={selected['shot_bar_base']:.3f} "
        f"shots_per_match={selected['shots_per_match']:.3f} "
        f"goals_per_match={selected['goals_per_match']:.3f}",
        flush=True,
    )
    print(f"[AUTO_TUNE] SUMMARY={summary_path}", flush=True)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"[AUTO_TUNE] FAIL {type(exc).__name__}: {exc}", file=sys.stderr, flush=True)
        raise

#!/usr/bin/env python3
"""Offline FC_Sim shot-bar experiment tool (stdlib only).

Consumes HelperDiag schema-v1 JSONL snapshots and compares SHOT_BAR_BASE
values against the same captured opportunity inputs. It never starts a match.
This first version deliberately supports only shot_bar_base: appetite and
non-bar pass/hold context are held at their captured baseline values.
"""
from __future__ import annotations

import argparse
import csv
import json
import math
import statistics
import sys
from collections import Counter
from pathlib import Path

REFERENCE_BASE = 0.520
LONG_RANGE_FLOOR = 0.20
DEFAULT_BASE = 0.820
MIN_BASE = 0.500
MAX_BASE = 1.200
OUTCOMES = {1: "SHOOT", 2: "PASS", 3: "HOLD"}
TARGET_SIZE_WEIGHT = 0.33
CORRIDOR_FLOOR_SPAN = 176.0
CORRIDOR_FLOOR_FAR = 0.15
CORRIDOR_FLOOR_NEAR = 0.85
THROUGH_ON_GOAL_LIFT = 0.45
STRETCH_COST = 0.45
FIRST_TIME_COST = 0.80
CLOSE_RANGE_RELIEF = 0.45
POINT_BLANK_SPAN = 100.0
BOX_RELIEF = 0.22
LONG_RANGE_RELIEF = 0.14
DESIRE_NEAR = 0.08
DESIRE_FAR = 0.70


def number(row: dict, key: str) -> float:
    value = row.get(key)
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError(f"missing or invalid numeric field: {key}")
    return float(value)


def validate_base(value: float) -> float:
    if not math.isfinite(value) or not MIN_BASE <= value <= MAX_BASE:
        raise ValueError(f"shot_bar_base must be between {MIN_BASE:.3f} and {MAX_BASE:.3f}")
    return value


def threshold_for(row: dict, shot_bar_base: float) -> float:
    shape = number(row, "bar_shape")
    population = number(row, "bar_population")
    level = validate_base(shot_bar_base) / REFERENCE_BASE
    return max(shape * level * population, LONG_RANGE_FLOOR * level * population)


def evaluate(row: dict, shot_bar_base: float) -> dict:
    if row.get("schema_version") != 1:
        raise ValueError("only schema_version=1 is supported")
    baseline_code = row.get("outcome_code")
    if baseline_code not in OUTCOMES:
        raise ValueError(f"invalid outcome_code: {baseline_code!r}")
    appetite = number(row, "final_appetite")
    # Reject mixed-tick aggregates: components must reconstruct the terminal
    # threshold recorded for this exact opportunity before counterfactual use.
    if "bar_level" in row and "final_threshold" in row:
        baseline_level = number(row, "bar_level")
        baseline_population = number(row, "bar_population")
        baseline_shape = number(row, "bar_shape")
        reconstructed = max(
            baseline_shape * baseline_level * baseline_population,
            LONG_RANGE_FLOOR * baseline_level * baseline_population,
        )
        terminal = number(row, "final_threshold")
        if abs(reconstructed - terminal) > 0.00015:
            raise ValueError(
                "record is not replay-safe: captured bar components do not "
                "reconstruct final_threshold (components may be from another tick)"
            )
    threshold = threshold_for(row, shot_bar_base)

    # The shot-bar change only changes the appetite-vs-bar comparison.
    # If it does not approve a shot, preserve the recorded non-shot branch:
    # PASS may have come from a better-placed outlet or the release gate.
    if appetite >= threshold:
        outcome = "SHOOT"
    else:
        outcome = OUTCOMES[baseline_code] if baseline_code in (2, 3) else "HOLD"

    return {
        "opportunity_key": row.get("opportunity_key", ""),
        "player_id": row.get("player_id", ""),
        "caller": row.get("caller", ""),
        "distance": number(row, "distance"),
        "baseline_outcome": OUTCOMES[baseline_code],
        "baseline_outcome": baseline_outcome,
        "outcome": outcome,
        "flipped": outcome != baseline_outcome,
        "appetite": appetite,
        "threshold": threshold,
        "gap": appetite - threshold,
        "flipped": outcome != OUTCOMES[baseline_code],
    }


def clamp(value: float, low: float, high: float) -> float:
    return max(low, min(high, value))


def evaluate_v2(row: dict, shot_bar_base: float, settle_ms: int) -> dict:
    """Rebuild the reached-roll appetite and bar from captured primitive inputs.

    Inputs are the decision's already-computed sight/skill context plus the
    raw situational clocks and poise inputs. Earlier hard/sight gates and
    pass-outlet discovery remain outside this calculator.
    """
    if row.get("schema_version") != 2:
        raise ValueError("expected schema_version=2 decision inputs")
    baseline_outcome = row.get("baseline_outcome")
    if baseline_outcome not in ("SHOOT", "PASS", "HOLD"):
        raise ValueError("schema-v2 record requires baseline_outcome=SHOOT/PASS/HOLD")
    for key in ("opponent_recently_conceded", "own_recently_conceded",
                "better_placed", "release_eligible"):
        if key not in row or not isinstance(row[key], bool):
            raise ValueError(f"schema-v2 record requires boolean field: {key}")

    def n(key: str) -> float:
        return number(row, key)

    distance = n("distance")
    angle_clarity = clamp(n("angle_clarity"), 0.0, 1.0)
    angle_quality = clamp(n("angle_quality"), 0.0, 1.0)
    corridor_clarity = clamp(n("corridor_clarity"), 0.0, 1.0)
    reach = clamp(n("reach"), 0.0, 1.0)
    stretched = clamp(n("stretched"), 0.0, 1.0)
    physical_balance = clamp(n("physical_balance"), 0.0, 1.0)
    first_time = clamp(n("first_time"), 0.0, 1.0)
    cover = clamp(n("sight_cover"), 0.0, 1.0)
    pressure = clamp(n("pressure"), 0.0, 1.0)
    selection = n("selection")
    boldness = n("boldness")
    risk = clamp(n("risk"), 0.0, 1.0)
    striking_range = max(n("striking_range"), 1.0)
    shots_so_far = max(0, int(n("shots_so_far")))
    spread = clamp(n("spread"), 0.0, 1.0)
    population = n("bar_population")
    if population <= 0.0:
        raise ValueError("bar_population must be greater than zero")

    poise = clamp(
        (1.0 - stretched * STRETCH_COST)
        * (0.80 + physical_balance * 0.20)
        * (1.0 - first_time * FIRST_TIME_COST),
        0.0, 1.0,
    )
    near = 1.0 - clamp(distance / CORRIDOR_FLOOR_SPAN, 0.0, 1.0)
    corridor_floor = CORRIDOR_FLOOR_FAR + (CORRIDOR_FLOOR_NEAR - CORRIDOR_FLOOR_FAR) * near
    corridor = corridor_floor + (1.0 - corridor_floor) * corridor_clarity
    urge = clamp(
        angle_clarity ** TARGET_SIZE_WEIGHT
        * angle_quality ** 0.45
        * corridor
        * reach
        * poise
        * (1.0 + (1.0 - cover) * THROUGH_ON_GOAL_LIFT)
        * (1.0 + pressure * 0.30),
        0.0, 1.0,
    )
    discernment = clamp(1.0 + (selection - 0.5) * 0.9, 0.55, 1.45)
    desire_speculative = clamp(distance / striking_range, 0.0, 1.0)
    desire = clamp(
        1.0 + (risk - 0.5) * (DESIRE_NEAR + (DESIRE_FAR - DESIRE_NEAR) * desire_speculative),
        0.55, 1.45,
    )
    situational = (0.85 if row.get("opponent_recently_conceded", False) else 1.0)
    situational *= (0.78 if row.get("own_recently_conceded", False) else 1.0)
    match_time_ms = max(0, int(n("match_time_ms")))
    if settle_ms > 0 and match_time_ms < settle_ms:
        progress = match_time_ms / settle_ms
        situational *= 0.55 + 0.45 * progress
    shot_history = clamp(1.0 - (shots_so_far - 14) * 0.04, 0.35, 1.0) if shots_so_far > 14 else 1.0
    appetite = urge ** discernment * boldness * situational * desire * shot_history

    speculative = clamp((distance - 88.0) / 212.0, 0.0, 1.0)
    box_relief = BOX_RELIEF if distance <= 184.0 else 0.0
    speculative_ease = max(speculative * LONG_RANGE_RELIEF, box_relief)
    close_ease = clamp(1.0 - distance / POINT_BLANK_SPAN, 0.0, 1.0) * CLOSE_RANGE_RELIEF
    better_placed = bool(row.get("better_placed", False))
    range_ease = 0.0 if better_placed else max(speculative_ease, close_ease)
    bar_shape = REFERENCE_BASE + spread * 0.24 - range_ease
    bar_level = validate_base(shot_bar_base) / REFERENCE_BASE
    threshold = max(bar_shape * bar_level * population,
                    LONG_RANGE_FLOOR * bar_level * population)
    if appetite >= threshold:
        outcome = "SHOOT"
    elif better_placed or bool(row.get("release_eligible", False)):
        outcome = "PASS"
    else:
        outcome = "HOLD"
    return {
        "opportunity_key": row.get("opportunity_key", ""),
        "player_id": row.get("player_id", ""),
        "distance": distance,
        "baseline_outcome": baseline_outcome,
        "outcome": outcome,
        "flipped": outcome != baseline_outcome,
        "appetite": appetite,
        "threshold": threshold,
        "gap": appetite - threshold,
        "urge": urge,
        "poise": poise,
        "discernment": discernment,
        "desire": desire,
        "situational": situational,
        "shot_history": shot_history,
        "bar_shape": bar_shape,
        "bar_population": population,
        "shot_bar_base": shot_bar_base,
        "shot_settle_ms": settle_ms,
    }


def read_jsonl(path: Path) -> list[dict]:
    rows = []
    with path.open("r", encoding="utf-8-sig") as stream:
        for line_no, line in enumerate(stream, 1):
            if not line.strip():
                continue
            try:
                row = json.loads(line)
                if not isinstance(row, dict):
                    raise ValueError("record is not an object")
                rows.append(row)
            except (json.JSONDecodeError, ValueError) as exc:
                raise ValueError(f"{path}:{line_no}: {exc}") from exc
    if not rows:
        raise ValueError("input JSONL contains no opportunity records")
    return rows


def summarize(results: list[dict], base: float) -> dict:
    counts = Counter(r["outcome"] for r in results)
    flips = Counter(
        f'{r["baseline_outcome"]}->{r["outcome"]}'
        for r in results if r["flipped"]
    )
    gaps = [r["gap"] for r in results]
    return {
        "shot_bar_base": base,
        "opportunities": len(results),
        "shoot": counts["SHOOT"],
        "pass": counts["PASS"],
        "hold": counts["HOLD"],
        "shoot_rate_pct": 100.0 * counts["SHOOT"] / len(results),
        "flips": sum(flips.values()),
        "flip_detail": ";".join(f"{k}:{v}" for k, v in sorted(flips.items())),
        "mean_gap": statistics.fmean(gaps),
    }


def run_batch(args: argparse.Namespace) -> int:
    rows = read_jsonl(Path(args.input))
    bases = [validate_base(float(v)) for v in args.bars.split(",") if v.strip()]
    settles = [int(v) for v in args.settles.split(",") if v.strip()]
    if not bases or not settles:
        raise ValueError("provide candidate values via --bars and --settles")
    if any(v < 0 or v > 1_800_000 for v in settles):
        raise ValueError("shot_settle_ms candidates must be between 0 and 1800000")
    schema_versions = {row.get("schema_version") for row in rows}
    if len(schema_versions) != 1 or next(iter(schema_versions)) not in (1, 2):
        raise ValueError("input must contain one consistent schema version (1 or 2)")
    schema_version = next(iter(schema_versions))
    if schema_version == 1 and settles != [900000]:
        raise ValueError("schema-v1 snapshots cannot replay shot_settle_ms; use schema-v2 inputs")
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)

    with output.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=[
            "shot_bar_base", "opportunities", "shoot", "pass", "hold",
            "shot_settle_ms", "shoot_rate_pct", "flips", "flip_detail", "mean_gap",
        ])
        writer.writeheader()
        for base in bases:
            for settle in settles:
                results = ([evaluate_v2(row, base, settle) for row in rows]
                           if schema_version == 2 else [evaluate(row, base) for row in rows])
                summary = summarize(results, base)
                summary["shot_settle_ms"] = settle
                writer.writerow(summary)
                print(
                    f'BASE={base:.3f} SETTLE_MS={settle} CASES={summary["opportunities"]} '
                    f'SHOOT={summary["shoot"]} PASS={summary["pass"]} '
                    f'HOLD={summary["hold"]} FLIPS={summary["flips"]} '
                    f'SHOOT_RATE={summary["shoot_rate_pct"]:.2f}%'
                )
    print(f"[PASS] REPORT={output}")
    return 0


def run_interactive(_: argparse.Namespace) -> int:
    print("FC_Sim Shot Decision Lab — single opportunity")
    print("Enter captured intermediate values. This mode evaluates shot_bar_base only.")
    appetite = float(input("Final appetite (0..): ").strip())
    shape = float(input("bar_shape: ").strip())
    population = float(input("bar_population: ").strip())
    baseline = input("Recorded outcome [SHOOT/PASS/HOLD]: ").strip().upper()
    if baseline not in OUTCOMES.values():
        raise ValueError("outcome must be SHOOT, PASS, or HOLD")
    row = {
        "schema_version": 1,
        "final_appetite": appetite,
        "bar_shape": shape,
        "bar_population": population,
        "bar_level": DEFAULT_BASE / REFERENCE_BASE,
        "final_threshold": max(shape * DEFAULT_BASE / REFERENCE_BASE * population,
                               LONG_RANGE_FLOOR * DEFAULT_BASE / REFERENCE_BASE * population),
        "outcome_code": {v: k for k, v in OUTCOMES.items()}[baseline],
        "distance": 0.0,
    }
    raw = input(f"Candidate shot_bar_base [{DEFAULT_BASE:.3f}]: ").strip()
    base = validate_base(float(raw) if raw else DEFAULT_BASE)
    result = evaluate(row, base)
    print(f'THRESHOLD={result["threshold"]:.6f}')
    print(f'GAP={result["gap"]:+.6f}')
    print(f'RESULT={result["outcome"]}')
    print(f'CHANGED={"YES" if result["flipped"] else "NO"}')
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--input", help="schema-v1 snapshot or schema-v2 raw-input JSONL")
    mode.add_argument("--interactive", action="store_true", help="calculate one manually entered case")
    mode.add_argument("--self-test", action="store_true", help="run built-in calculation checks")
    parser.add_argument("--bars", default="0.760,0.820,0.900",
                        help="comma-separated candidate shot_bar_base values")
    parser.add_argument("--settles", default="900000",
                        help="comma-separated shot_settle_ms candidates (schema-v2 only)")
    parser.add_argument("--output", default="Log/shot_decision_compare.csv",
                        help="CSV report path")
    args = parser.parse_args()
    try:
        if args.self_test:
            row = {
                "schema_version": 1, "final_appetite": 0.78,
                "bar_shape": 0.52, "bar_population": 1.0,
                "bar_level": DEFAULT_BASE / REFERENCE_BASE,
                "final_threshold": 0.82,
                "outcome_code": 3, "distance": 80.0,
            }
            baseline = evaluate(row, DEFAULT_BASE)
            assert baseline["outcome"] == "HOLD"
            lower = evaluate(row, 0.760)
            assert lower["outcome"] == "SHOOT" and lower["flipped"]
            higher = evaluate(row, 0.900)
            assert higher["outcome"] == "HOLD"
            try:
                validate_base(1.21)
                raise AssertionError("out-of-range base was accepted")
            except ValueError:
                pass
            # Schema-v2 formula check: low poise / early-settle context.
            raw = {
                "schema_version": 2, "baseline_outcome": "HOLD", "distance": 120.0,
                "angle_clarity": 0.8, "angle_quality": 0.8,
                "corridor_clarity": 0.7, "reach": 1.0,
                "stretched": 0.0, "physical_balance": 1.0,
                "first_time": 0.0, "sight_cover": 0.0,
                "pressure": 0.0, "selection": 0.5,
                "boldness": 1.0, "risk": 0.5,
                "striking_range": 240.0, "shots_so_far": 0,
                "spread": 0.5, "bar_population": 1.0,
                "match_time_ms": 0, "better_placed": False,
                "release_eligible": False,
                "opponent_recently_conceded": False,
                "own_recently_conceded": False,
            }
            early = evaluate_v2(raw, DEFAULT_BASE, 900000)
            settled = evaluate_v2(raw, DEFAULT_BASE, 0)
            assert early["appetite"] < settled["appetite"]
            assert early["outcome"] in OUTCOMES.values()
            assert early["baseline_outcome"] == "HOLD"
            assert early["flipped"] == (early["outcome"] != "HOLD")
            print("[PASS] schema-v1 bar replay, schema-v2 appetite/settle calculation, bounds")
            return 0
        return run_interactive(args) if args.interactive else run_batch(args)
    except (OSError, ValueError, TypeError) as exc:
        print(f"[FAIL] {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())

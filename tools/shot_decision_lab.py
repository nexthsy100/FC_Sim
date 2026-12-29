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
        "outcome": outcome,
        "appetite": appetite,
        "threshold": threshold,
        "gap": appetite - threshold,
        "flipped": outcome != OUTCOMES[baseline_code],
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
    if not bases:
        raise ValueError("provide at least one candidate via --bars")
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)

    with output.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=[
            "shot_bar_base", "opportunities", "shoot", "pass", "hold",
            "shoot_rate_pct", "flips", "flip_detail", "mean_gap",
        ])
        writer.writeheader()
        for base in bases:
            results = [evaluate(row, base) for row in rows]
            summary = summarize(results, base)
            writer.writerow(summary)
            print(
                f'BASE={base:.3f} CASES={summary["opportunities"]} '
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
    mode.add_argument("--input", help="schema-v1 opportunity JSONL")
    mode.add_argument("--interactive", action="store_true", help="calculate one manually entered case")
    mode.add_argument("--self-test", action="store_true", help="run built-in calculation checks")
    parser.add_argument("--bars", default="0.760,0.820,0.900",
                        help="comma-separated candidate shot_bar_base values")
    parser.add_argument("--output", default="Log/shot_decision_compare.csv",
                        help="CSV report path")
    args = parser.parse_args()
    try:
        if args.self_test:
            row = {
                "schema_version": 1, "final_appetite": 0.50,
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
            print("[PASS] shot-bar formula, outcome flip, bounds")
            return 0
        return run_interactive(args) if args.interactive else run_batch(args)
    except (OSError, ValueError, TypeError) as exc:
        print(f"[FAIL] {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())

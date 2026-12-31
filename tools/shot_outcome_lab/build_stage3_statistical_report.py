#!/usr/bin/env python3
"""Build a no-imputation Stage 3 statistical report from one real-match run."""
from __future__ import annotations
import argparse, json, math
from collections import Counter
from pathlib import Path
from typing import Any

def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]

def wilson(successes: int, total: int, z: float = 1.96) -> tuple[float, float] | None:
    if total <= 0:
        return None
    p = successes / total
    den = 1.0 + z * z / total
    centre = (p + z * z / (2.0 * total)) / den
    margin = z * math.sqrt((p * (1.0 - p) + z * z / (4.0 * total)) / total) / den
    return max(0.0, centre - margin), min(1.0, centre + margin)

def pct(value: int, total: int) -> str:
    return f"{100.0 * value / total:.1f}%" if total else "n/a"

def interval(label: str, successes: int, total: int) -> str:
    ci = wilson(successes, total)
    if ci is None:
        return f"- {label}: n/a (n=0)"
    return f"- {label}: {successes}/{total} ({pct(successes, total)}), 95% Wilson CI {100*ci[0]:.1f}–{100*ci[1]:.1f}%"

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", type=Path, required=True)
    parser.add_argument("--ledger", type=Path, required=True)
    parser.add_argument("--inputs", type=Path, required=True)
    parser.add_argument("--calculations", type=Path, required=True)
    parser.add_argument("--reproducibility", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    results = json.loads(args.results.read_text(encoding="utf-8"))
    ledger = json.loads(args.ledger.read_text(encoding="utf-8"))
    inputs = read_jsonl(args.inputs)
    calculations = read_jsonl(args.calculations)
    shots = ledger.get("shots", [])
    total = len(shots)
    fixture_count = results.get("fixture_count")
    successful_matches = results.get("successful_matches")
    if (
        results.get("status") != "PASS"
        or not isinstance(fixture_count, int)
        or fixture_count <= 0
        or successful_matches != fixture_count
    ):
        raise SystemExit(
            "Expected a PASS result bundle with all aggregated real-engine fixtures successful "
            f"(fixture_count={fixture_count!r}, successful_matches={successful_matches!r})"
        )
    if total != ledger.get("shot_count") or len(inputs) != total or len(calculations) != total:
        raise SystemExit("Shot/ledger/input/calculation row counts do not reconcile")
    outcomes = Counter(shot.get("actual_result", "MISSING") for shot in shots)
    calc_status = Counter(row.get("status", "MISSING") for row in calculations)
    category_checks = [
        row.get("save_physics_category_match")
        for row in calculations
        if row.get("status") == "CALCULATED" and row.get("save_physics_category_match") is not None
    ]
    category_matches = sum(value is True for value in category_checks)
    category_mismatches = sum(value is False for value in category_checks)
    if category_mismatches:
        raise SystemExit(
            f"SaveModel category comparison mismatches: {category_mismatches}/{len(category_checks)}"
        )
    body_replay = Counter(row.get("keeper_body_replay", {}).get("status", "MISSING") for row in calculations)
    save_paths = Counter(shot.get("save_path") or "NO_SAVE_PATH" for shot in shots if shot.get("actual_result") == "SAVE")
    ready_save = sum(bool(row.get("readiness", {}).get("ready_for_save_model_audit")) for row in inputs)
    ready_handling = sum(bool(row.get("readiness", {}).get("ready_for_handling_audit")) for row in inputs)
    gk_present = sum(bool(row.get("goalkeeper_id")) for row in inputs)
    unresolved = [s for s in shots if s.get("actual_result") == "UNRESOLVED"]
    if unresolved:
        sample = [
            (shot.get("fixture_id"), shot.get("shot_id"), shot.get("terminal_state"), shot.get("unresolved_reason"))
            for shot in unresolved[:10]
        ]
        raise SystemExit(f"Stage 3 cannot pass with unresolved shot outcomes ({len(unresolved)}): {sample}")
    unclassified_terminal = [
        shot for shot in shots
        if str(shot.get("actual_result", "")).endswith("_UNCLASSIFIED")
    ]
    if unclassified_terminal:
        sample = [(shot.get("fixture_id"), shot.get("shot_id"), shot.get("actual_result")) for shot in unclassified_terminal[:10]]
        raise SystemExit(f"Explicit terminal outcomes remain unclassified: {sample}")
    goal_events = ledger.get("goal_events", [])
    own_goal_count = sum(event.get("event") == "OWN_GOAL" for event in goal_events)
    # Reconstruct scorelines from explicit scorer identity and native roster team IDs.
    # goal_side is a goal-mouth label, not a reliable scoring-team identifier.
    goal_events_by_fixture: dict[str, list[dict[str, Any]]] = {}
    for event in goal_events:
        goal_events_by_fixture.setdefault(str(event.get("fixture_id") or "UNKNOWN_FIXTURE"), []).append(event)
    scoreline_mismatches = []
    scoreline_resolution_errors = []
    known_fixture_ids = set()
    for fixture in results.get("fixtures", []):
        fixture_id = str(fixture.get("fixture_id") or "")
        known_fixture_ids.add(fixture_id)
        rows = fixture.get("player_stat_rows_with_shot_or_goal_or_save", fixture.get("player_stat_rows", []))
        player_team_ids: dict[str, str] = {}
        conflicting_ids: set[str] = set()
        for row in rows:
            if not isinstance(row, dict) or row.get("native_id") is None:
                continue
            player_id, team_id = str(row["native_id"]), str(row.get("team_id", ""))
            if player_id in player_team_ids and player_team_ids[player_id] != team_id:
                conflicting_ids.add(player_id)
            else:
                player_team_ids[player_id] = team_id
        home_id, away_id = str(fixture.get("home_team_id", "")), str(fixture.get("away_team_id", ""))
        if not home_id or not away_id or home_id == away_id:
            scoreline_resolution_errors.append((fixture_id, "MISSING_OR_INVALID_HOME_AWAY_TEAM_ID"))
            continue
        score = {"home_score": 0, "away_score": 0}
        for event in goal_events_by_fixture.get(fixture_id, []):
            scorer_id = str(event.get("scorer_id", ""))
            scorer_team = player_team_ids.get(scorer_id)
            if not scorer_id or scorer_id == "0" or scorer_id in conflicting_ids or scorer_team not in {home_id, away_id}:
                scoreline_resolution_errors.append((fixture_id, "UNRESOLVED_SCORER_TEAM", scorer_id))
                continue
            if event.get("event") == "OWN_GOAL":
                scorer_team = away_id if scorer_team == home_id else home_id
            elif event.get("event") != "GOAL":
                scoreline_resolution_errors.append((fixture_id, "UNSUPPORTED_GOAL_EVENT", event.get("event")))
                continue
            score["home_score" if scorer_team == home_id else "away_score"] += 1
        expected = (int(fixture.get("home_score", 0)), int(fixture.get("away_score", 0)))
        actual = (score["home_score"], score["away_score"])
        if expected != actual:
            scoreline_mismatches.append((fixture_id, expected, actual))
    for fixture_id in goal_events_by_fixture:
        if fixture_id not in known_fixture_ids:
            scoreline_resolution_errors.append((fixture_id, "GOAL_EVENT_FIXTURE_NOT_IN_RESULTS"))
    if scoreline_resolution_errors:
        raise SystemExit(f"Goal-event scoreline resolution errors: {scoreline_resolution_errors[:10]}")
    if scoreline_mismatches:
        raise SystemExit(f"Goal events do not reconcile with fixture scorelines: {scoreline_mismatches[:10]}")
    if len(goal_events) != int(results.get("total_goals", 0)):
        raise SystemExit(f"Goal event count {len(goal_events)} does not match match total {results.get('total_goals')}")
    lines = [
        "# Shot Outcome Stage 3 — Live Statistical Report", "",
        "## Run integrity",
        f"- Simulation mode: {results.get('simulation_mode')}",
        f"- Fixtures: {successful_matches}/{fixture_count}",
        f"- Actual shot events: {total}",
        f"- Ledger/input/calculation rows: {ledger.get('shot_count')}/{len(inputs)}/{len(calculations)}",
        f"- Player-stat shots: {results.get('player_stat_shots')}",
        f"- Player-stat saves: {results.get('player_stat_saves')}",
        f"- Player-stat shots faced: {results.get('player_stat_shots_faced')}",
        f"- Player-stat blocks: {results.get('player_stat_blocks')}",
        f"- Open Football goal events: {len(goal_events)} (own goals: {own_goal_count})",
        f"- Goal-event scoreline reconciliation: PASS ({len(results.get('fixtures', []))} fixtures)", "",
        "## SaveModel category comparison", "",
        f"- Comparable SaveModel rows: {len(category_checks)}",
        f"- Category matches: {category_matches}",
        f"- Category mismatches: {category_mismatches}", "",
        "## Observed terminal outcomes", "",
        "| Outcome | Count | Share of logged shots |", "|---|---:|---:|",
    ]
    for name, count in sorted(outcomes.items()):
        lines.append(f"| {name} | {count} | {pct(count, total)} |")
    lines += ["", "## Calculation coverage", "", "| Status | Count | Share |", "|---|---:|---:|"]
    for name, count in sorted(calc_status.items()):
        lines.append(f"| {name} | {count} | {pct(count, len(calculations))} |")
    lines += [
        "", f"- SaveModel-ready inputs: {ready_save}/{total} ({pct(ready_save, total)})",
        f"- Handling-ready inputs: {ready_handling}/{total} ({pct(ready_handling, total)})",
        f"- Goalkeeper identity present: {gk_present}/{total} ({pct(gk_present, total)})",
        "", "## Save-path separation", "", "| Observed save path | Count |", "|---|---:|",
    ]
    for name, count in sorted(save_paths.items()):
        lines.append(f"| {name} | {count} |")
    lines += ["", "KeeperBody replay is reported independently and is never pooled into SaveModel samples:",
              "", "| KeeperBody replay status | Count |", "|---|---:|"]
    for name, count in sorted(body_replay.items()):
        lines.append(f"| {name} | {count} |")
    lines += [
        "", "## Outcome-rate uncertainty", "",
        "Wilson 95% intervals describe sampling uncertainty for this aggregated fixture run; they are not league-calibration claims.", "",
        interval("Shot-ledger goal rate (own goals excluded)", outcomes.get("GOAL", 0), total),
        interval("Save rate", outcomes.get("SAVE", 0), total),
        interval("Block rate", outcomes.get("BLOCK", 0), total),
        "", "## Remaining unresolved records", "",
    ]
    if unresolved:
        lines += ["| Fixture | Shot ID | Observed events |", "|---|---|---|"]
        for shot in unresolved:
            lines.append(f"| {shot.get('fixture_id')} | {shot.get('shot_id')} | {', '.join(shot.get('observed_events', []))} |")
    else:
        lines.append("No unresolved rows remain in this run.")
    lines += [
        "", "## Data policy and interpretation", "",
        "- Missing values remain null; no statistical or physics inputs are imputed.",
        "- DEFENCE_CLAIM, ATTACK_CLAIM, SHOT_STOPPED, and SHOT_TIMEOUT are explicit terminal states, not relabelled as saves, blocks, or misses.",
        "- OBSERVED_ONLY means an observed result exists but a SaveModel calculation was not eligible; it is not a failed calculation.",
        "- SaveModel and KeeperBody are independent physical paths and must be evaluated separately.",
        f"- Confidence intervals are descriptive only; {fixture_count} fixtures and the resulting shot sample do not establish league equivalence.", "",
    ]
    if args.reproducibility and args.reproducibility.exists():
        lines += ["## Fixed-input reproducibility", "", args.reproducibility.read_text(encoding="utf-8").strip(), ""]
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n".join(lines), encoding="utf-8")
    print(f"[PASS] STAGE3_STATISTICAL_REPORT {args.output}")
    print(f"[INFO] SHOTS={total} CALCULATED={calc_status.get('CALCULATED', 0)} OBSERVED_ONLY={calc_status.get('OBSERVED_ONLY', 0)} UNRESOLVED={len(unresolved)}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

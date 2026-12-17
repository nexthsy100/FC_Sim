#!/usr/bin/env python3
"""Audit age-adjusted positional-average attributes in the K League master CSV.

Run from the repository root:
    python tools/audit_kleague_age_adjustments.py
"""
from __future__ import annotations

import csv
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "k_league_2027"
MASTER = DATA / "fm27_korea_league_players.csv"
ESTIMATED = DATA / "fm27_korea_league_estimated_players.csv"
AUDIT = DATA / "fm27_korea_league_age_adjustment_audit.csv"
GROUP_PREFIXES = ("technical_", "mental_", "physical_", "goalkeeping_")


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as handle:
        return [{key: (value or "").strip() for key, value in row.items()} for row in csv.DictReader(handle)]


def fail(message: str) -> None:
    print(f"[FAIL] {message}")
    raise SystemExit(1)


def main() -> None:
    for path in (MASTER, ESTIMATED, AUDIT):
        if not path.is_file():
            fail(f"필수 파일 누락: {path.relative_to(ROOT)}")

    master = read_csv(MASTER)
    estimated = read_csv(ESTIMATED)
    changes = read_csv(AUDIT)
    estimated_keys = {(row["club_id"], row["name"]) for row in estimated}
    target_rows = [
        row for row in master
        if row.get("verification_status") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES"
    ]
    target_keys = {(row["club_id"], row["name"]) for row in target_rows}

    if len(master) != 666:
        fail(f"마스터 선수 수가 예상과 다름: {len(master)} (expected 666)")
    if len(estimated) != 344 or len(target_rows) != 344:
        fail(f"평균 능력치 대상 수 불일치: list={len(estimated)}, master={len(target_rows)}")
    if target_keys != estimated_keys:
        fail("별도 평균 능력치 선수 목록과 마스터 CSV 대상이 일치하지 않음")

    changed = 0
    delta_counts: Counter[int] = Counter()
    seen: set[tuple[str, str, str]] = set()
    by_player: set[tuple[str, str]] = set()
    master_by_key = {(row["club_id"], row["name"]): row for row in target_rows}

    for line_no, change in enumerate(changes, start=2):
        player_key = (change["club_id"], change["name"])
        player = master_by_key.get(player_key)
        if player is None:
            fail(f"조정 기록에 비대상 선수 포함: {change['name']} (audit line {line_no})")
        attribute = change["attribute"]
        if not attribute.startswith(GROUP_PREFIXES):
            fail(f"허용되지 않은 능력치 필드: {attribute}")
        key = (*player_key, attribute)
        if key in seen:
            fail(f"중복 조정 기록: {key}")
        seen.add(key)
        try:
            original = int(change["original_value"])
            delta = int(change["delta"])
            adjusted = int(change["adjusted_value"])
            current = int(player[attribute])
        except (KeyError, ValueError):
            fail(f"숫자 필드 오류: audit line {line_no}")
        if original + delta != adjusted or adjusted != current:
            fail(f"조정 내역과 마스터 값 불일치: {change['name']} {attribute}")
        if not 1 <= adjusted <= 99:
            fail(f"FM 능력치 범위 초과: {change['name']} {attribute}={adjusted}")
        if delta == 0:
            fail(f"변경 없는 항목이 조정 로그에 기록됨: {change['name']} {attribute}")
        changed += 1
        delta_counts[delta] += 1
        by_player.add(player_key)

    # Each estimated player must retain all expected attributes for their position group.
    missing = []
    for player in target_rows:
        expected = [key for key in player if key.startswith(GROUP_PREFIXES)]
        expected = [key for key in expected if not (key.startswith("goalkeeping_") and "GK" not in player["positions"].split("|"))]
        for attribute in expected:
            if not player.get(attribute):
                missing.append((player["name"], attribute))
    if missing:
        fail(f"평균 능력치 대상의 필수 값 누락 {len(missing)}칸: {missing[:8]}")

    if changed != len(changes):
        fail("조정 기록 행 수 검증 실패")
    print("[PASS] age-adjusted K League attribute audit")
    print(f"  master players: {len(master)}")
    print(f"  average-estimated players: {len(target_rows)}")
    print(f"  players with at least one change: {len(by_player)}")
    print(f"  changed attribute cells: {changed}")
    print(f"  delta distribution: {dict(sorted(delta_counts.items()))}")
    print("  CA/PA untouched: adjustment audit contains only technical/mental/physical/goalkeeping fields")


if __name__ == "__main__":
    main()

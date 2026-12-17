#!/usr/bin/env python3
"""Read-only integrity audit for the 2027 K League master and runtime databases.

Run from the repository root:
    python tools/audit_fm27_runtime_database.py

Missing source metadata is reported as a warning rather than silently fabricated.
Structural inconsistencies fail the audit with exit code 1.
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from urllib.parse import parse_qs, urlparse
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
DATA_DIR = ROOT / "data" / "k_league_2027"
PLAYER_CSV = DATA_DIR / "fm27_korea_league_players.csv"
LEAGUE_CSV = DATA_DIR / "fm27_korea_league_club_leagues.csv"
REGISTRY_JSON = DATA_DIR / "fm27_korea_league_team_registry.json"
STAGING_JSON = DATA_DIR / "fm27_korea_league_squad_staging.json"
RUNTIME_TEAMS_JSON = DATA_DIR / "runtime_teams.json"
RUNTIME_PLAYERS_JSON = DATA_DIR / "runtime_players.json"
LOADER_SCRIPT = ROOT / "scripts" / "systems" / "test_database.gd"

sys.path.insert(0, str(ROOT / "tools"))
import convert_fm27_kleague_csv as converter
import build_fm27_runtime_database as runtime_builder


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as handle:
        return [
            {key: (value or "").strip() for key, value in row.items()}
            for row in csv.DictReader(handle)
        ]


def normalized_key(value: str) -> str:
    return re.sub(r"[^a-z0-9가-힣]+", "", value.casefold())


def build_report(root: Path = ROOT) -> dict[str, Any]:
    data_dir = root / "data" / "k_league_2027"
    player_csv = data_dir / "fm27_korea_league_players.csv"
    league_csv = data_dir / "fm27_korea_league_club_leagues.csv"
    registry_json = data_dir / "fm27_korea_league_team_registry.json"
    staging_json = data_dir / "fm27_korea_league_squad_staging.json"
    runtime_teams_json = data_dir / "runtime_teams.json"
    runtime_players_json = data_dir / "runtime_players.json"
    age_adjustment_audit_csv = data_dir / "fm27_korea_league_age_adjustment_audit.csv"
    loader_script = root / "scripts" / "systems" / "test_database.gd"

    errors: list[str] = []
    warnings: list[str] = []

    for path in (player_csv, league_csv, registry_json, staging_json,
                 runtime_teams_json, runtime_players_json, age_adjustment_audit_csv, loader_script):
        if not path.exists():
            errors.append(f"필수 파일 누락: {path.relative_to(root)}")
    if errors:
        return {"ok": False, "errors": errors, "warnings": warnings}

    player_rows = read_csv(player_csv)
    league_rows = read_csv(league_csv)
    registry = read_json(registry_json)
    staging = read_json(staging_json)
    age_adjustment_rows = read_csv(age_adjustment_audit_csv)
    age_adjustments = {
        (str(row.get("club_id", "")), str(row.get("name", "")), str(row.get("attribute", ""))): int(row["adjusted_value"])
        for row in age_adjustment_rows
    }
    # Player transfers can change club_id after the age-adjustment audit was
    # generated. Keep exact club/name matching first, then allow a name+attribute
    # fallback only when the audit resolves to one unambiguous adjusted value.
    age_adjustments_by_name_attribute: dict[tuple[str, str], set[int]] = defaultdict(set)
    for row in age_adjustment_rows:
        age_adjustments_by_name_attribute[
            (str(row.get("name", "")).strip(), str(row.get("attribute", "")).strip())
        ].add(int(row["adjusted_value"]))
    # A name-only fallback is unsafe when two different master-roster players
    # share the same English name (for example, Jeon Seong-Jin or Yoon Min-Ho).
    # Permit transfer recovery only when the name identifies exactly one
    # player in the current master CSV.
    master_name_counts = Counter(
        normalized_key(str(row.get("name", ""))) for row in player_rows
    )
    runtime_teams_doc = read_json(runtime_teams_json)
    runtime_players_doc = read_json(runtime_players_json)
    loader_text = loader_script.read_text(encoding="utf-8")

    # 1) One explicit runtime loading path and a versioned 2027 data contract.
    if 'const TEAMS_PATH := "res://data/k_league_2027/runtime_teams.json"' not in loader_text:
        errors.append("TestDatabase의 구단 런타임 경로가 2027 runtime_teams.json이 아님")
    if 'const PLAYERS_PATH := "res://data/k_league_2027/runtime_players.json"' not in loader_text:
        errors.append("TestDatabase의 선수 런타임 경로가 2027 runtime_players.json이 아님")
    project_config = (root / "project.godot").read_text(encoding="utf-8") if (root / "project.godot").exists() else ""
    if 'TestDatabase="*res://scripts/systems/test_database.gd"' not in project_config:
        errors.append("project.godot에서 TestDatabase 런타임 오토로드 경로가 일치하지 않음")
    expected_runtime_documents = (
        (runtime_teams_doc, "WORLD_STRIKER_FM27_RUNTIME_TEAMS", "teams", 28),
        (runtime_players_doc, "WORLD_STRIKER_FM27_RUNTIME_PLAYERS", "players", len(player_rows) + 18),
    )
    for document, expected_type, collection_key, expected_count in expected_runtime_documents:
        expected_schema = "1.1" if collection_key == "players" else "1.0"
        if str(document.get("schema_version", "")) != expected_schema:
            errors.append(f"{collection_key} 런타임 데이터 schema_version이 {expected_schema}이 아님")
        if document.get("data_type") != expected_type:
            errors.append(f"{collection_key} 런타임 데이터 data_type 불일치")
        if int(document.get("season", 0)) != 2027:
            errors.append(f"{collection_key} 런타임 데이터 season이 2027이 아님")
        if len(document.get(collection_key, [])) != expected_count:
            errors.append(f"{collection_key} 런타임 데이터 행 수가 {expected_count}개가 아님")
    if 'func _validate_runtime_document(' not in loader_text:
        errors.append("TestDatabase의 런타임 스키마/시즌/행 수 검증 함수가 없음")

    # 2) Canonical club registry and promotion/relegation table.
    club_map: dict[str, dict[str, str]] = {}
    for line_no, row in enumerate(league_rows, start=2):
        club_id = row.get("club_id", "")
        league = row.get("league", "").upper()
        if not club_id or club_id in club_map:
            errors.append(f"구단 리그 CSV {line_no}행: club_id 누락/중복 ({club_id})")
        if league not in {"K1", "K2"}:
            errors.append(f"구단 리그 CSV {line_no}행: 잘못된 리그 코드 ({league})")
        if row.get("season") != "2027":
            errors.append(f"구단 리그 CSV {line_no}행: 시즌이 2027이 아님")
        club_map[club_id] = row

    league_counts = Counter(row.get("league", "").upper() for row in league_rows)
    if len(club_map) != 28 or league_counts != Counter({"K1": 14, "K2": 14}):
        errors.append(f"구단 수/리그 수 불일치: total={len(club_map)}, leagues={dict(league_counts)}")
    if "GIMCHEON_SANGMU" in club_map:
        errors.append("김천상무가 K2 고정 구단으로 편성되지 않음")

    # Validate registry rows before building a dictionary so duplicate IDs cannot be hidden.
    registry_rows = [
        (str(league.get("league", "")).upper(), team)
        for league in registry.get("leagues", [])
        for team in league.get("teams", [])
        if team.get("project_status") == "IN_SCOPE"
    ]
    registry_ids_list = [str(team.get("club_id", "")) for _, team in registry_rows]
    if any(not club_id for club_id in registry_ids_list):
        errors.append("2027 팀 레지스트리에 빈 club_id가 있음")
    if len(registry_ids_list) != len(set(registry_ids_list)):
        errors.append("2027 팀 레지스트리에 중복 club_id가 있음")
    registry_leagues = {str(team.get("club_id", "")): league for league, team in registry_rows}
    registry_counts = Counter(league for league, _ in registry_rows)
    if registry_counts != Counter({"K1": 14, "K2": 14}):
        errors.append(f"레지스트리 프로젝트 편성 수 불일치: {dict(registry_counts)}")
    declared_counts = {
        str(league.get("league", "")).upper(): int(league.get("project_team_count", -1))
        for league in registry.get("leagues", [])
    }
    if declared_counts != {"K1": 14, "K2": 14}:
        errors.append(f"레지스트리 project_team_count 불일치: {declared_counts}")
    scope_counts = registry.get("project_scope", {}).get("included_team_count_by_league", {})
    if scope_counts != {"K1": 14, "K2": 14}:
        errors.append(f"레지스트리 project_scope 리그별 구단 수 불일치: {scope_counts}")
    registry_ids = set(registry_leagues)
    expected_registry_ids = {
        runtime_builder.runtime_club_id(club_id) for club_id in club_map
    }
    if registry_ids and registry_ids != expected_registry_ids:
        errors.append(
            "2027 팀 레지스트리와 구단 리그 CSV 불일치: "
            f"missing={sorted(registry_ids - expected_registry_ids)}, "
            f"extra={sorted(expected_registry_ids - registry_ids)}"
        )
    for source_id, row in club_map.items():
        runtime_id = runtime_builder.runtime_club_id(source_id)
        registry_league = registry_leagues.get(runtime_id)
        if registry_league and registry_league != row.get("league", "").upper():
            errors.append(f"팀 레지스트리/CSV 리그 불일치: {runtime_id} {registry_league} != {row.get('league')}")

    # 3-7) Player identities, squad membership and source coverage.
    player_keys: set[tuple[str, str]] = set()
    master_roster_counts: Counter[str] = Counter()
    fm_ids: list[str] = []
    master_player_ids: list[str] = []
    duplicate_names: list[str] = []
    seen_names: set[tuple[str, str]] = set()
    for line_no, row in enumerate(player_rows, start=2):
        club_id = row.get("club_id", "")
        name = row.get("name", "")
        fm_id = row.get("fm_player_id", "")
        identity = fm_id or normalized_key(name)
        persistent_id = row.get("player_id", "")
        if not persistent_id:
            errors.append(f"선수 CSV {line_no}행: 영구 player_id 누락")
        master_player_ids.append(persistent_id)
        key = (club_id, identity)
        if club_id not in club_map:
            errors.append(f"선수 CSV {line_no}행: 미등록 구단 {club_id}")
        master_roster_counts[runtime_builder.runtime_club_id(club_id)] += 1
        if not name or not identity:
            errors.append(f"선수 CSV {line_no}행: 선수명 또는 고유 식별 키 누락")
        display_name_ko = row.get("display_name_ko", "")
        if not display_name_ko or not re.search(r"[가-힣]", display_name_ko):
            errors.append(f"선수 CSV {line_no}행: 한글 display_name_ko 누락/오류")
        if not row.get("english_name"):
            errors.append(f"선수 CSV {line_no}행: 영어 원본 english_name 누락")
        if key in player_keys:
            errors.append(f"선수 CSV {line_no}행: 구단 내 선수 키 중복 {key}")
        player_keys.add(key)
        if fm_id:
            fm_ids.append(fm_id)
        name_key = (club_id, normalized_key(name))
        if name_key in seen_names:
            duplicate_names.append(f"{club_id}:{name}")
        seen_names.add(name_key)
        if row.get("league", "").upper() != club_map.get(club_id, {}).get("league", ""):
            errors.append(f"선수 CSV {line_no}행: 선수 리그와 구단 편성 리그 불일치")
        if not row.get("positions", ""):
            warnings.append(f"포지션 미기재 선수: {name} ({club_id})")
        for field in ("age", "ca", "pa"):
            try:
                value = int(row[field])
                if not 1 <= value <= 99:
                    raise ValueError
            except (KeyError, ValueError):
                errors.append(f"선수 CSV {line_no}행: {field} 값이 없거나 범위 오류")
    if len(player_rows) != 666:
        errors.append(f"선수 CSV 행 수가 666명이 아님: {len(player_rows)}")
    if len(fm_ids) != len(set(fm_ids)):
        errors.append("FM Blog player ID 중복")
    if len(master_player_ids) != 666 or len(set(master_player_ids)) != len(master_player_ids):
        errors.append("마스터 CSV player_id 666개 누락/중복")
    if duplicate_names:
        errors.append(f"동일 구단 내 중복 선수명: {duplicate_names[:20]}")

    # 4-5) Attribute coverage and fallback provenance.
    missing_attribute_cells = 0
    verified_means: dict[tuple[str, str, str], list[int]] = defaultdict(lambda: [0, 0])
    for row in player_rows:
        if row.get("verification_status", "") != "PROFILE_OPENED_ATTRIBUTES_READ":
            continue
        position_group = converter.position_group(row.get("positions", ""))
        for group, keys in converter.GROUPS.items():
            if group == "goalkeeping" and position_group != "GK":
                continue
            for key in keys:
                raw_value = row.get(f"{group}_{key}", "")
                if not raw_value:
                    continue
                value = int(raw_value)
                bucket = verified_means[(position_group, group, key)]
                bucket[0] += value
                bucket[1] += 1

    average_mismatches = 0
    average_mismatch_details: list[dict[str, Any]] = []
    for row in player_rows:
        position_group = converter.position_group(row.get("positions", ""))
        is_gk = position_group == "GK"
        is_estimated = row.get("verification_status", "") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES"
        if not is_estimated:
            continue
        for group, keys in converter.GROUPS.items():
            if group == "goalkeeping" and not is_gk:
                continue
            for key in keys:
                raw_value = row.get(f"{group}_{key}", "")
                if not raw_value:
                    missing_attribute_cells += 1
                total, count = verified_means.get((position_group, group, key), (0, 0))
                audit_key = (str(row.get("club_id", "")), str(row.get("name", "")), f"{group}_{key}")
                expected = age_adjustments.get(audit_key)
                expected_source = "age_adjustment_audit"
                if expected is None:
                    audit_values = age_adjustments_by_name_attribute.get(
                        (str(row.get("name", "")).strip(), f"{group}_{key}"), set()
                    )
                    if (
                        len(audit_values) == 1
                        and master_name_counts.get(normalized_key(str(row.get("name", ""))), 0) == 1
                    ):
                        expected = next(iter(audit_values))
                        expected_source = "age_adjustment_audit_name_fallback"
                if expected is None:
                    expected = 55 if position_group == "GENERAL" else (round(total / count) if count else None)
                    expected_source = "verified_position_mean"
                if expected is None or raw_value == "" or int(raw_value) != expected:
                    average_mismatches += 1
                    if len(average_mismatch_details) < 50:
                        average_mismatch_details.append({
                            "player_id": row.get("player_id", ""),
                            "fm_player_id": row.get("fm_player_id", ""),
                            "club_id": row.get("club_id", ""),
                            "name": row.get("name", ""),
                            "attribute": f"{group}_{key}",
                            "actual": raw_value,
                            "expected": expected,
                            "expected_source": expected_source,
                        })
    if average_mismatches:
        errors.append(f"연령 조정 감사 내역/원본 포지션 평균과 불일치: {average_mismatches}칸")

    staging_teams = staging.get("teams", [])
    staging_players = [
        player for team in staging_teams for player in team.get("players", [])
    ]
    staging_player_ids = [str(player.get("player_id", "")) for player in staging_players]
    if len(staging_teams) != 28 or len(staging_players) != len(player_rows):
        errors.append(
            f"중첩형 staging 행 수 불일치: teams={len(staging_teams)}, players={len(staging_players)}"
        )
    if len(set(staging_player_ids)) != len(master_player_ids) or set(staging_player_ids) != set(master_player_ids):
        errors.append("staging player_id가 마스터 CSV ID 집합과 일치하지 않음")
    if int(staging.get("summary", {}).get("player_ids_persisted", -1)) != len(player_rows):
        errors.append("staging summary player_ids_persisted 불일치")
    staging_official_count = sum(bool(player.get("official_player_id")) for player in staging_players)
    if int(staging.get("summary", {}).get("official_profile_metadata_matches", -1)) != staging_official_count:
        errors.append("staging summary 공식 프로필 매칭 수 불일치")
    staging_summary = staging.get("summary", {})
    estimated_profiles = int(staging_summary.get("attribute_estimated_profiles", 0))
    source_verified_profiles = int(staging_summary.get("attribute_source_verified_profiles", 0))
    if estimated_profiles + source_verified_profiles != len(staging_players):
        errors.append("staging 속성 검증/평균 보완 선수 수가 전체 선수 수와 일치하지 않음")
    recomputed_profile_count = sum(
        player.get("verification_status") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES"
        for player in staging_players
    )
    if int(staging_summary.get("position_average_profiles_recomputed", -1)) != recomputed_profile_count:
        errors.append("staging 포지션 평균 재계산 선수 수 불일치")
    estimated_attribute_cells = sum(
        len(player.get("attribute_estimated_fields", []))
        for player in staging_players
        if player.get("verification_status") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES"
    )
    if int(staging_summary.get("position_average_attribute_cells_recomputed", -1)) != estimated_attribute_cells:
        errors.append("staging 포지션 평균 재계산 능력치 칸 수 불일치")
    if "players_with_nationality" in staging_summary and int(staging_summary["players_with_nationality"]) != sum(bool(player.get("nationality")) for player in staging_players):
        errors.append("staging summary players_with_nationality 불일치")
    for field, predicate in (
        ("players_with_birth_date", lambda player: bool(player.get("birth_date"))),
        ("players_with_height", lambda player: player.get("height_cm") is not None),
        ("players_with_weight", lambda player: player.get("weight_kg") is not None),
    ):
        actual = sum(predicate(player) for player in staging_players)
        if int(staging_summary.get(field, -1)) != actual:
            errors.append(f"staging summary {field} 불일치")

    # 8-9) Runtime club IDs, visual metadata and league mapping.
    runtime_teams = runtime_teams_doc.get("teams", [])
    runtime_team_by_id = {
        str(team.get("club_id", "")): team for team in runtime_teams
    }
    expected_runtime_ids = {
        runtime_builder.runtime_club_id(club_id) for club_id in club_map
    }
    if len(runtime_teams) != 28 or set(runtime_team_by_id) != expected_runtime_ids:
        errors.append("런타임 구단 ID가 2027 편성표와 일치하지 않음")
    official_team_ids = [str(team.get("official_team_id", "")) for team in runtime_teams]
    if not all(official_team_ids) or len(set(official_team_ids)) != len(official_team_ids):
        errors.append("런타임 공식 구단 ID 누락 또는 중복")
    if "GIMCHEON_SANGMU" in runtime_team_by_id:
        errors.append("김천상무가 K2 런타임 구단으로 등록되지 않음")

    runtime_leagues = Counter(str(team.get("league", "")).upper() for team in runtime_teams)
    if runtime_leagues != Counter({"K1": 14, "K2": 14}):
        errors.append(f"런타임 K1/K2 편성 불일치: {dict(runtime_leagues)}")
    for team in runtime_teams:
        runtime_id = str(team.get("club_id", ""))
        expected_league = club_map.get(
            next((source_id for source_id in club_map if runtime_builder.runtime_club_id(source_id) == runtime_id), ""),
            {},
        ).get("league", "").upper()
        actual_league = str(team.get("league", "")).upper()
        if not expected_league:
            errors.append(f"런타임 구단 ID가 CSV 편성표에 없음: {runtime_id}")
        elif actual_league != expected_league:
            errors.append(f"런타임 구단 리그 오표기: {runtime_id} {actual_league} != {expected_league}")

    missing_primary_color = 0
    missing_secondary_color = 0
    missing_emblem_key = 0
    missing_accent_color = 0
    stale_color_season = 0
    for team in runtime_teams:
        color = str(team.get("primary_color") or "")
        if not re.fullmatch(r"#[0-9A-Fa-f]{6}", color):
            missing_primary_color += 1
        if not team.get("secondary_color"):
            missing_secondary_color += 1
        if not team.get("emblem_key"):
            missing_emblem_key += 1
        if not team.get("accent_color"):
            missing_accent_color += 1
        if int(team.get("primary_color_season") or 0) != 2027:
            stale_color_season += 1
    if missing_primary_color:
        warnings.append(f"홈 기본색 누락/형식 오류 구단 {missing_primary_color}개")
    if missing_secondary_color:
        warnings.append(f"보조색 미확정 구단 {missing_secondary_color}개")
    if missing_emblem_key:
        warnings.append(f"엠블럼 참조 키 누락 구단 {missing_emblem_key}개")
    if missing_accent_color:
        warnings.append(f"보조 강조색 미확정 구단 {missing_accent_color}개")
    asset_root = root / "assets"
    asset_paths = [path for path in asset_root.rglob("*") if path.is_file()] if asset_root.exists() else []
    emblem_keys = [str(team.get("emblem_key", "")) for team in runtime_teams if team.get("emblem_key")]
    missing_emblem_assets = sum(
        not any(key.casefold() in path.as_posix().casefold() for path in asset_paths)
        for key in emblem_keys
    )
    if missing_emblem_assets:
        warnings.append(f"엠블럼 키는 있으나 실제 이미지 파일을 찾지 못한 구단 {missing_emblem_assets}개")
    if stale_color_season:
        warnings.append(f"2027 시즌이 아닌 색상 근거 구단 {stale_color_season}개")

    # 3, 6, 7, 10) Runtime player identity, shirt-number integrity and game-facing fields.
    runtime_players = runtime_players_doc.get("players", [])
    runtime_player_ids = [str(player.get("player_id", "")) for player in runtime_players]
    native_player_ids = [int(player.get("native_id", 0) or 0) for player in runtime_players]
    master_players_by_id = {str(row.get("player_id", "")): row for row in player_rows}
    if len(runtime_players) != len(player_rows) + 18:
        errors.append(f"런타임 선수 수가 마스터 선수 + 임시 슬롯 18개와 일치하지 않음: {len(runtime_players)}")
    if not all(runtime_player_ids) or len(set(runtime_player_ids)) != len(runtime_player_ids):
        errors.append("런타임 player_id 누락 또는 중복")
    if not all(0 < value <= 0xFFFFFFFF for value in native_player_ids) or len(set(native_player_ids)) != len(native_player_ids):
        errors.append("런타임 native_id 누락/범위 초과/u32 중복")
    real_runtime_players = [player for player in runtime_players if player.get("is_real_player") is not False]
    synthetic_runtime_players = [player for player in runtime_players if player.get("is_real_player") is False]
    real_runtime_player_ids = [str(player.get("player_id", "")) for player in real_runtime_players]
    if len(real_runtime_players) != len(player_rows) or set(real_runtime_player_ids) != set(master_player_ids):
        errors.append("실제 런타임 선수와 마스터 CSV player_id 집합 불일치")
    if len(synthetic_runtime_players) != 18:
        errors.append(f"런타임 임시 선수 수가 18명이 아님: {len(synthetic_runtime_players)}")
    runtime_counts: Counter[str] = Counter()
    synthetic_counts: Counter[str] = Counter()
    runtime_position_counts: dict[str, Counter[str]] = defaultdict(Counter)
    shirt_numbers: dict[str, set[int]] = defaultdict(set)
    invalid_shirts = 0
    temporary_shirts = 0
    master_shirts = 0
    historical_or_confirmed_shirts = 0
    pending_shirts = 0
    unverified_temporary_shirts = 0
    invalid_positions = 0
    invalid_stats = 0
    missing_player_meta = Counter()
    required_stats = {
        "pace", "acceleration", "sprint_speed", "shooting", "finishing", "passing",
        "vision", "crossing", "dribbling", "ball_control", "defending", "tackling",
        "marking", "positioning", "physical", "strength", "stamina", "agility",
        "composure", "work_rate", "goalkeeping", "reflexes", "handling",
    }
    for player in runtime_players:
        player_id = str(player.get("player_id", ""))
        club_id = str(player.get("club_id", ""))
        display_name = str(player.get("name", ""))
        master_row = master_players_by_id.get(player_id)
        is_synthetic = player.get("is_real_player") is False
        if master_row is None and not is_synthetic:
            errors.append(f"마스터 CSV에 실제 런타임 선수가 없음: {player_id}")
        elif master_row is not None:
            csv_runtime_number = str(master_row.get("runtime_shirt_number", "")).strip()
            csv_runtime_status = str(master_row.get("runtime_shirt_number_status", "")).strip()
            csv_source_number = str(master_row.get("shirt_number", "")).strip()
            if not csv_runtime_number or int(csv_runtime_number) != int(player.get("shirt_number") or 0):
                errors.append(f"마스터/런타임 게임 등번호 불일치: {player_id}")
            if csv_runtime_status != str(player.get("shirt_number_status", "")):
                errors.append(f"마스터/런타임 게임 등번호 상태 불일치: {player_id}")
            if (int(csv_source_number) if csv_source_number else None) != player.get("source_shirt_number"):
                errors.append(f"마스터/런타임 원본 등번호 불일치: {player_id}")
            if str(master_row.get("shirt_number_source_status", "")) != str(player.get("shirt_number_source_status", "")):
                errors.append(f"마스터/런타임 원본 등번호 출처 불일치: {player_id}")
        if not is_synthetic:
            if not re.search(r"[가-힣]", display_name) or re.search(r"[A-Za-z]", display_name):
                errors.append(f"런타임 선수 한글 표시명 누락/영문 혼입: {player_id}/{display_name}")
            if display_name != str(player.get("display_name_ko", "")):
                errors.append(f"런타임 name/display_name_ko 불일치: {player_id}")
            if not str(player.get("english_name", "")).strip():
                errors.append(f"런타임 영어 원본 english_name 누락: {player_id}")
            runtime_counts[club_id] += 1
        else:
            synthetic_counts[club_id] += 1
        if club_id not in runtime_team_by_id:
            errors.append(f"런타임 선수가 미등록 구단에 소속됨: {player_id}/{club_id}")
        position = str(player.get("position", ""))
        if not is_synthetic:
            runtime_position_counts[club_id][position] += 1
        if position not in {"GK", "DF", "MF", "FW"}:
            invalid_positions += 1
        number = int(player.get("shirt_number") or 0)
        if not 1 <= number <= 99 or number in shirt_numbers[club_id]:
            invalid_shirts += 1
        shirt_numbers[club_id].add(number)
        status = str(player.get("shirt_number_status", ""))
        source_status = str(player.get("shirt_number_source_status", ""))
        if "CONFLICT" in source_status or "NOT_FOUND" in source_status:
            warnings.append(f"원본 등번호 출처 대조 보류: {player_id} ({source_status})")
        if status == "TEMPORARY_AUTO_ASSIGNED":
            temporary_shirts += 1
            if not 70 <= number <= 99:
                errors.append(f"임시 등번호 범위 오류: {player_id} #{number}")
        elif status == "FM27_MASTER_CSV":
            master_shirts += 1
        elif "CONFLICT" in status or "NOT_FOUND" in status:
            pending_shirts += 1
            warnings.append(f"공식 등번호 대조 보류: {player_id} ({status})")
        elif "TEMPORARY" in status:
            unverified_temporary_shirts += 1
            if not 70 <= number <= 99:
                warnings.append(f"미확정 임시 등번호가 70~99 범위 밖: {player_id} #{number}")
        elif (
            "2026" in status
            or status in {
                "OFFICIAL_KLEAGUE_ROSTER_2027_CONFIRMED",
                "OFFICIAL_CLUB_ROSTER_2027_CONFIRMED",
            }
        ):
            historical_or_confirmed_shirts += 1
        else:
            errors.append(f"등번호 출처 상태 누락: {player_id} ({status})")
        # Synthetic Paju roster slots intentionally have no personal
        # identity data. Count metadata gaps only for the 666 real players.
        if not is_synthetic:
            for field in ("name", "age", "birth_date", "nationality", "height_cm", "weight_kg", "official_player_id", "official_name_ko", "official_nationality_ko", "official_profile_url"):
                if player.get(field) in (None, ""):
                    missing_player_meta[field] += 1
        source_attributes = player.get("source_attributes", {})
        expected_source_keys = {
            "technical": {"corners", "crossing", "dribbling", "finishing", "first_touch", "free_kick_taking", "heading", "long_shots", "long_throws", "marking", "passing", "penalty_taking", "tackling", "technique"},
            "mental": {"aggression", "anticipation", "bravery", "composure", "concentration", "decisions", "determination", "flair", "leadership", "off_the_ball", "positioning", "teamwork", "vision", "work_rate"},
            "physical": {"acceleration", "agility", "balance", "jumping_reach", "natural_fitness", "pace", "stamina", "strength"},
            "goalkeeping": {"aerial_reach", "command_of_area", "communication", "eccentricity", "handling", "kicking", "one_on_ones", "reflexes", "rushing_out", "punching", "throwing"},
        }
        for group, expected_keys in expected_source_keys.items():
            values = source_attributes.get(group)
            if not isinstance(values, dict):
                errors.append(f"원본 능력치 그룹 형식 오류: {player_id}/{group}")
                continue
            expected = expected_keys if group != "goalkeeping" or position == "GK" else set()
            if set(values) != expected:
                errors.append(f"원본 능력치 키 불일치: {player_id}/{group} expected={len(expected)} actual={len(values)}")
            for key, value in values.items():
                if not isinstance(value, (int, float)) or isinstance(value, bool) or not 1 <= value <= 99:
                    errors.append(f"원본 능력치 값 범위 오류: {player_id}/{group}.{key}={value!r}")
        stats = player.get("stats", {})
        if not required_stats.issubset(stats):
            invalid_stats += 1
        else:
            for key in required_stats:
                value = stats.get(key)
                if not isinstance(value, (int, float)) or not 1 <= value <= 99:
                    invalid_stats += 1
                    break
    if invalid_shirts:
        errors.append(f"런타임 등번호 중복/범위 오류 {invalid_shirts}건")
    if invalid_positions:
        errors.append(f"런타임 포지션 코드 오류 {invalid_positions}건")
    if invalid_stats:
        errors.append(f"런타임 능력치 키/값 오류 {invalid_stats}명")
    for club_id in sorted(expected_runtime_ids):
        count = runtime_counts.get(club_id, 0)
        if not 18 <= count <= 30:
            message = f"파주 실제 등록 선수 수가 18~30명 범위 밖: {club_id}={count}; 미확정 placeholder는 실제 선수 수에서 제외"
            if club_id == "PAJU_FRONTIER":
                warnings.append(message)
            else:
                errors.append(f"구단 선수단 수가 18~30명 범위 밖: {club_id}={count}")
        if count != master_roster_counts.get(club_id, 0):
            errors.append(f"마스터/런타임 실제 선수 수 불일치: {club_id} master={master_roster_counts.get(club_id, 0)} runtime={count}")
        positions = runtime_position_counts.get(club_id, Counter())
        if positions.get("GK", 0) < 1:
            if club_id == "PAJU_FRONTIER":
                warnings.append("파주 프런티어스: 2027 GK 등록 정보 미확인으로 GK 포지션 공백 유지")
            else:
                errors.append(f"구단 골키퍼 선수 없음: {club_id}")
        if positions.get("DF", 0) < 4 or positions.get("MF", 0) < 4 or positions.get("FW", 0) < 2:
            message = f"구단 포지션별 최소 실제 선수 구성 부족: {club_id} {dict(positions)}"
            if club_id == "PAJU_FRONTIER":
                warnings.append(message)
            else:
                errors.append(message)

    if temporary_shirts:
        warnings.append(f"런타임 임시 등번호 {temporary_shirts}명 (공식 번호로 확인되지 않음)")
    classified_shirts = master_shirts + temporary_shirts + historical_or_confirmed_shirts + pending_shirts + unverified_temporary_shirts
    if classified_shirts != len(runtime_players):
        errors.append(f"런타임 등번호 출처별 합계가 선수 수와 일치하지 않음: {classified_shirts}/{len(runtime_players)}")
    if historical_or_confirmed_shirts:
        warnings.append(f"공식 2026 등번호 또는 2027 확인 등번호 {historical_or_confirmed_shirts}명 (2026 값은 2027 확정 번호로 간주하지 않음)")
    if unverified_temporary_shirts:
        warnings.append(f"검증 보류 임시 등번호 {unverified_temporary_shirts}명")
    for field, count in missing_player_meta.items():
        if count:
            warnings.append(f"런타임 선수 {field} 누락 {count}명")
    if missing_attribute_cells:
        warnings.append(f"마스터 CSV 원본 능력치 공란 {missing_attribute_cells}칸 (staging 포지션 평균 보완 대상)")
    if estimated_profiles:
        warnings.append(f"FM Blog 포지션 평균 보완 선수 {estimated_profiles}명")
    if len(fm_ids) < len(player_rows):
        warnings.append(f"FM Blog 원본 ID 미제공 선수 {len(player_rows) - len(fm_ids)}명 (게임용 안정 ID 별도 생성)")

    # 10) Check that the runtime source documents the current generated summary.
    expected_temp = sum(
        str(player.get("shirt_number_status", "")) == "TEMPORARY_AUTO_ASSIGNED"
        for player in runtime_players
    )
    summary = runtime_players_doc.get("summary", {})
    if int(summary.get("player_rows", -1)) != len(runtime_players):
        errors.append("runtime_players summary player_rows 불일치")
    if "player_ids_persisted" in summary and int(summary["player_ids_persisted"]) != len(set(runtime_player_ids)):
        errors.append("runtime_players summary player_ids_persisted 불일치")
    if "players_with_nationality" in summary and int(summary["players_with_nationality"]) != sum(bool(player.get("nationality")) for player in runtime_players):
        errors.append("runtime_players summary players_with_nationality 불일치")
    for field, predicate in (
        ("players_with_birth_date", lambda player: bool(player.get("birth_date"))),
        ("players_with_height", lambda player: player.get("height_cm") is not None),
        ("players_with_weight", lambda player: player.get("weight_kg") is not None),
    ):
        if field in summary and int(summary[field]) != sum(predicate(player) for player in runtime_players):
            errors.append(f"runtime_players summary {field} 불일치")
    if int(summary.get("shirt_number_temporary", -1)) != expected_temp:
        errors.append("runtime_players summary 임시 등번호 수 불일치")
    if "shirt_number_from_master_csv" in summary and int(summary["shirt_number_from_master_csv"]) != master_shirts:
        errors.append("runtime_players summary 마스터 등번호 수 불일치")
    official_metadata_count = sum(bool(player.get("official_player_id")) for player in runtime_players)
    official_ids = [str(player.get("official_player_id")) for player in runtime_players if player.get("official_player_id")]
    official_nationality_to_english = {
        "한국": "South Korea", "가나": "Ghana", "이탈리아": "Italy", "스웨덴": "Sweden",
        "크로아티아": "Croatia", "폴란드": "Poland", "몬테네그로": "Montenegro",
        "아제르바이잔": "Azerbaijan", "보스니아": "Bosnia and Herzegovina",
        "보스니아 헤르체고비나": "Bosnia and Herzegovina", "호주": "Australia",
        "일본": "Japan", "세르비아": "Serbia", "이라크": "Iraq", "조지아": "Georgia",
        "우크라이나": "Ukraine", "코소보": "Kosovo",
    }
    nationality_source_conflicts = sum(
        bool(player.get("nationality"))
        and bool(official_nationality_to_english.get(str(player.get("official_nationality_ko") or "")))
        and str(player.get("nationality")) != official_nationality_to_english[str(player.get("official_nationality_ko"))]
        for player in runtime_players
    )
    if nationality_source_conflicts:
        warnings.append(f"FM Blog/2026 공식 프로필 국적 상이 {nationality_source_conflicts}명 (원본 국적은 자동 덮어쓰지 않음)")
    missing_official_korean_nationality = sum(
        bool(player.get("official_player_id")) and not player.get("official_nationality_ko")
        for player in runtime_players
    )
    if missing_official_korean_nationality:
        warnings.append(
            f"공식 선수 ID 보유자 중 공식 한국어 국적 미수집 "
            f"{missing_official_korean_nationality}명 (원본 국적은 유지)"
        )
    if "official_profile_metadata_matches" in summary and int(summary["official_profile_metadata_matches"]) != official_metadata_count:
        errors.append("runtime_players summary 공식 프로필 매칭 수 불일치")
    if len(official_ids) != len(set(official_ids)):
        errors.append("공식 K리그 player ID 중복")
    if official_metadata_count:
        for player in runtime_players:
            official_id = str(player.get("official_player_id") or "")
            if official_id:
                official_url = str(player.get("official_profile_url") or "")
                parsed_url = urlparse(official_url)
                query = parse_qs(parsed_url.query)
                profile_ids = {
                    value
                    for key in ("playerId", "playerDetailInfo")
                    for value in query.get(key, [])
                }
                # Club-hosted profile pages use their own ID namespace (for
                # example, pro_view.php?p_idx=...). Compare only when the URL
                # exposes a K League player ID; still require a valid URL.
                if parsed_url.scheme not in {"http", "https"} or not parsed_url.netloc:
                    errors.append(f"공식 프로필 URL 형식 오류: {player.get('player_id')}")
                elif profile_ids and official_id not in profile_ids:
                    errors.append(f"공식 프로필 URL/ID 불일치: {player.get('player_id')}")
            if official_id:
                profile_source = str(player.get("official_metadata_source") or "").strip()
                if not profile_source:
                    errors.append(f"공식 프로필 출처 근거 누락: {player.get('player_id')}")
                if not player.get("official_metadata_checked_at"):
                    errors.append(f"공식 프로필 확인일 누락: {player.get('player_id')}")
                if not player.get("official_name_ko"):
                    warnings.append(f"공식 한국어 이름 미수집: {player.get('player_id')} (공식 프로필 재확인 필요)")
                # Nationality is optional in the K League profile payload. Keep
                # missing Korean nationality visible as a quality warning; do
                # not reject an otherwise URL/ID/name-verified player profile.


    return {
        "ok": not errors,
        "errors": errors,
        "warnings": sorted(set(warnings)),
        "counts": {
            "clubs": len(club_map),
            "league_counts": dict(league_counts),
            "master_players": len(player_rows),
            "unique_master_player_keys": len(player_keys),
            "unique_persistent_player_ids": len(set(master_player_ids)),
            "fm_player_ids_present": len(fm_ids),
            "fm_player_ids_missing": len(player_rows) - len(fm_ids),
            "source_verified_profiles": source_verified_profiles,
            "position_average_profiles": estimated_profiles,
            "position_average_value_mismatches": average_mismatches,
        "position_average_mismatch_details": average_mismatch_details,
            "position_average_attribute_cells_recomputed": estimated_attribute_cells,
            "runtime_players": len(runtime_players),
            "runtime_unique_player_ids": len(set(runtime_player_ids)),
            "players_with_korean_display_name": sum(bool(re.search(r"[가-힣]", str(player.get("name", "")))) and not bool(re.search(r"[A-Za-z]", str(player.get("name", "")))) for player in runtime_players),
            "players_with_english_source_name": sum(bool(str(player.get("english_name", "")).strip()) for player in runtime_players),
            "auto_transliterated_name_count": sum(player.get("name_status_ko") == "AUTO_TRANSLITERATED_REVIEW_REQUIRED" for player in runtime_players),
            "clubs_without_goalkeeper": sorted(club_id for club_id in expected_runtime_ids if runtime_position_counts.get(club_id, Counter()).get("GK", 0) == 0),
            "runtime_temporary_shirt_numbers": temporary_shirts,
            "runtime_master_shirt_numbers": master_shirts,
            "official_profile_metadata_matches": official_metadata_count,
            "nationality_source_conflicts": nationality_source_conflicts,
            "missing_runtime_metadata": dict(missing_player_meta),
            "missing_primary_color_clubs": missing_primary_color,
            "missing_secondary_color_clubs": missing_secondary_color,
            "missing_emblem_keys": missing_emblem_key,
            "missing_emblem_assets": missing_emblem_assets,
            "missing_accent_colors": missing_accent_color,
            "non_2027_color_basis_clubs": stale_color_season,
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict", action="store_true", help="Treat data-completeness warnings as errors.")
    args = parser.parse_args()
    report = build_report()
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 1 if report["errors"] or (args.strict and report["warnings"]) else 0


if __name__ == "__main__":
    raise SystemExit(main())

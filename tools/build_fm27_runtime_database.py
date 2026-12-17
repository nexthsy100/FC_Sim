#!/usr/bin/env python3
"""Build game-runtime K League files from the FM27 staging database.

Run after tools/convert_fm27_kleague_csv.py:
    python tools/build_fm27_runtime_database.py

FM Blog does not publish shirt numbers in this export. Blank shirt numbers
receive a temporary unique number in the 70-99 range and are labelled as
unconfirmed. Enter an official number in the master CSV to override it.
"""
from __future__ import annotations

import json
import re
import shutil
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
FM27_DIR = DATA / "k_league_2027"
STAGING_PATH = FM27_DIR / "fm27_korea_league_squad_staging.json"
OFFICIAL_TEAMS_PATH = DATA / "k_league_2026/teams.json"
OUTPUT_TEAMS_PATH = FM27_DIR / "runtime_teams.json"
OUTPUT_PLAYERS_PATH = FM27_DIR / "runtime_players.json"
TEMP_PLACEHOLDERS_PATH = FM27_DIR / "paju_temporary_players.json"
BACKUP_DIR = FM27_DIR / "backups"
BACKUP_SUFFIX = "pre_native_mapping_20261216"
EXPECTED_RUNTIME_CLUB_COUNT = 28

# FM27 source aliases -> stable club IDs already used by career saves.
CLUB_ID_ALIASES = {
    "DAEJEON_HANA_CITIZEN": "DAEJEON_HANA",
    "SEOUL_E": "SEOUL_ELAND",
    "ANSAN": "ANSAN_GREENERS",
    "CHEONGJU": "CHUNGBUK_CHEONGJU",
    "CHEONAN": "CHEONAN_CITY",
    "HWASEONG": "HWASEONG_FC",
    "GIMHAE": "GIMHAE_FC2008",
    "PAJU": "PAJU_FRONTIER",
    "YONGIN": "YONGIN_FC",
}


def runtime_club_id(source_id: str) -> str:
    return CLUB_ID_ALIASES.get(source_id, source_id)


def normalized_name(value: str) -> str:
    tokens = re.findall(r"[a-z0-9]+", value.casefold())
    return " ".join(sorted(tokens))


def stable_player_id(club_id: str, fm_player_id: str | None, name: str) -> str:
    if fm_player_id:
        return str(fm_player_id)
    slug = re.sub(r"[^A-Z0-9]+", "_", normalized_name(name).upper()).strip("_")
    return f"{club_id}_{slug or 'UNKNOWN_PLAYER'}"


def assign_stable_native_ids(players: list[dict]) -> None:
    """Assign collision-free u32 IDs for Open Football without changing public string IDs."""
    used: set[int] = set()
    for player in sorted(players, key=lambda row: str(row.get("player_id", ""))):
        raw_id = str(player.get("player_id", ""))
        value = 2166136261
        for byte in raw_id.encode("utf-8"):
            value ^= byte
            value = (value * 16777619) & 0xFFFFFFFF
        if value == 0:
            value = 1
        while value in used:
            value = (value + 1) & 0xFFFFFFFF
            if value == 0:
                value = 1
        used.add(value)
        player["native_id"] = value


def runtime_position(positions: list[str]) -> str:
    values = {str(value).upper() for value in positions}
    if "GK" in values:
        return "GK"
    if "ST" in values:
        return "FW"
    if values.intersection({"DC", "DL", "DR", "WBL", "WBR", "SW"}):
        return "DF"
    return "MF"


def effective_shirt_number(source_player: dict) -> object:
    runtime_number = source_player.get("runtime_shirt_number")
    return runtime_number if runtime_number not in (None, "") else source_player.get("shirt_number")


def shirt_number_status(source_player: dict, explicit_number: object) -> str:
    runtime_status = str(source_player.get("runtime_shirt_number_status") or "").strip()
    if runtime_status:
        return runtime_status
    if explicit_number in (None, ""):
        return "TEMPORARY_AUTO_ASSIGNED"
    if source_player.get("official_roster_url"):
        return "OFFICIAL_KLEAGUE_ROSTER_2026_NOT_2027_CONFIRMED"
    if source_player.get("official_player_id"):
        return "OFFICIAL_KLEAGUE_PROFILE_2026"
    if source_player.get("official_metadata_source") == "KLEAGUE_OFFICIAL_ROSTER_2026":
        return "OFFICIAL_KLEAGUE_ROSTER_2026"
    return "FM27_MASTER_CSV"


def average(values: list[int]) -> int:
    values = [int(value) for value in values if value is not None]
    return round(sum(values) / len(values)) if values else 50


def runtime_stats(player: dict) -> dict[str, int]:
    tech = player.get("technical") or {}
    mental = player.get("mental") or {}
    physical = player.get("physical") or {}
    keeper = player.get("goalkeeping") or {}
    is_goalkeeper = "GK" in {str(value).upper() for value in player.get("positions", [])}
    return {
        "pace": int(physical.get("pace", 50)),
        "acceleration": int(physical.get("acceleration", 50)),
        "sprint_speed": int(physical.get("pace", 50)),
        "shooting": int(tech.get("long_shots", tech.get("finishing", 50))),
        "finishing": int(tech.get("finishing", 50)),
        "passing": int(tech.get("passing", 50)),
        "vision": int(mental.get("vision", 50)),
        "crossing": int(tech.get("crossing", 50)),
        "dribbling": int(tech.get("dribbling", 50)),
        "ball_control": average([tech.get("first_touch"), tech.get("technique")]),
        "defending": average([tech.get("marking"), tech.get("tackling")]),
        "tackling": int(tech.get("tackling", 50)),
        "marking": int(tech.get("marking", 50)),
        "positioning": int(mental.get("positioning", 50)),
        "physical": average([physical.get("strength"), physical.get("stamina"), physical.get("jumping_reach")]),
        "strength": int(physical.get("strength", 50)),
        "stamina": int(physical.get("stamina", 50)),
        "agility": int(physical.get("agility", 50)),
        "composure": int(mental.get("composure", 50)),
        "work_rate": int(mental.get("work_rate", 50)),
        "goalkeeping": average([keeper.get("reflexes"), keeper.get("handling"), keeper.get("command_of_area")]) if is_goalkeeper else 8,
        "reflexes": int(keeper.get("reflexes", 50)) if is_goalkeeper else 8,
        "handling": int(keeper.get("handling", 50)) if is_goalkeeper else 8,
    }


def build() -> tuple[dict, dict]:
    staging = json.loads(STAGING_PATH.read_text(encoding="utf-8"))
    source_teams = [team for team in staging.get("teams", []) if str(team.get("club_id", "")) != "GIMCHEON_SANGMU"]
    source_ids = [str(team.get("club_id", "")) for team in source_teams]
    if any(not club_id for club_id in source_ids):
        raise ValueError("staging 구단 club_id 누락")
    if len(source_ids) != len(set(source_ids)):
        raise ValueError("staging 구단 club_id 중복")
    source_league_counts = Counter(str(team.get("league", "")).upper() for team in source_teams)
    if source_league_counts != Counter({"K1": 14, "K2": 14}):
        raise ValueError(f"2027 staging 리그 편성 오류: {dict(source_league_counts)} (K1 14 / K2 15 필요)")
    old_teams_doc = json.loads(OFFICIAL_TEAMS_PATH.read_text(encoding="utf-8"))
    old_teams = {str(team["club_id"]): dict(team) for team in old_teams_doc.get("teams", [])}
    existing_runtime_teams: dict[str, dict] = {}
    if OUTPUT_TEAMS_PATH.exists():
        existing_doc = json.loads(OUTPUT_TEAMS_PATH.read_text(encoding="utf-8"))
        existing_runtime_teams = {
            str(team["club_id"]): dict(team)
            for team in existing_doc.get("teams", [])
            if team.get("club_id")
        }
    teams = []
    team_id_map: dict[str, str] = {}
    for source_team in source_teams:
        source_id = str(source_team["club_id"])
        target_id = runtime_club_id(source_id)
        if target_id not in old_teams:
            if source_id == "GIMCHEON_SANGMU":
                old_teams[target_id] = {
                    "club_id": "GIMCHEON_SANGMU", "name": "김천상무", "short_name": "김천",
                    "city": "김천", "official_team_id": "K35",
                    "official_profile_url": "https://www.kleague.com/club/club.do?teamId=K35",
                    "official_player_directory_url": "https://www.kleague.com/player.do?teamId=K35&type=active",
                    "primary_color": None, "secondary_color": None, "accent_color": None,
                    "emblem_key": "kleague_K35", "team_type": "BALANCED",
                    "team_type_status": "WAITING_FOR_PLAYER_ATTRIBUTES",
                    "roster_verification_status": "FM27_FIRST_TEAM_SQUAD_LISTED_ATTRIBUTES_FALLBACK_APPLIED",
                    "official_roster_snapshot_status": "OFFICIAL_CLUB_DIRECTORY_AVAILABLE_2026_NOT_2027_CROSSCHECKED",
                    "is_test_data": False,
                }
            else:
                raise ValueError(f"기존 게임 구단 마스터에 없는 club_id: {source_id} -> {target_id}")
        if target_id in team_id_map.values():
            raise ValueError(f"구단 ID alias 충돌: {target_id}")
        team_id_map[source_id] = target_id
        team = dict(old_teams[target_id])
        # Preserve curated visual metadata from the existing runtime file.
        # Rebuilding the FM27 roster must not silently erase club colors or crest keys.
        existing_team = existing_runtime_teams.get(target_id, {})
        for visual_key in (
            "primary_color", "secondary_color", "accent_color", "emblem_key",
            "primary_color_season", "primary_color_basis",
        ):
            if existing_team.get(visual_key) not in (None, ""):
                team[visual_key] = existing_team[visual_key]
        team["league"] = str(source_team["league"])
        team["fm27_source_club_id"] = source_id
        team["fm27_club_url"] = source_team.get("club_url")
        team["data_source"] = "FM_BLOG_FM27_TEAM_ROSTER"
        team["season"] = int(staging.get("season", 2027))
        teams.append(team)

    if len(teams) != EXPECTED_RUNTIME_CLUB_COUNT or len(team_id_map) != EXPECTED_RUNTIME_CLUB_COUNT:
        raise ValueError(f"런타임 구단은 {EXPECTED_RUNTIME_CLUB_COUNT}개여야 합니다: {len(teams)}")
    runtime_league_counts = Counter(str(team.get("league", "")).upper() for team in teams)
    expected_runtime_leagues = Counter({"K1": 14, "K2": 14}) if EXPECTED_RUNTIME_CLUB_COUNT == 29 else source_league_counts
    if runtime_league_counts != expected_runtime_leagues:
        raise ValueError(f"런타임 K1/K2 편성 오류: {dict(runtime_league_counts)}")

    players = []
    used_numbers: dict[str, set[int]] = defaultdict(set)
    for source_team in source_teams:
        source_id = str(source_team["club_id"])
        club_id = team_id_map[source_id]
        source_players = source_team.get("players", [])
        reserved_numbers = [
            int(effective_shirt_number(player))
            for player in source_players
            if effective_shirt_number(player) not in (None, "")
        ]
        if len(reserved_numbers) != len(set(reserved_numbers)):
            raise ValueError(f"공식/명시 등번호 중복: {club_id}")
        reserved_number_set = set(reserved_numbers)
        for source_player in source_players:
            positions = [str(value) for value in source_player.get("positions", [])]
            position = runtime_position(positions)
            explicit_number = effective_shirt_number(source_player)
            if explicit_number not in (None, ""):
                shirt_number = int(explicit_number)
                shirt_status = shirt_number_status(source_player, explicit_number)
            else:
                shirt_number = next((
                    number for number in range(99, 69, -1)
                    if number not in reserved_number_set and number not in used_numbers[club_id]
                ), 0)
                if shirt_number == 0:
                    raise ValueError(f"등번호 임시 할당 범위를 초과했습니다: {club_id}")
                shirt_status = "TEMPORARY_AUTO_ASSIGNED"
            if shirt_number in used_numbers[club_id]:
                raise ValueError(f"구단 내 등번호 중복: {club_id} #{shirt_number}")
            used_numbers[club_id].add(shirt_number)

            ca = source_player.get("ca")
            pa = source_player.get("pa")
            display_name_ko = str(source_player.get("official_name_ko") or source_player.get("display_name_ko") or "").strip()
            if not display_name_ko or not re.search(r"[가-힣]", display_name_ko):
                raise ValueError(f"한글 표시명이 없는 선수: {source_player.get('player_id', source_player.get('fm_player_id', 'UNKNOWN'))}")
            english_name = str(source_player.get("english_name") or source_player.get("name", "")).strip()
            players.append({
                "player_id": source_player.get("player_id") or stable_player_id(club_id, source_player.get("fm_player_id"), english_name),
                "fm_player_id": source_player.get("fm_player_id"),
                "club_id": club_id,
                "name": display_name_ko,
                "display_name_ko": display_name_ko,
                "english_name": english_name,
                "name_status_ko": source_player.get("name_status_ko", "UNVERIFIED_KOREAN_DISPLAY_NAME"),
                "shirt_number": shirt_number,
                "shirt_number_status": shirt_status,
                "source_shirt_number": source_player.get("shirt_number"),
                "shirt_number_source_status": source_player.get("shirt_number_source_status"),
                "position": position,
                "fm_positions": positions,
                "role": "",
                "age": source_player.get("age"),
                "birth_date": source_player.get("birth_date"),
                "height_cm": source_player.get("height_cm"),
                "weight_kg": source_player.get("weight_kg"),
                "nationality": source_player.get("nationality"),
                "official_player_id": source_player.get("official_player_id"),
                "official_name_ko": source_player.get("official_name_ko"),
                "official_nationality_ko": source_player.get("official_nationality_ko"),
                "official_profile_url": source_player.get("official_profile_url"),
                "official_roster_url": source_player.get("official_roster_url"),
                "official_metadata_source": source_player.get("official_metadata_source"),
                "official_metadata_checked_at": source_player.get("official_metadata_checked_at"),
                "overall": None,
                "potential": pa,
                "fm_ca": ca,
                "fm_pa": pa,
                # Preserve every original FM attribute group; `stats` remains transitional for existing Godot consumers.
                "source_attributes": {
                    "technical": dict(source_player.get("technical") or {}),
                    "mental": dict(source_player.get("mental") or {}),
                    "physical": dict(source_player.get("physical") or {}),
                    "goalkeeping": dict(source_player.get("goalkeeping") or {}),
                },
                "attribute_source": source_player.get("source", "FM Blog FM27 player profile"),
                "attribute_source_url": source_player.get("profile_url"),
                "attribute_verification_status": source_player.get("verification_status"),
                "attribute_scale": source_player.get("attribute_scale", "FM Blog 1-99"),
                "stats": runtime_stats(source_player),
                "fm_attribute_scale": source_player.get("attribute_scale", "FM Blog 1-99"),
                "fm_verification_status": source_player.get("verification_status"),
                "fm_profile_url": source_player.get("profile_url"),
                "data_source": "FM_BLOG_FM27",
                "is_real_player": True,
            })

    expected_real_player_count = sum(len(team.get("players", [])) for team in source_teams)
    if len(players) != expected_real_player_count:
        raise ValueError("런타임 실제 선수 수가 김천 상무 제외 staging 선수 수와 일치하지 않습니다.")
    real_player_count = len(players)

    # Paju unfilled roster slots live separately from the real-player master CSV.
    temporary_doc = json.loads(TEMP_PLACEHOLDERS_PATH.read_text(encoding="utf-8")) if TEMP_PLACEHOLDERS_PATH.exists() else {"players": [], "summary": {"player_rows": 0}}
    temporary_players = [dict(player) for player in temporary_doc.get("players", [])]
    expected_temporary_count = int(temporary_doc.get("summary", {}).get("player_rows", len(temporary_players)))
    if len(temporary_players) != expected_temporary_count:
        raise ValueError("임시 선수 파일 summary와 실제 선수 수가 일치하지 않습니다.")
    known_player_ids = {str(player["player_id"]) for player in players}
    runtime_club_ids = set(team_id_map.values())
    for temporary_player in temporary_players:
        player_id = str(temporary_player.get("player_id", ""))
        if not player_id or player_id in known_player_ids:
            raise ValueError(f"임시 선수 player_id 누락 또는 중복: {player_id!r}")
        if temporary_player.get("club_id") != "PAJU_FRONTIER" or temporary_player.get("club_id") not in runtime_club_ids:
            raise ValueError(f"임시 선수 구단이 올바르지 않습니다: {player_id}")
        if temporary_player.get("is_real_player") is not False:
            raise ValueError(f"임시 선수에 is_real_player=false가 설정되지 않았습니다: {player_id}")
        if temporary_player.get("data_source") != "SYNTHETIC_POSITION_AVERAGE_PLACEHOLDER":
            raise ValueError(f"임시 선수 data_source가 올바르지 않습니다: {player_id}")
        if temporary_player.get("placeholder_status") != "AWAITING_INDIVIDUAL_PLAYER_DATA":
            raise ValueError(f"임시 선수 상태가 올바르지 않습니다: {player_id}")
        known_player_ids.add(player_id)
    players.extend(temporary_players)
    if len({player["player_id"] for player in players}) != len(players):
        raise ValueError("FM27 player_id 중복")

    assign_stable_native_ids(players)
    if len({player["native_id"] for player in players}) != len(players):
        raise ValueError("Open Football native_id 중복")

    team_doc = {
        "schema_version": "1.0",
        "data_type": "WORLD_STRIKER_FM27_RUNTIME_TEAMS",
        "season": int(staging.get("season", 2027)),
        "teams": teams,
        "summary": {"team_count": len(teams), "league_counts": {
            league: sum(team["league"] == league for team in teams) for league in ("K1", "K2")
        }},
    }
    player_doc = {
        "schema_version": "1.1",
        "data_type": "WORLD_STRIKER_FM27_RUNTIME_PLAYERS",
        "data_contract": "FC_SIM_CANONICAL_SOURCE_ATTRIBUTES_WITH_OPEN_FOOTBALL_NATIVE_MAPPING",
        "season": int(staging.get("season", 2027)),
        "players": players,
        "summary": {
            "player_rows": len(players),
            "real_player_rows": real_player_count,
            "synthetic_placeholder_rows": len(temporary_players),
            "source_attribute_groups_preserved": ["technical", "mental", "physical", "goalkeeping"],
            "players_with_source_attributes": len(players),
            "source_attribute_mapping_ready": True,
            "shirt_number_temporary": sum(
                player["shirt_number_status"] == "TEMPORARY_AUTO_ASSIGNED" for player in players
            ),
            "shirt_number_from_master_csv": sum(
                player["shirt_number_status"] == "FM27_MASTER_CSV" for player in players
            ),
            "official_profile_metadata_matches": sum(
                bool(player.get("official_player_id")) for player in players
            ),
            "official_roster_metadata_matches": sum(
                player["shirt_number_status"] == "OFFICIAL_KLEAGUE_ROSTER_2026_NOT_2027_CONFIRMED" for player in players
            ),
            "player_ids_persisted": sum(bool(player.get("player_id")) for player in players),
            "position_average_profiles_recomputed": sum(player.get("attribute_verification_status") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES" for player in players),
            "position_average_attribute_cells_recomputed": sum(sum(len(group) for group in (player.get("source_attributes") or {}).values() if isinstance(group, dict)) for player in players if player.get("attribute_verification_status") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES"),
            "players_with_nationality": sum(bool(player.get("nationality")) for player in players),
            "players_with_birth_date": sum(bool(player.get("birth_date")) for player in players),
            "players_with_height": sum(player.get("height_cm") is not None for player in players),
            "players_with_weight": sum(player.get("weight_kg") is not None for player in players),
        },
    }
    return team_doc, player_doc


def backup_existing_runtime_database() -> list[str]:
    """Preserve the currently shipped runtime DB once before promoting the native-mapped schema."""
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    backups: list[str] = []
    for source in (OUTPUT_PLAYERS_PATH, OUTPUT_TEAMS_PATH):
        if source.exists():
            target = BACKUP_DIR / f"{source.stem}_{BACKUP_SUFFIX}{source.suffix}"
            if not target.exists():
                shutil.copy2(source, target)
            backups.append(str(target.relative_to(ROOT)))
    return backups


def main() -> None:
    backups = backup_existing_runtime_database()
    team_doc, player_doc = build()
    OUTPUT_TEAMS_PATH.write_text(json.dumps(team_doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    OUTPUT_PLAYERS_PATH.write_text(json.dumps(player_doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "teams": team_doc["summary"],
        "players": player_doc["summary"],
        "outputs": [str(OUTPUT_TEAMS_PATH.relative_to(ROOT)), str(OUTPUT_PLAYERS_PATH.relative_to(ROOT))],
        "backups": backups,
        "source_attribute_groups_preserved": ["technical", "mental", "physical", "goalkeeping"],
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Convert the editable FM27 K League CSV files into the canonical nested JSON.

Editable sources:
  data/k_league_2027/fm27_korea_league_players.csv
  data/k_league_2027/fm27_korea_league_club_leagues.csv

The club-league file is authoritative for promotion/relegation. Change one row
per club there; player attributes and player IDs remain untouched.
"""
from __future__ import annotations

import argparse
import csv
import json
import re
from urllib.parse import parse_qs, urlparse
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA_DIR = ROOT / "data/k_league_2027"
DEFAULT_CSV = DATA_DIR / "fm27_korea_league_players.csv"
DEFAULT_LEAGUE_CSV = DATA_DIR / "fm27_korea_league_club_leagues.csv"
DEFAULT_JSON = DATA_DIR / "fm27_korea_league_squad_staging.json"

GROUPS = {
    "technical": ["crossing", "dribbling", "finishing", "first_touch", "heading", "long_shots", "marking", "passing", "tackling", "technique", "corners", "free_kick_taking", "long_throws", "penalty_taking"],
    "mental": ["aggression", "anticipation", "bravery", "composure", "concentration", "decisions", "determination", "flair", "leadership", "off_the_ball", "positioning", "teamwork", "vision", "work_rate"],
    "physical": ["acceleration", "agility", "balance", "jumping_reach", "natural_fitness", "pace", "stamina", "strength"],
    "goalkeeping": ["aerial_reach", "command_of_area", "communication", "eccentricity", "handling", "kicking", "one_on_ones", "reflexes", "rushing_out", "punching", "throwing"],
}
META = ["club_id", "club_name", "league", "fm_player_id", "name", "shirt_number", "runtime_shirt_number", "runtime_shirt_number_status", "shirt_number_source_status", "age", "nationality", "positions", "ca", "pa", "height_cm", "birth_date", "weight_kg", "official_player_id", "official_name_ko", "official_nationality_ko", "official_profile_url", "official_metadata_source", "official_metadata_checked_at", "official_roster_url", "player_id", "english_name", "display_name_ko", "name_status_ko", "profile_url", "source", "verification_status", "profile_notes", "birth_date_source"]
ALL_ATTRS = [(group, key) for group, keys in GROUPS.items() for key in keys]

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


def stable_player_id(club_id: str, fm_player_id: str | None, name: str) -> str:
    if fm_player_id:
        return str(fm_player_id)
    tokens = re.findall(r"[a-z0-9]+", name.casefold())
    slug = re.sub(r"[^A-Z0-9]+", "_", " ".join(sorted(tokens)).upper()).strip("_")
    return f"{CLUB_ID_ALIASES.get(club_id, club_id)}_{slug or 'UNKNOWN_PLAYER'}"


def read_csv(path: Path) -> list[dict[str, str]]:
    if not path.exists():
        raise FileNotFoundError(f"입력 파일이 없습니다: {path}")
    with path.open(encoding="utf-8-sig", newline="") as handle:
        return [{(key or "").strip(): (value or "").strip() for key, value in row.items()} for row in csv.DictReader(handle)]


def position_group(positions: str) -> str:
    values = {value.strip().upper() for value in positions.split("|") if value.strip()}
    if not values:
        return "GENERAL"
    if "GK" in values:
        return "GK"
    if "ST" in values:
        return "ST"
    if values.intersection({"DC", "DL", "DR", "WBL", "WBR", "SW"}):
        return "DEF"
    if values.intersection({"DM", "MC"}):
        return "MID"
    if values.intersection({"AMC", "AMR", "AML", "ML", "MR"}):
        return "ATT"
    return "OUT"


def number(value: str | None, field: str, row_num: int) -> int | None:
    if value is None or value.strip() == "":
        return None
    try:
        parsed = int(float(value))
    except ValueError as exc:
        raise ValueError(f"CSV row {row_num}: {field} must be numeric: {value!r}") from exc
    if not 1 <= parsed <= 99:
        raise ValueError(f"CSV row {row_num}: {field} outside 1..99: {parsed}")
    return parsed


def load_club_leagues(path: Path, base: dict) -> dict[str, dict[str, str]]:
    rows = read_csv(path)
    mapping: dict[str, dict[str, str]] = {}
    for row_num, row in enumerate(rows, 2):
        club_id = row.get("club_id", "")
        league = row.get("league", "").upper()
        if not club_id or club_id in mapping:
            raise ValueError(f"구단 리그 CSV {row_num}행: club_id 누락 또는 중복: {club_id!r}")
        if league not in {"K1", "K2"}:
            raise ValueError(f"구단 리그 CSV {row_num}행: league는 K1 또는 K2여야 합니다: {league!r}")
        mapping[club_id] = {"club_name": row.get("club_name", ""), "league": league}

    known = {str(team["club_id"]): team for team in base.get("teams", [])}
    missing = sorted(set(known) - set(mapping))
    unknown = sorted(set(mapping) - set(known))
    if missing or unknown:
        raise ValueError(f"구단 리그 CSV 구단 불일치. 누락={missing}, 미등록={unknown}")
    for club_id, item in mapping.items():
        expected_name = str(known[club_id].get("club_name", "")).strip()
        if item["club_name"] and expected_name and item["club_name"] != expected_name:
            raise ValueError(f"구단명 불일치: {club_id}: {item['club_name']} != {expected_name}")
    return mapping


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, default=DEFAULT_CSV)
    parser.add_argument("--leagues", type=Path, default=DEFAULT_LEAGUE_CSV)
    parser.add_argument("--output", type=Path, default=DEFAULT_JSON)
    args = parser.parse_args()

    with DEFAULT_JSON.open(encoding="utf-8") as handle:
        base = json.load(handle)
    club_leagues = load_club_leagues(args.leagues, base)
    rows = read_csv(args.input)
    if not rows:
        raise SystemExit("선수 CSV가 비어 있습니다.")

    seen: set[tuple[str, str]] = set()
    seen_player_ids: set[str] = set()
    for row_num, row in enumerate(rows, 2):
        club_id = row.get("club_id", "")
        player_key = row.get("fm_player_id", "") or row.get("name", "")
        key = (club_id, player_key)
        if not all(key) or key in seen:
            raise SystemExit(f"선수 CSV {row_num}행: 선수 키 누락 또는 중복 {key}")
        if not row.get("name", "").strip():
            raise SystemExit(f"선수 CSV {row_num}행: 선수명이 비어 있습니다.")
        if club_id not in club_leagues:
            raise SystemExit(f"선수 CSV {row_num}행: 등록되지 않은 구단 {club_id}")
        seen.add(key)
        generated_persistent_id = stable_player_id(
            club_id, row.get("fm_player_id") or None, row.get("name", "")
        )
        persistent_id = row.get("player_id", "") or generated_persistent_id
        if not persistent_id:
            raise SystemExit(f"선수 CSV {row_num}행: player_id를 생성할 수 없음")
        if persistent_id in seen_player_ids:
            raise SystemExit(f"선수 CSV {row_num}행: player_id 중복 {persistent_id}")
        seen_player_ids.add(persistent_id)

    # Position-group means use only attributes read from individual FM Blog profiles.
    totals: dict[tuple[str, str, str], list[int]] = defaultdict(lambda: [0, 0])
    for row in rows:
        if row.get("verification_status", "") != "PROFILE_OPENED_ATTRIBUTES_READ":
            continue
        group = position_group(row.get("positions", ""))
        for attribute_group, key in ALL_ATTRS:
            value = number(row.get(f"{attribute_group}_{key}"), f"{attribute_group}_{key}", 0)
            if value is not None:
                totals[(group, attribute_group, key)][0] += value
                totals[(group, attribute_group, key)][1] += 1

    players_by_club: dict[str, list[dict]] = defaultdict(list)
    for row_num, row in enumerate(rows, 2):
        club_id = row["club_id"]
        player = {key: (row.get(key, "").strip() or None) for key in META}
        player["english_name"] = player.get("english_name") or player.get("name")
        player["display_name_ko"] = player.get("official_name_ko") or player.get("display_name_ko")
        if not player["display_name_ko"] or not re.search(r"[가-힣]", str(player["display_name_ko"])):
            raise SystemExit(f"CSV row {row_num}: Korean display_name_ko is required")
        player["name"] = player["display_name_ko"]
        player["player_id"] = player.get("player_id") or stable_player_id(
            club_id, player.get("fm_player_id"), str(player.get("english_name") or player.get("name") or "")
        )
        player["club_name"] = club_leagues[club_id]["club_name"]
        player["league"] = club_leagues[club_id]["league"]
        player["positions"] = [value.strip() for value in (row.get("positions") or "").split("|") if value.strip()]
        for key in ("shirt_number", "runtime_shirt_number", "age", "ca", "pa", "height_cm", "weight_kg"):
            value = player.get(key)
            player[key] = int(value) if value not in (None, "") else None
        for number_key in ("shirt_number", "runtime_shirt_number"):
            if player[number_key] is not None and not 1 <= player[number_key] <= 99:
                raise SystemExit(f"CSV row {row_num}: {number_key} must be within 1..99")
        player["attribute_scale"] = "FM Blog 1-99"
        if player.get("birth_date"):
            try:
                from datetime import date
                date.fromisoformat(str(player["birth_date"]))
            except ValueError as exc:
                raise SystemExit(f"CSV row {row_num}: birth_date must use YYYY-MM-DD") from exc
        if player.get("official_player_id"):
            official_url = str(player.get("official_profile_url") or "")
            query = parse_qs(urlparse(official_url).query)
            # K League portal profiles use playerDetailInfo; older/imported
            # sources may use playerId. Compare the parsed value exactly.
            profile_ids = {
                value
                for key in ("playerId", "playerDetailInfo")
                for value in query.get(key, [])
            }
            if profile_ids and str(player["official_player_id"]) not in profile_ids:
                raise SystemExit(f"CSV row {row_num}: official profile URL/ID mismatch")
            # Some clubs publish the player's birth-date profile on their own
            # site (for example, pro_view.php?p_idx=...), while the K League
            # player ID is recorded separately in official_player_id. In that
            # case the club-profile URL has a different ID namespace, so only
            # compare IDs when the URL actually carries a K League player ID.
            parsed_url = urlparse(official_url)
            if parsed_url.scheme not in {"http", "https"} or not parsed_url.netloc:
                raise SystemExit(f"CSV row {row_num}: official profile URL is invalid")
            if not player.get("official_metadata_source") or not player.get("official_metadata_checked_at"):
                raise SystemExit(f"CSV row {row_num}: official metadata source/date missing")

        estimated: list[str] = []
        is_position_average_profile = (
            row.get("verification_status", "") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES"
        )
        for group, keys in GROUPS.items():
            if group == "goalkeeping" and "GK" not in player["positions"]:
                player[group] = None
                continue
            values: dict[str, int] = {}
            for key in keys:
                value = number(row.get(f"{group}_{key}"), f"{group}_{key}", row_num)
                if value is None:
                    position = position_group(row.get("positions", ""))
                    if position == "GENERAL":
                        value = 55
                    else:
                        total, count = totals.get((position, group, key), (0, 0))
                        if count == 0:
                            raise SystemExit(f"CSV row {row_num}: missing verified mean for {position}.{group}.{key}")
                        value = round(total / count)
                    estimated.append(f"{group}.{key}")
                elif is_position_average_profile:
                    # Keep the explicitly age-adjusted positional-average value from the editable master CSV.
                    estimated.append(f"{group}.{key}")
                values[key] = value
            player[group] = values

        if estimated:
            player["attribute_estimated_fields"] = estimated
            expected = sum(len(keys) for group, keys in GROUPS.items() if group != "goalkeeping" or "GK" in player["positions"])
            if len(estimated) == expected:
                player["verification_status"] = "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES"
            else:
                player["verification_status"] = "PARTIAL_PROFILE_WITH_POSITION_AVERAGE_FALLBACK"
            note_prefix = (
                "Age-adjusted positional-average values loaded from the master CSV: "
                if is_position_average_profile
                else "Missing CSV attributes filled from source-verified positional-group means: "
            )
            note = note_prefix + ", ".join(estimated)
            player["profile_notes"] = ((player.get("profile_notes") or "") + " " + note).strip()
        players_by_club[club_id].append(player)

    teams = base.get("teams", [])
    if {str(team["club_id"]) for team in teams} != set(players_by_club):
        raise SystemExit("선수 CSV의 구단 목록과 JSON 구단 마스터가 일치하지 않습니다.")
    for team in teams:
        club_id = str(team["club_id"])
        team["league"] = club_leagues[club_id]["league"]
        team["players"] = players_by_club[club_id]
        team["attribute_complete_profiles"] = len(team["players"])
        team["attribute_source_verified_profiles"] = sum(p.get("verification_status") == "PROFILE_OPENED_ATTRIBUTES_READ" for p in team["players"])
        team["attribute_estimated_profiles"] = sum(p.get("verification_status") in {"ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES", "PARTIAL_PROFILE_WITH_POSITION_AVERAGE_FALLBACK"} for p in team["players"])
        team["collection_status"] = "COMPLETE"

    all_players = [player for team in teams for player in team["players"]]
    base["summary"].update({
        "teams_started": len(teams),
        "teams_complete": len(teams),
        "player_rows": len(all_players),
        "attribute_complete_profiles": len(all_players),
        "teams_completed": len(teams),
        "teams_in_progress": 0,
        "players_in_completed_teams": len(all_players),
        "attribute_source_verified_profiles": sum(p.get("verification_status") == "PROFILE_OPENED_ATTRIBUTES_READ" for p in all_players),
        "attribute_estimated_profiles": sum(p.get("verification_status") in {"ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES", "PARTIAL_PROFILE_WITH_POSITION_AVERAGE_FALLBACK"} for p in all_players),
        "position_average_profiles_recomputed": sum(p.get("verification_status") == "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES" for p in all_players),
        "position_average_attribute_cells_recomputed": sum(len(p.get("attribute_estimated_fields", [])) for p in all_players),
        "players_with_nationality": sum(bool(p.get("nationality")) for p in all_players),
        "players_with_birth_date": sum(bool(p.get("birth_date")) for p in all_players),
        "players_with_height": sum(p.get("height_cm") is not None for p in all_players),
        "players_with_weight": sum(p.get("weight_kg") is not None for p in all_players),
        "player_ids_persisted": sum(bool(p.get("player_id")) for p in all_players),
        "official_profile_metadata_matches": sum(bool(p.get("official_player_id")) for p in all_players),
        "teams_in_progress_count": 0,
    })
    base["leagues_in_scope"] = ["K1", "K2"]
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(base, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Converted {len(all_players)} players across {len(teams)} clubs -> {args.output}")
    print(json.dumps(base["summary"], ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

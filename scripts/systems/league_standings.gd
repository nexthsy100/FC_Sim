extends Node
## FC_Sim standings adapter. Match scores come from completed PlayerCareerStats records.

var load_error := ""

func get_table(season: int, competition_id: String) -> Array[Dictionary]:
	if not PlayerCareerStats.loaded or not TestDatabase.loaded:
		load_error = "순위표 계산에 필요한 선수 경기 기록/구단 DB가 준비되지 않았습니다."
		return []
	var records: Array[Dictionary] = []
	for value in PlayerCareerStats.matches.values():
		if value is Dictionary:
			records.append(value)
	return build_table_from_matches(season, competition_id, records)

func build_table_from_matches(season: int, competition_id: String,
		match_records: Array) -> Array[Dictionary]:
	load_error = ""
	var league := competition_id.strip_edges().to_upper()
	if season <= 0 or league not in ["K1", "K2"] or not TestDatabase.loaded:
		load_error = "유효한 시즌과 K1/K2 대회 및 구단 DB가 필요합니다."
		return []
	var table: Dictionary = {}
	for club_id in TestDatabase.get_team_ids(league):
		var team := TestDatabase.get_team(club_id)
		table[club_id] = {
			"club_id": club_id, "club_name": str(team.get("name", club_id)),
			"league": league, "season": season,
			"played": 0, "won": 0, "drawn": 0, "lost": 0,
			"goals_for": 0, "goals_against": 0, "goal_difference": 0,
			"points": 0
		}
	for raw in match_records:
		if not raw is Dictionary or int(raw.get("season", 0)) != season:
			continue
		var home_id := str(raw.get("home_club_id", ""))
		var away_id := str(raw.get("away_club_id", ""))
		if not table.has(home_id) or not table.has(away_id) or home_id == away_id:
			continue
		if not raw.has("home_score") or not raw.has("away_score"):
			continue
		var home_score := int(raw.get("home_score", 0))
		var away_score := int(raw.get("away_score", 0))
		if home_score < 0 or away_score < 0:
			continue
		var home: Dictionary = table[home_id]
		var away: Dictionary = table[away_id]
		home["played"] += 1
		away["played"] += 1
		home["goals_for"] += home_score
		home["goals_against"] += away_score
		away["goals_for"] += away_score
		away["goals_against"] += home_score
		if home_score > away_score:
			home["won"] += 1
			home["points"] += 3
			away["lost"] += 1
		elif home_score < away_score:
			away["won"] += 1
			away["points"] += 3
			home["lost"] += 1
		else:
			home["drawn"] += 1
			away["drawn"] += 1
			home["points"] += 1
			away["points"] += 1
		table[home_id] = home
		table[away_id] = away
	var result: Array[Dictionary] = []
	for row_value in table.values():
		var row: Dictionary = row_value
		row["goal_difference"] = int(row["goals_for"]) - int(row["goals_against"])
		result.append(row)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["points"]) != int(b["points"]):
			return int(a["points"]) > int(b["points"])
		if int(a["goal_difference"]) != int(b["goal_difference"]):
			return int(a["goal_difference"]) > int(b["goal_difference"])
		if int(a["goals_for"]) != int(b["goals_for"]):
			return int(a["goals_for"]) > int(b["goals_for"])
		if int(a["won"]) != int(b["won"]):
			return int(a["won"]) > int(b["won"])
		return str(a["club_name"]) < str(b["club_name"])
	)
	for index in range(result.size()):
		result[index]["position"] = index + 1
	print("[LeagueStandings] TABLE_BUILT season=", season, " competition=", league,
		" clubs=", result.size(), " matches_in_table=", _count_played(result))
	return result

func _count_played(rows: Array[Dictionary]) -> int:
	var total := 0
	for row in rows:
		total += int(row.get("played", 0))
	return int(total / 2)

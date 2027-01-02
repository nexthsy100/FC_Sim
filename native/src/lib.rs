#[cfg(test)]
mod fm_position_mapping_tests {
    use super::native_position_from_fm_code;
    use super::native_tactic_from_team;
    use open_football_core::PlayerPositionType;
    use open_football_core::club::team::tactics::MatchTacticType;

    #[test]
    fn fixture_metadata_includes_the_career_player_from_player_state_payload() {
        use super::build_player_metadata_json_with_extra;

        let career_id = 4_294_110_591_u32;
        let metadata = build_player_metadata_json_with_extra(
            &[career_id],
            Some(&serde_json::json!({
                "native_id": career_id,
                "name": "Season Test Career Player",
                "club_id": "SUWON_BLUEWINGS",
                "position": "MF",
                "position_code": "AMC",
                "fm_positions": ["AMC", "AMR"],
                "fm_position_levels": {"AMC": 20, "AMR": 16},
                "height_cm": 188,
                "weight_kg": 78
            })),
        ).expect("career-created player metadata must be included in fixture results");
        let rows: serde_json::Value = serde_json::from_str(&metadata).expect("metadata JSON parses");
        assert_eq!(rows.as_array().expect("metadata array").len(), 1);
        assert_eq!(rows[0]["native_id"].as_u64(), Some(u64::from(career_id)));
        assert_eq!(rows[0]["club_id"].as_str(), Some("SUWON_BLUEWINGS"));
        assert_eq!(rows[0]["position_code"].as_str(), Some("AMC"));
        assert_eq!(rows[0]["fm_positions"][0].as_str(), Some("AMC"));
        assert_eq!(rows[0]["fm_position_levels"]["AMR"].as_u64(), Some(16));
        assert_eq!(rows[0]["height_cm"].as_u64(), Some(188));
        assert_eq!(rows[0]["weight_kg"].as_u64(), Some(78));
    }

    #[test]
    fn career_player_force_selection_flag_is_scoped_to_career_rows() {
        use super::{build_fm_player_for_selection, KLEAGUE_PLAYERS_JSON};

        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let real_row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("a source-attribute player exists")
            .clone();

        let real_player = build_fm_player_for_selection(&real_row, &serde_json::json!({}))
            .expect("ordinary runtime player builds");
        assert!(!real_player.is_force_match_selection,
            "ordinary roster players must not receive the career-only pin");

        let mut career_row = real_row;
        career_row["is_career_player"] = serde_json::Value::Bool(true);
        let career_player = build_fm_player_for_selection(&career_row, &serde_json::json!({}))
            .expect("career-marked player builds");
        assert!(career_player.is_force_match_selection,
            "career player must use Open Football's competitive selection pin");
    }

    #[test]
    fn maps_all_twenty_two_open_football_detailed_positions() {
        use PlayerPositionType::*;
        let cases = [
            ("GK", Goalkeeper), ("SW", Sweeper), ("DL", DefenderLeft),
            ("DCL", DefenderCenterLeft), ("DC", DefenderCenter),
            ("DCR", DefenderCenterRight), ("DR", DefenderRight),
            ("DM", DefensiveMidfielder), ("ML", MidfielderLeft),
            ("MCL", MidfielderCenterLeft), ("MC", MidfielderCenter),
            ("MCR", MidfielderCenterRight), ("MR", MidfielderRight),
            ("AML", AttackingMidfielderLeft), ("AMC", AttackingMidfielderCenter),
            ("AMR", AttackingMidfielderRight), ("WL", WingbackLeft),
            ("WR", WingbackRight), ("ST", Striker), ("FL", ForwardLeft),
            ("FC", ForwardCenter), ("FR", ForwardRight),
        ];
        for (code, expected) in cases {
            assert_eq!(native_position_from_fm_code(code), Some(expected), "{code}");
        }
        assert_eq!(native_position_from_fm_code("WBL"), Some(WingbackLeft));
        assert_eq!(native_position_from_fm_code("WBR"), Some(WingbackRight));
        assert_eq!(native_position_from_fm_code("OLD_ROLE"), None);
    }

    #[test]
    fn open_football_position_weights_return_the_full_skill_vector() {
        use open_football_core::PositionWeights;
        let weights = PositionWeights::for_position(PlayerPositionType::DefenderCenter);
        assert_eq!(weights.len(), 37);
        assert!(weights[6] > 1.0, "central defenders prioritize heading");
        assert!(weights[31] > 1.0, "central defenders prioritize jumping");
        assert_eq!(weights[36], 0.0, "match readiness is not an ability skill");
    }

    #[test]
    fn saved_body_attribute_snapshot_cannot_override_current_career_measurements() {
        use super::build_fm_player_for_selection;
        let player_doc: serde_json::Value = serde_json::from_str(super::KLEAGUE_PLAYERS_JSON)
            .expect("runtime player DB parses");
        let mut row = player_doc["players"].as_array().unwrap().iter()
            .find(|row| row.get("source_attributes").is_some())
            .expect("source-attribute player exists").clone();
        row["is_career_player"] = serde_json::json!(true);
        row["height_cm"] = serde_json::json!(200.0);
        row["weight_kg"] = serde_json::json!(110.0);
        let native_id = row.get("native_id").and_then(super::json_number_to_u64_exact)
            .expect("runtime player native id");
        let states = serde_json::json!({
            (native_id.to_string()): {
                "of_player_attributes": {
                    "height": 190,
                    "weight": 95,
                    "condition": 9000,
                    "fitness": 9000
                }
            }
        });
        let player = build_fm_player_for_selection(&row, &states)
            .expect("career player restores saved attributes");
        assert_eq!(player.player_attributes.height, 200,
            "current career profile height must override stale Open Football snapshot");
        assert_eq!(player.player_attributes.weight, 110,
            "current career profile weight must override stale Open Football snapshot");
        assert_eq!(player.player_attributes.condition, 9000,
            "unrelated saved physical attributes must still restore");
        assert_eq!(player.player_attributes.fitness, 9000,
            "unrelated saved physical attributes must still restore");
    }

    #[test]
    fn restores_career_player_detailed_position_levels_and_body_measurements() {
        use super::build_fm_player_for_selection;
        let player_doc: serde_json::Value = serde_json::from_str(super::KLEAGUE_PLAYERS_JSON)
            .expect("runtime player DB parses");
        let mut row = player_doc["players"].as_array().unwrap().iter()
            .find(|row| row.get("position").and_then(|value| value.as_str()) == Some("MF")
                && row.get("source_attributes").is_some())
            .expect("midfielder source profile exists").clone();
        row["is_career_player"] = serde_json::json!(true);
        row["position"] = serde_json::json!("MF");
        row["fm_positions"] = serde_json::json!(["AMC", "AMR"]);
        row["fm_position_levels"] = serde_json::json!({"AMC": 20, "AMR": 16});
        row["height_cm"] = serde_json::json!(191);
        row["weight_kg"] = serde_json::json!(82);
        let player = build_fm_player_for_selection(&row, &serde_json::json!({}))
            .expect("career player builds with detailed positions and body data");
        assert_eq!(player.player_attributes.height, 191);
        assert_eq!(player.player_attributes.weight, 82);
        assert!(player.positions.positions.iter().any(|entry|
            entry.position == PlayerPositionType::AttackingMidfielderCenter && entry.level == 20));
        assert!(player.positions.positions.iter().any(|entry|
            entry.position == PlayerPositionType::AttackingMidfielderRight && entry.level == 16));
    }

    #[test]
    fn career_player_body_attribute_float_values_survive_native_roster_injection() {
        use super::{build_kleague_squad_with_states_and_players, KLEAGUE_PLAYERS_JSON};
        use chrono::NaiveDate;

        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let source = player_doc["players"].as_array().unwrap().iter()
            .find(|row| row.get("club_id").and_then(|v| v.as_str()) == Some("SUWON_BLUEWINGS")
                && row.get("source_attributes").is_some()
                && row.get("position").and_then(|v| v.as_str()) != Some("GK"))
            .expect("Suwon outfield source profile exists");

        // Godot's JSON bridge can serialize integral Variant values as 200.0/110.0.
        // This exercises the exact __career_player payload -> roster row -> Player path.
        let career = serde_json::json!({
            "native_id": 4_294_110_591_u32,
            "club_id": "SUWON_BLUEWINGS",
            "name": "Body Measurement Integration Test",
            "position": "FW",
            "position_code": "ST",
            "fm_positions": ["ST"],
            "fm_position_levels": {"ST": 20},
            "height_cm": 200.0,
            "weight_kg": 110.0,
            "age": 18.0,
            "shirt_number": 99.0,
            "source_attributes": source["source_attributes"].clone()
        });
        let states = serde_json::json!({"__career_player": career});
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).unwrap();
        let (_, players) = build_kleague_squad_with_states_and_players(
            "SUWON_BLUEWINGS", 1, date, &states
        ).expect("career player roster injection succeeds");
        let player = players.get(&4_294_110_591_u32)
            .expect("career player is hydrated into native Open Football roster");
        assert_eq!(player.player_attributes.height, 200,
            "native Player must retain 200cm from an integral floating JSON number");
        assert_eq!(player.player_attributes.weight, 110,
            "native Player must retain 110kg from an integral floating JSON number");
    }

    #[test]
    fn career_player_body_attributes_reach_open_football_match_player_snapshot() {
        use super::{build_kleague_squad_with_states_and_players, KLEAGUE_PLAYERS_JSON};
        use chrono::NaiveDate;
        use open_football_core::r#match::MatchPlayer;

        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let source = player_doc["players"].as_array().unwrap().iter()
            .find(|row| row.get("club_id").and_then(|v| v.as_str()) == Some("SUWON_BLUEWINGS")
                && row.get("source_attributes").is_some()
                && row.get("position").and_then(|v| v.as_str()) != Some("GK"))
            .expect("Suwon outfield source profile exists");
        let career = serde_json::json!({
            "native_id": 4_294_110_591_u32,
            "club_id": "SUWON_BLUEWINGS",
            "name": "Match Snapshot Body Test",
            "position": "FW",
            "position_code": "ST",
            "fm_positions": ["ST"],
            "fm_position_levels": {"ST": 20},
            "height_cm": 200.0,
            "weight_kg": 110.0,
            "age": 18.0,
            "shirt_number": 99.0,
            "source_attributes": source["source_attributes"].clone()
        });
        let states = serde_json::json!({
            "__career_player": career,
            "4294110591": {
                "of_player_skills": {
                    "physical": {
                        "acceleration": 12.34,
                        "agility": 13.45,
                        "balance": 14.56,
                        "jumping": 15.67,
                        "strength": 16.78
                    },
                    "technical": {"heading": 17.89}
                }
            }
        });
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).unwrap();
        let (_, players) = build_kleague_squad_with_states_and_players(
            "SUWON_BLUEWINGS", 1, date, &states
        ).expect("career player roster injection succeeds");
        let player = players.get(&4_294_110_591_u32)
            .expect("career player exists in native match roster");

        // This is the exact Player -> MatchPlayer conversion used by the match engine.
        // The saved of_player_skills are the body-edit-adjusted career skills.
        // No match clock is advanced and no simulation is started.
        assert!((player.skills.physical.acceleration - 12.34).abs() < 0.0001);
        assert!((player.skills.physical.agility - 13.45).abs() < 0.0001);
        assert!((player.skills.physical.balance - 14.56).abs() < 0.0001);
        assert!((player.skills.physical.jumping - 15.67).abs() < 0.0001);
        assert!((player.skills.physical.strength - 16.78).abs() < 0.0001);
        assert!((player.skills.technical.heading - 17.89).abs() < 0.0001);
        let match_player = MatchPlayer::from_player(
            1, player, PlayerPositionType::Striker, false, None
        );
        assert_eq!(match_player.player_attributes.height, 200);
        assert_eq!(match_player.player_attributes.weight, 110);
        assert!((match_player.skills.physical.acceleration - 12.34).abs() < 0.0001);
        assert!((match_player.skills.physical.agility - 13.45).abs() < 0.0001);
        assert!((match_player.skills.physical.balance - 14.56).abs() < 0.0001);
        assert!((match_player.skills.physical.jumping - 15.67).abs() < 0.0001);
        assert!((match_player.skills.physical.strength - 16.78).abs() < 0.0001);
        assert!((match_player.skills.technical.heading - 17.89).abs() < 0.0001);

        // The match engine does not calculate aerial reach from centimetres
        // directly: the body-adjusted jumping skill is the decision input.
        // Pin that the actual MatchPlayer reach rule consumes that skill.
        use open_football_core::r#match::engine::ball::ball::PlayerReach;
        let mut low_jumper = match_player.clone();
        low_jumper.skills.physical.jumping = 1.0;
        let mut high_jumper = match_player.clone();
        high_jumper.skills.physical.jumping = 20.0;
        let low_ceiling = PlayerReach::ceiling(&low_jumper, 0);
        let high_ceiling = PlayerReach::ceiling(&high_jumper, 0);
        assert!(
            high_ceiling > low_ceiling,
            "the live aerial reach ceiling must respond to body-adjusted jumping"
        );
    }

    #[test]
    fn body_attribute_source_values_map_to_open_football_native_skills() {
        use super::build_fm_skills;

        let row = serde_json::json!({
            "source_attributes": {
                "technical": {"heading": 73.0, "first_touch": 50.0, "passing": 50.0},
                "mental": {},
                "physical": {
                    "acceleration": 58.0,
                    "agility": 61.0,
                    "balance": 64.0,
                    "jumping_reach": 69.0,
                    "natural_fitness": 50.0,
                    "pace": 50.0,
                    "stamina": 50.0,
                    "strength": 77.0
                },
                "goalkeeping": {"aerial_reach": 68.0}
            }
        });
        let skills = build_fm_skills(&row);
        let expected = |value: f32| 1.0 + (value - 1.0) * (19.0 / 98.0);
        let cases = [
            ("acceleration", skills.physical.acceleration, expected(58.0)),
            ("agility", skills.physical.agility, expected(61.0)),
            ("balance", skills.physical.balance, expected(64.0)),
            ("jumping", skills.physical.jumping, expected(69.0)),
            ("strength", skills.physical.strength, expected(77.0)),
            ("heading", skills.technical.heading, expected(73.0)),
            ("aerial_reach", skills.goalkeeping.aerial_reach, expected(68.0))
        ];
        for (name, actual, expected) in cases {
            assert!((actual - expected).abs() < 0.0001,
                "native {name} skill mismatch: actual={actual}, expected={expected}");
        }
    }

    #[test]
    fn maps_only_explicit_runtime_team_formations() {
        let cases = [
            ("4-4-2", MatchTacticType::T442),
            ("4-3-3", MatchTacticType::T433),
            ("4-2-3-1", MatchTacticType::T4231),
            ("3-5-2", MatchTacticType::T352),
            ("4-1-4-1", MatchTacticType::T4141),
        ];
        for (formation, expected) in cases {
            let team = serde_json::json!({"formation": formation});
            assert_eq!(native_tactic_from_team(&team), Some(expected), "{formation}");
        }
        assert_eq!(native_tactic_from_team(&serde_json::json!({"team_type":"BALANCED","team_type_status":"WAITING_FOR_PLAYER_ATTRIBUTES"})), None);
        assert_eq!(native_tactic_from_team(&serde_json::json!({"formation":"unknown"})), None);
    }

    #[test]
    fn classifies_all_open_football_formation_slots_by_line() {
        use super::native_group_for_position;
        use PlayerPositionType::*;
        let cases = [
            (Goalkeeper, "GK"), (Sweeper, "DF"), (DefenderLeft, "DF"),
            (DefenderCenterLeft, "DF"), (DefenderCenter, "DF"),
            (DefenderCenterRight, "DF"), (DefenderRight, "DF"),
            (WingbackLeft, "DF"), (WingbackRight, "DF"),
            (DefensiveMidfielder, "MF"), (MidfielderLeft, "MF"),
            (MidfielderCenterLeft, "MF"), (MidfielderCenter, "MF"),
            (MidfielderCenterRight, "MF"), (MidfielderRight, "MF"),
            (AttackingMidfielderLeft, "MF"), (AttackingMidfielderCenter, "MF"),
            (AttackingMidfielderRight, "MF"), (Striker, "FW"),
            (ForwardLeft, "FW"), (ForwardCenter, "FW"), (ForwardRight, "FW"),
        ];
        for (position, expected) in cases {
            assert_eq!(native_group_for_position(position), expected, "{position:?}");
        }
    }

    #[test]
    fn derives_open_football_role_levels_from_listed_fm_positions() {
        use super::native_positions_from_fm_row;
        use open_football_core::club::player::PlayerPositions;
        use open_football_core::RoleLevels;

        let row = serde_json::json!({
            "fm_positions": ["DM", "MC", "AMC", "UNKNOWN"]
        });
        let positions = PlayerPositions {
            positions: native_positions_from_fm_row(&row),
        };
        let roles = RoleLevels::of(&positions);

        assert_eq!(roles.level(PlayerPositionType::DefensiveMidfielder), 10.0);
        assert_eq!(roles.level(PlayerPositionType::MidfielderCenter), 10.0);
        assert_eq!(roles.level(PlayerPositionType::AttackingMidfielderCenter), 10.0);
        assert_eq!(roles.level(PlayerPositionType::Goalkeeper), 0.0);
    }

    #[test]
    fn maps_native_formation_style_into_open_football_match_coach_plan() {
        use super::native_coach_card_from_tactics;
        use open_football_core::club::team::tactics::MatchTacticType;
        use open_football_core::Tactics;

        let cases = [
            (MatchTacticType::T442, 0.60, 0.50, 0.60),
            (MatchTacticType::T433, 1.00, 0.80, 0.50),
            (MatchTacticType::T4231, 0.80, 0.70, 0.70),
            (MatchTacticType::T4141, 0.30, 0.25, 0.85),
        ];
        for (formation, press, line, compactness) in cases {
            let tactics = Tactics::new(formation);
            let card = native_coach_card_from_tactics(&tactics);
            assert!((card.preference.press - press).abs() < 0.001, "{formation:?} press");
            assert!((card.preference.block_height - line).abs() < 0.001, "{formation:?} line");
            assert!((card.preference.compactness - compactness).abs() < 0.001, "{formation:?} compactness");
            assert_eq!(card.preference.width, 0.5, "{formation:?} width remains neutral");
            assert_eq!(card.preference.tempo, 0.5, "{formation:?} tempo remains neutral");
            assert_eq!(card.preference.directness, 0.5, "{formation:?} directness remains neutral");
            assert!((card.preference.commitment - tactics.commitment()).abs() < 0.001, "{formation:?} commitment");
        }
    }

    #[test]
    fn derives_open_football_team_style_from_selected_formation() {
        use open_football_core::{TacticalStyle, Tactics};

        let cases = [
            (MatchTacticType::T442, TacticalStyle::Balanced),
            (MatchTacticType::T433, TacticalStyle::Attacking),
            (MatchTacticType::T4231, TacticalStyle::Possession),
            (MatchTacticType::T4141, TacticalStyle::Defensive),
        ];
        for (formation, expected_style) in cases {
            assert_eq!(Tactics::new(formation).tactical_style(), expected_style);
        }
    }

    #[test]
    fn builds_formation_aligned_starting_elevens_for_all_28_runtime_clubs() {
        use super::{
            build_kleague_squad, native_position_for_group, native_positions_from_fm_row,
            KLEAGUE_PLAYERS_JSON, KLEAGUE_TEAMS_JSON,
        };
        use open_football_core::club::player::PlayerPositions;
        use open_football_core::{PlayerPositionType, RoleLevels, Tactics};
        use std::collections::HashSet;

        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let player_rows = player_doc["players"].as_array().expect("runtime players array");
        let team_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_TEAMS_JSON).expect("runtime team DB parses");
        let teams = team_doc["teams"].as_array().expect("runtime teams array");
        assert_eq!(teams.len(), 28, "runtime DB must contain the 28 active clubs");
        let date = chrono::NaiveDate::from_ymd_opt(2027, 3, 1).unwrap();

        for team in teams {
            let club_id = team["club_id"].as_str().expect("club_id");
            assert_ne!(club_id, "GIMCHEON_SANGMU", "deleted club must stay absent");
            let expected_tactic = native_tactic_from_team(team)
                .unwrap_or_else(|| panic!("unsupported primary formation for {club_id}"));
            let expected_tactics = Tactics::new(expected_tactic);
            let expected_slots = expected_tactics.positions();
            assert_eq!(expected_slots.len(), 11, "formation slot count for {club_id}");

            let squad = build_kleague_squad(club_id, 1, date)
                .unwrap_or_else(|error| panic!("squad build failed for {club_id}: {error}"));
            assert_eq!(squad.main_squad.len(), 11, "starting XI size for {club_id}");
            assert_eq!(squad.tactics.tactic_type, expected_tactic, "tactic for {club_id}");
            let coach_card = squad.coach_card.expect("formation-derived Open Football coach card");
            let native_tactics = Tactics::new(expected_tactic);
            assert!((coach_card.preference.press - native_tactics.pressing_intensity()).abs() < 0.001);
            assert!((coach_card.preference.block_height - native_tactics.defensive_line_height()).abs() < 0.001);
            assert!((coach_card.preference.compactness - native_tactics.compactness()).abs() < 0.001);
            assert!((coach_card.preference.commitment - native_tactics.commitment()).abs() < 0.001);
            // Open Football's Tactics API does not expose formation-derived
            // width, tempo or directness. Keep those explicitly neutral until
            // structured club instructions exist; do not infer values from prose.
            assert!((coach_card.preference.width - 0.5).abs() < 0.001);
            assert!((coach_card.preference.tempo - 0.5).abs() < 0.001);
            assert!((coach_card.preference.directness - 0.5).abs() < 0.001);
            assert!(coach_card.preference.dials().iter().all(|dial| (0.0..=1.0).contains(dial)));

            let ids: HashSet<u32> = squad.main_squad.iter().map(|player| player.id).collect();
            assert_eq!(ids.len(), 11, "duplicate starter in {club_id}");
            for (index, player) in squad.main_squad.iter().enumerate() {
                assert_eq!(
                    player.tactical_position.current_position,
                    expected_slots[index],
                    "formation slot mismatch for {club_id}, slot {index}"
                );

                // Verify the real Open Football MatchPlayer carries the role
                // levels derived from this player's explicit FM27 positions.
                // This exercises Player -> native selector -> MatchPlayer,
                // rather than testing RoleLevels in isolation.
                let source = player_rows.iter().find(|row| {
                    row.get("native_id").and_then(|value| value.as_u64())
                        == Some(u64::from(player.id))
                }).unwrap_or_else(|| panic!("missing source player {} for {club_id}", player.id));
                let mut listed_positions = native_positions_from_fm_row(source);
                if listed_positions.is_empty() {
                    let group = source.get("position").and_then(|value| value.as_str()).unwrap_or("MF");
                    listed_positions.push(open_football_core::club::player::PlayerPosition {
                        position: native_position_for_group(group),
                        level: 10,
                    });
                }
                let expected_roles = RoleLevels::of(&PlayerPositions { positions: listed_positions });
                let role_positions = [
                    PlayerPositionType::Goalkeeper,
                    PlayerPositionType::Sweeper,
                    PlayerPositionType::DefenderLeft,
                    PlayerPositionType::DefenderCenterLeft,
                    PlayerPositionType::DefenderCenter,
                    PlayerPositionType::DefenderCenterRight,
                    PlayerPositionType::DefenderRight,
                    PlayerPositionType::WingbackLeft,
                    PlayerPositionType::WingbackRight,
                    PlayerPositionType::DefensiveMidfielder,
                    PlayerPositionType::MidfielderLeft,
                    PlayerPositionType::MidfielderCenterLeft,
                    PlayerPositionType::MidfielderCenter,
                    PlayerPositionType::MidfielderCenterRight,
                    PlayerPositionType::MidfielderRight,
                    PlayerPositionType::AttackingMidfielderLeft,
                    PlayerPositionType::AttackingMidfielderCenter,
                    PlayerPositionType::AttackingMidfielderRight,
                    PlayerPositionType::Striker,
                    PlayerPositionType::ForwardLeft,
                    PlayerPositionType::ForwardCenter,
                    PlayerPositionType::ForwardRight,
                ];
                for position in role_positions {
                    assert_eq!(
                        player.role_levels.level(position),
                        expected_roles.level(position),
                        "MatchPlayer role level mismatch for {} ({club_id}) at {position:?}",
                        player.id
                    );
                }
            }

            let all_ids: HashSet<u32> = squad.main_squad.iter()
                .chain(squad.substitutes.iter())
                .map(|player| player.id)
                .collect();
            assert_eq!(
                all_ids.len(),
                squad.main_squad.len() + squad.substitutes.len(),
                "duplicate player across XI and substitutes for {club_id}"
            );
        }
    }

    #[test]
    fn missing_or_unsupported_primary_formation_is_not_silently_replaced() {
        let missing = serde_json::json!({"club_id": "TEST"});
        let unsupported = serde_json::json!({"club_id": "TEST", "formation": "4-1-2-1-2"});
        assert!(native_tactic_from_team(&missing).is_none());
        assert!(native_tactic_from_team(&unsupported).is_none());
    }

    #[test]
    fn maps_every_fm27_position_code_used_by_the_runtime_database() {
        let cases = [
            ("GK", PlayerPositionType::Goalkeeper),
            ("DC", PlayerPositionType::DefenderCenter),
            ("DL", PlayerPositionType::DefenderLeft),
            ("DR", PlayerPositionType::DefenderRight),
            ("DM", PlayerPositionType::DefensiveMidfielder),
            ("MC", PlayerPositionType::MidfielderCenter),
            ("ML", PlayerPositionType::MidfielderLeft),
            ("MR", PlayerPositionType::MidfielderRight),
            ("AML", PlayerPositionType::AttackingMidfielderLeft),
            ("AMC", PlayerPositionType::AttackingMidfielderCenter),
            ("AMR", PlayerPositionType::AttackingMidfielderRight),
            ("WBL", PlayerPositionType::WingbackLeft),
            ("WBR", PlayerPositionType::WingbackRight),
            ("ST", PlayerPositionType::Striker),
        ];
        for (fm_code, expected) in cases {
            assert_eq!(native_position_from_fm_code(fm_code), Some(expected), "{fm_code}");
        }
        assert_eq!(native_position_from_fm_code("UNKNOWN"), None);
    }
    fn career_test_case(group: &str) -> (String, serde_json::Value, serde_json::Value) {
        use super::{native_group_for_position, native_tactic_from_team, KLEAGUE_PLAYERS_JSON, KLEAGUE_TEAMS_JSON};
        use open_football_core::Tactics;

        let players_doc: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        let teams_doc: serde_json::Value = serde_json::from_str(KLEAGUE_TEAMS_JSON).unwrap();
        let players = players_doc["players"].as_array().unwrap();
        let teams = teams_doc["teams"].as_array().unwrap();
        for team in teams {
            let club_id = team["club_id"].as_str().unwrap();
            let Some(tactic) = native_tactic_from_team(team) else { continue };
            if !Tactics::new(tactic).positions().iter().any(|slot| native_group_for_position(*slot) == group) {
                continue;
            }
            if let Some(source) = players.iter().find(|row| {
                row["club_id"].as_str() == Some(club_id)
                    && row["position"].as_str() == Some(group)
                    && row["is_real_player"].as_bool() == Some(true)
            }) {
                let career = serde_json::json!({
                    "native_id": 4294110591_u64,
                    "club_id": club_id,
                    "name": format!("FC_Sim Career {group}"),
                    "position": group,
                    "age": 18,
                    "shirt_number": 99,
                    "source_attributes": source["source_attributes"].clone()
                });
                return (club_id.to_string(), career, source.clone());
            }
        }
        panic!("No runtime club/roster fixture found for career position group {group}");
    }

    fn career_state_payload(career: &serde_json::Value, injured: bool, banned: bool) -> serde_json::Value {
        let id = career["native_id"].as_u64().unwrap();
        serde_json::json!({
            "__career_player": career,
            (id.to_string()): {
                "condition": 9000,
                "fitness": 9000,
                "is_injured": injured,
                "is_banned": banned
            }
        })
    }

    #[test]
    fn career_player_is_selected_in_a_compatible_slot_for_each_position_group() {
        use super::{build_kleague_squad_with_states, native_group_for_position, KLEAGUE_PLAYERS_JSON};
        let groups = ["GK", "DF", "MF", "FW"];
        let date = chrono::NaiveDate::from_ymd_opt(2027, 3, 1).unwrap();
        let master_before: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();

        for group in groups {
            let (club_id, career, _source) = career_test_case(group);
            let payload = career_state_payload(&career, false, false);
            let squad = build_kleague_squad_with_states(&club_id, 1, date, &payload)
                .unwrap_or_else(|error| panic!("career {group} squad failed for {club_id}: {error}"));
            assert_eq!(squad.main_squad.len(), 11, "XI size for career {group}");
            let starter = squad.main_squad.iter()
                .find(|player| player.id == career["native_id"].as_u64().unwrap() as u32)
                .unwrap_or_else(|| panic!("career {group} player missing from XI for {club_id}"));
            assert_eq!(native_group_for_position(starter.tactical_position.current_position), group,
                "career {group} player assigned incompatible slot in {club_id}");
            let ids: std::collections::HashSet<u32> = squad.main_squad.iter().map(|player| player.id).collect();
            assert_eq!(ids.len(), 11, "duplicate XI player for career {group}");
        }

        let master_after: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        assert_eq!(master_before, master_after, "career injection must not mutate frozen master player DB");
    }

    #[test]
    fn career_player_accepts_godot_float_native_id_through_selection_and_lineup_preview() {
        use super::{build_kleague_squad_with_states, lineup_team_preview, KLEAGUE_PLAYERS_JSON};
        let date = chrono::NaiveDate::from_ymd_opt(2027, 3, 1).unwrap();
        let (club_id, mut career, _) = career_test_case("MF");
        let career_id = career["native_id"].as_u64().unwrap();
        career["native_id"] = serde_json::json!(career_id as f64);
        let payload = serde_json::json!({
            "__career_player": career,
            (career_id.to_string()): {
                "condition": 9000, "fitness": 9000,
                "is_injured": false, "is_banned": false
            }
        });
        let squad = build_kleague_squad_with_states(&club_id, 1, date, &payload)
            .expect("whole-number JSON float career ID must survive native XI selection");
        assert!(squad.main_squad.iter().any(|player| u64::from(player.id) == career_id),
            "career player must be selected using the parsed numeric ID");
        let player_doc: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        let preview = lineup_team_preview(&squad, &club_id, 1, &player_doc, payload.get("__career_player"));
        let career_row = preview["starters"].as_array().unwrap().iter()
            .find(|row| row["native_id"].as_u64() == Some(career_id))
            .expect("lineup preview must preserve career identity");
        assert_eq!(career_row["is_career_player"], true);
    }

    #[test]
    fn injured_or_banned_career_player_is_not_forced_into_starting_eleven() {
        use super::{build_kleague_squad_with_states, KLEAGUE_PLAYERS_JSON};
        let date = chrono::NaiveDate::from_ymd_opt(2027, 3, 1).unwrap();
        let (club_id, career, _) = career_test_case("MF");

        for (injured, banned, label) in [(true, false, "injured"), (false, true, "banned")] {
            let payload = career_state_payload(&career, injured, banned);
            let error = match build_kleague_squad_with_states(&club_id, 1, date, &payload) {
                Ok(_) => panic!("{label} career player was incorrectly selected"),
                Err(error) => error,
            };
            assert!(error.contains("did not select the player in the starting XI"),
                "unexpected {label} exclusion result: {error}");
        }

        let master_after: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        assert_eq!(master_after["players"].as_array().unwrap().len(), 679,
            "frozen master player count must remain unchanged");
    }

    #[test]
    fn lineup_preview_reports_open_football_slot_and_career_identity() {
        use super::{build_kleague_squad_with_states, lineup_team_preview, KLEAGUE_PLAYERS_JSON};
        let date = chrono::NaiveDate::from_ymd_opt(2027, 3, 1).unwrap();
        let (club_id, career, _) = career_test_case("MF");
        let payload = career_state_payload(&career, false, false);
        let squad = build_kleague_squad_with_states(&club_id, 1, date, &payload)
            .expect("production squad selector builds preview XI");
        let player_doc: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        let preview = lineup_team_preview(&squad, &club_id, 1, &player_doc, Some(&career));
        let starters = preview["starters"].as_array().expect("preview starters array");
        assert_eq!(starters.len(), 11, "preview must expose the native starting XI");
        let career_id = career["native_id"].as_u64().unwrap();
        let career_row = starters.iter().find(|row| row["native_id"].as_u64() == Some(career_id))
            .expect("career player must appear in preview");
        assert_eq!(career_row["is_career_player"], true);
        assert_eq!(career_row["shirt_number"], 99);
        assert_eq!(career_row["position_group"], "MF");
        assert!(!career_row["position_slot"].as_str().unwrap_or("").is_empty());

        let substitutes = preview["substitutes"].as_array()
            .expect("preview must expose the native substitute bench");
        assert_eq!(substitutes.len(), squad.substitutes.len(),
            "preview substitute count must match Open Football's selected bench");
        let all_ids: std::collections::HashSet<u64> = starters.iter()
            .chain(substitutes.iter())
            .map(|row| row["native_id"].as_u64().expect("preview native ID"))
            .collect();
        assert_eq!(all_ids.len(), starters.len() + substitutes.len(),
            "preview must not duplicate a player between starters and substitutes");
        for substitute in substitutes {
            let native_id = substitute["native_id"].as_u64().expect("substitute native ID");
            let source_number = player_doc["players"].as_array().unwrap().iter()
                .find(|row| row["native_id"].as_u64() == Some(native_id))
                .and_then(|row| row["shirt_number"].as_u64())
                .unwrap_or(0);
            assert_eq!(substitute["shirt_number"].as_u64(), Some(source_number),
                "substitute shirt number must be preserved for native_id={native_id}");
        }
    }

    #[test]
    fn final_metadata_includes_career_player_without_mutating_master_db() {
        use super::{build_player_metadata_json_with_extra, KLEAGUE_PLAYERS_JSON};
        let (club_id, mut career, _) = career_test_case("MF");
        let master: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        let existing_id = master["players"].as_array().unwrap()[0]["native_id"].as_u64().unwrap() as u32;
        let career_id = career["native_id"].as_u64().unwrap() as u32;
        let expected_public_id = format!("CAREER_{career_id}");
        // Godot may pass the career native ID through JSON as a whole-valued float.
        career["native_id"] = serde_json::json!(career_id as f64);
        let metadata_json = build_player_metadata_json_with_extra(
            &[existing_id, career_id],
            Some(&career),
        ).expect("metadata should include both master and career player");
        let metadata: serde_json::Value = serde_json::from_str(&metadata_json).unwrap();
        assert_eq!(metadata.as_array().unwrap().len(), 2);
        assert!(metadata.as_array().unwrap().iter().any(|row|
            row["native_id"].as_u64() == Some(career_id as u64)
                && row["player_id"].as_str() == Some(expected_public_id.as_str())
                && row["club_id"].as_str() == Some(club_id.as_str())
        ));
        let master_after: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        assert_eq!(master, master_after, "career metadata must not mutate frozen master DB");
    }
}


use chrono::{Datelike, NaiveDate, NaiveTime};
use std::cell::RefCell;
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};

#[derive(Clone, Copy)]
struct LiveMatchBalance {
    shot_bar_base: f32,
    shot_settle_ms: u64,
    box_approach: f32,
    box_strike: f32,
    evasion_offset: f32,
    evasion_edge: f32,
    marking_read_span: f32,
}

fn parse_live_match_balance(parsed: &serde_json::Value) -> Result<LiveMatchBalance, String> {
    const REQUIRED_KEYS: [&str; 7] = [
        "shot_bar_base", "shot_settle_ms", "box_approach", "box_strike",
        "evasion_offset", "evasion_edge", "marking_read_span",
    ];
    for key in REQUIRED_KEYS {
        if parsed.get(key).and_then(serde_json::Value::as_f64).is_none() {
            return Err(format!("missing or non-numeric live match balance field: {}", key));
        }
    }
    let read = |key: &str| parsed.get(key).and_then(serde_json::Value::as_f64).unwrap();
    let values = (
        read("shot_bar_base"), read("shot_settle_ms"), read("box_approach"),
        read("box_strike"), read("evasion_offset"), read("evasion_edge"),
        read("marking_read_span"),
    );
    // Godot slider limits are stored in Vector3 (float32). A legal endpoint
    // such as 0.650 can therefore arrive as 0.649999976 in JSON. Accept only
    // tiny representation noise, then clamp to the authoritative native range.
    const FLOAT_BOUNDARY_EPSILON: f64 = 0.00001;
    let in_range = |value: f64, min: f64, max: f64| {
        value.is_finite()
            && value >= min - FLOAT_BOUNDARY_EPSILON
            && value <= max + FLOAT_BOUNDARY_EPSILON
    };
    let checks = [
        ("shot_bar_base", values.0, 0.500, 1.200),
        ("box_approach", values.2, 0.400, 0.480),
        ("box_strike", values.3, 0.650, 0.850),
        ("evasion_offset", values.4, 28.0, 64.0),
        ("evasion_edge", values.5, 0.500, 0.850),
        ("marking_read_span", values.6, 14.0, 24.0),
    ];
    for (key, value, min, max) in checks {
        if !in_range(value, min, max) {
            return Err(format!(
                "live match balance field {key}={value} outside allowed ranges {min}..={max}"
            ));
        }
    }
    if !values.1.is_finite() || values.1.fract() != 0.0 || !(0.0..=1800000.0).contains(&values.1) {
        return Err(format!(
            "live match balance field shot_settle_ms={} must be an integer in 0..=1800000",
            values.1
        ));
    }
    Ok(LiveMatchBalance {
        shot_bar_base: values.0.clamp(0.500, 1.200) as f32,
        shot_settle_ms: values.1 as u64,
        box_approach: values.2.clamp(0.400, 0.480) as f32,
        box_strike: values.3.clamp(0.650, 0.850) as f32,
        evasion_offset: values.4.clamp(28.0, 64.0) as f32,
        evasion_edge: values.5.clamp(0.500, 0.850) as f32,
        marking_read_span: values.6.clamp(14.0, 24.0) as f32,
    })
}

impl LiveMatchBalance {
    fn apply(self) {
        ShotBarPopulation::set_fc_sim_live_shot_bar_base(Some(self.shot_bar_base));
        ShotBarPopulation::set_fc_sim_live_shot_settle_ms(Some(self.shot_settle_ms));
        BoxMovement::set_fc_sim_live_box_staging(Some(self.box_approach), Some(self.box_strike));
        MarkerEvasion::set_fc_sim_live_evasion_balance(
            Some(self.evasion_offset), Some(self.evasion_edge), Some(self.marking_read_span),
        );
    }

    fn clear() {
        ShotBarPopulation::set_fc_sim_live_shot_bar_base(None);
        ShotBarPopulation::set_fc_sim_live_shot_settle_ms(None);
        BoxMovement::set_fc_sim_live_box_staging(None, None);
        MarkerEvasion::set_fc_sim_live_evasion_balance(None, None, None);
    }
}

/// Activates the snapshot only during live-session initialization or a live tick.
/// Drop guarantees that batch/preview/other engine calls on this thread do
/// not inherit the live player's balance settings between those scopes.
struct LiveMatchBalanceGuard;

impl LiveMatchBalanceGuard {
    fn activate(balance: LiveMatchBalance) -> Self {
        balance.apply();
        Self
    }
}

impl Drop for LiveMatchBalanceGuard {
    fn drop(&mut self) {
        LiveMatchBalance::clear();
    }
}

#[cfg(test)]
mod live_match_balance_scope_tests {
    use super::*;

    #[test]
    fn live_balance_payload_requires_all_seven_numeric_fields() {
        let valid = serde_json::json!({
            "shot_bar_base": 0.855, "shot_settle_ms": 900000,
            "box_approach": 0.480, "box_strike": 0.650,
            "evasion_offset": 64.0, "evasion_edge": 0.850,
            "marking_read_span": 24.0
        });
        assert!(parse_live_match_balance(&valid).is_ok());

        let missing = serde_json::json!({
            "shot_bar_base": 0.855, "shot_settle_ms": 900000,
            "box_approach": 0.480, "box_strike": 0.650,
            "evasion_offset": 64.0, "evasion_edge": 0.850
        });
        assert!(parse_live_match_balance(&missing).err().unwrap().contains("marking_read_span"));

        let wrong_type = serde_json::json!({
            "shot_bar_base": "0.820", "shot_settle_ms": 900000,
            "box_approach": 0.480, "box_strike": 0.650,
            "evasion_offset": 64.0, "evasion_edge": 0.850,
            "marking_read_span": 24.0
        });
        assert!(parse_live_match_balance(&wrong_type).err().unwrap().contains("shot_bar_base"));
    }

    #[test]
    fn live_balance_payload_accepts_float32_slider_endpoints_and_normalizes_them() {
        let slider_endpoints = serde_json::json!({
            "shot_bar_base": (1.200_f32 as f64),
            "shot_settle_ms": 900000,
            "box_approach": (0.480_f32 as f64),
            "box_strike": (0.650_f32 as f64),
            "evasion_offset": (64.0_f32 as f64),
            "evasion_edge": (0.850_f32 as f64),
            "marking_read_span": (24.0_f32 as f64)
        });
        let balance = parse_live_match_balance(&slider_endpoints)
            .expect("float32 slider endpoints must be accepted");
        assert!((balance.shot_bar_base - 1.200).abs() < 0.0001);
        assert!((balance.box_approach - 0.480).abs() < 0.0001);
        assert!((balance.box_strike - 0.650).abs() < 0.0001);
        assert!((balance.evasion_edge - 0.850).abs() < 0.0001);
        assert!((balance.marking_read_span - 24.0).abs() < 0.0001);
    }

    #[test]
    fn live_balance_payload_rejects_fractional_milliseconds() {
        let invalid = serde_json::json!({
            "shot_bar_base": 0.855, "shot_settle_ms": 900000.5,
            "box_approach": 0.480, "box_strike": 0.650,
            "evasion_offset": 64.0, "evasion_edge": 0.850,
            "marking_read_span": 24.0
        });
        assert!(parse_live_match_balance(&invalid).err().unwrap().contains("shot_settle_ms"));
        assert!(parse_live_match_balance(&invalid).err().unwrap().contains("must be an integer"));
    }

    #[test]
    fn live_balance_payload_rejects_out_of_range_values() {
        let invalid = serde_json::json!({
            "shot_bar_base": 1.500, "shot_settle_ms": 900000,
            "box_approach": 0.480, "box_strike": 0.650,
            "evasion_offset": 64.0, "evasion_edge": 0.850,
            "marking_read_span": 24.0
        });
        assert!(parse_live_match_balance(&invalid).err().unwrap().contains("outside allowed ranges"));
    }

    #[test]
    fn live_balance_guard_applies_all_seven_values_and_restores_baseline() {
        let baseline = (
            ShotBarPopulation::fc_sim_live_shot_bar_base(),
            ShotBarPopulation::fc_sim_live_shot_settle_ms(),
            BoxMovement::fc_sim_live_box_approach(),
            BoxMovement::fc_sim_live_box_strike(),
            MarkerEvasion::fc_sim_live_evasion_offset(),
            MarkerEvasion::fc_sim_live_evasion_edge(),
            MarkerEvasion::fc_sim_live_read_span(),
        );
        let balance = LiveMatchBalance {
            shot_bar_base: 0.731,
            shot_settle_ms: 123_456,
            box_approach: 0.431,
            box_strike: 0.777,
            evasion_offset: 41.0,
            evasion_edge: 0.623,
            marking_read_span: 17.5,
        };

        {
            let _guard = LiveMatchBalanceGuard::activate(balance);
            assert!((ShotBarPopulation::fc_sim_live_shot_bar_base() - balance.shot_bar_base).abs() < 0.0001);
            assert_eq!(ShotBarPopulation::fc_sim_live_shot_settle_ms(), balance.shot_settle_ms);
            assert!((BoxMovement::fc_sim_live_box_approach() - balance.box_approach).abs() < 0.0001);
            assert!((BoxMovement::fc_sim_live_box_strike() - balance.box_strike).abs() < 0.0001);
            assert!((MarkerEvasion::fc_sim_live_evasion_offset() - balance.evasion_offset).abs() < 0.0001);
            assert!((MarkerEvasion::fc_sim_live_evasion_edge() - balance.evasion_edge).abs() < 0.0001);
            assert!((MarkerEvasion::fc_sim_live_read_span() - balance.marking_read_span).abs() < 0.0001);
        }

        assert!((ShotBarPopulation::fc_sim_live_shot_bar_base() - baseline.0).abs() < 0.0001);
        assert_eq!(ShotBarPopulation::fc_sim_live_shot_settle_ms(), baseline.1);
        assert!((BoxMovement::fc_sim_live_box_approach() - baseline.2).abs() < 0.0001);
        assert!((BoxMovement::fc_sim_live_box_strike() - baseline.3).abs() < 0.0001);
        assert!((MarkerEvasion::fc_sim_live_evasion_offset() - baseline.4).abs() < 0.0001);
        assert!((MarkerEvasion::fc_sim_live_evasion_edge() - baseline.5).abs() < 0.0001);
        assert!((MarkerEvasion::fc_sim_live_read_span() - baseline.6).abs() < 0.0001);
    }
}

struct LiveMatchEntry {
    session: LiveMatchSession<840, 545>,
    physical_players: HashMap<u32, Player>,
    match_date: NaiveDate,
    home_player_ids: Vec<u32>,
    away_player_ids: Vec<u32>,
    career_player_metadata: Option<serde_json::Value>,
    fixture_id: String,
    seed: u64,
    finish_logged: bool,
    last_logged_phase: String,
    halftime_movement_logged: bool,
    balance: LiveMatchBalance,
    balance_update_pending: bool,
    balance_revision: u64,
    last_event_count: usize,
}

thread_local! {
    static LIVE_MATCH_SESSIONS: RefCell<HashMap<u64, LiveMatchEntry>> =
        RefCell::new(HashMap::new());
}
static NEXT_LIVE_MATCH_SESSION_ID: AtomicU64 = AtomicU64::new(1);

fn live_snapshot_json(
    session_id: u64,
    fixture_id: &str,
    seed: u64,
    snapshot: LiveMatchSnapshot,
    events: Vec<open_football_core::r#match::result::MatchEventData>,
) -> String {
    let players: Vec<serde_json::Value> = snapshot.players.into_iter().map(|player| {
        serde_json::json!({
            "player_id": player.player_id, "team_id": player.team_id,
            "x": player.x, "y": player.y, "z": player.z,
            "facing_radians": player.facing_radians, "state": player.state,
            "on_pitch": player.on_pitch
        })
    }).collect();
    let events: Vec<serde_json::Value> = events.into_iter().map(|event| {
        serde_json::json!({
            "timestamp": event.timestamp,
            "category": event.category,
            "description": event.description,
        })
    }).collect();
    serde_json::to_string(&serde_json::json!({
        "session_id": session_id,
        "fixture_id": fixture_id,
        "seed": seed,
        "native_thread_id": format!("{:?}", std::thread::current().id()),
        "status": snapshot.status,
        "match_phase": snapshot.match_phase,
        "match_clock_ms": snapshot.match_clock_ms, "period": snapshot.period,
        "home_score": snapshot.home_score, "away_score": snapshot.away_score,
        "field_width": snapshot.field_width, "field_height": snapshot.field_height,
        "ball": {"x": snapshot.ball_x, "y": snapshot.ball_y, "z": snapshot.ball_z, "owner_id": snapshot.ball_owner_id},
        "last_ball_owner_id": snapshot.last_ball_owner_id,
        "last_ball_owner_team_id": snapshot.last_ball_owner_team_id,
        "playing_phase": snapshot.playing_phase,
        "restart_origin": snapshot.restart_origin,
        "dead_time_reason": snapshot.dead_time_reason,
        "players": players, "events": events, "is_finished": snapshot.is_finished,
        "half_time_waiting": snapshot.half_time_waiting,
        "half_time_movement_complete": snapshot.half_time_movement_complete,
        "can_start_second_half": snapshot.half_time_waiting && snapshot.half_time_movement_complete
    })).unwrap_or_else(|error| format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error.to_string())))
}

use godot::prelude::*;
use open_football_core::club::player::development::{SessionWork, SkillKey};
use open_football_core::club::player::training::training::PlayerTraining;
use open_football_core::club::staff::StaffStub;
use open_football_core::club::player::builder::PlayerBuilder;
use open_football_core::club::player::events::match_exertion::MatchExertionInputs;
use open_football_core::club::player::events::discipline::{CompetitionFamily, YELLOW_CARD_BAN_THRESHOLD};
use open_football_core::club::player::load::PlayerLoad;
use open_football_core::club::player::player::Player;
use open_football_core::club::player::{PlayerPosition, PlayerPositions};
use open_football_core::club::team::tactics::MatchTacticType;
use open_football_core::r#match::{
    engine::{CoachCard, GamePlan, LiveMatchSession, LiveMatchSnapshot},
    CompetitionKind, FixtureContext, MatchEngineConfig, MatchSquad,
};
#[cfg(test)]
use open_football_core::r#match::FootballEngine;
use open_football_core::r#match::squad::selection::SelectionContext;
use open_football_core::r#match::engine::player::state::UserActionCommand;
use open_football_core::r#match::engine::player::strategies::players::ops::attacking::box_movement::BoxMovement;
use open_football_core::r#match::engine::player::strategies::players::ops::attacking::forward_shot_decision::ShotBarPopulation;
use open_football_core::r#match::engine::player::strategies::players::ops::duels::marker_evasion::MarkerEvasion;
use open_football_core::shared::fullname::FullName;
use open_football_core::{
    MatchRuntime, PersonAttributes, PlayerAttributes, PlayerCollection, PlayerPositionType,
    PlayerSkills, PositionWeights, PlayerStatusType, StaffCollection, Tactics, Team, TeamReputation, TeamType,
    TrainingIntensity, TrainingSchedule, TrainingSession, TrainingType,
};
use open_football_core::{forward_census::ForwardCensus, helper_diag, midfielder_census::MidfielderCensus, mid_run_diag::KeeperChaseDiag, time_band_diag};

// Schedule-only fixture simulation does not need the per-player mapping and
// runtime diagnostic stream. Keep those diagnostics enabled for live matches.
thread_local! {
    static FC_SIM_QUIET_SCHEDULE_LOGS: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

#[cfg(any(feature = "standalone", test))]
macro_rules! fc_print {
    ($($arg:tt)*) => {
        if !FC_SIM_QUIET_SCHEDULE_LOGS.with(|quiet| quiet.get()) {
            println!($($arg)*);
        }
    };
}
#[cfg(not(any(feature = "standalone", test)))]
macro_rules! fc_print {
    ($($arg:tt)*) => {
        if !FC_SIM_QUIET_SCHEDULE_LOGS.with(|quiet| quiet.get()) {
            godot_print!($($arg)*);
        }
    };
}

fn should_emit_shot_outcome_log(quiet_schedule: bool, capture_requested: bool) -> bool {
    !quiet_schedule || capture_requested
}

struct ShotOutcomeLogBridge;

impl log::Log for ShotOutcomeLogBridge {
    fn enabled(&self, metadata: &log::Metadata<'_>) -> bool {
        metadata.level() <= log::Level::Info
    }

    fn log(&self, record: &log::Record<'_>) {
        if !self.enabled(record.metadata()) {
            return;
        }
        let message = record.args().to_string();
        let quiet_schedule = FC_SIM_QUIET_SCHEDULE_LOGS.with(|quiet| quiet.get());
        let capture_requested = std::env::var("FC_SIM_CAPTURE_SHOT_OUTCOME_LOGS")
            .map(|value| value == "1")
            .unwrap_or(false);
        if should_emit_shot_outcome_log(quiet_schedule, capture_requested)
            && message.starts_with("SHOT_OUTCOME_")
        {
            let stdout = std::io::stdout();
            let mut output = stdout.lock();
            let _ = std::io::Write::write_fmt(
                &mut output,
                format_args!("[{}] {}\n", record.level(), message),
            );
            let _ = std::io::Write::flush(&mut output);
        }
    }

    fn flush(&self) {}
}

static SHOT_OUTCOME_LOG_BRIDGE: ShotOutcomeLogBridge = ShotOutcomeLogBridge;
static SHOT_OUTCOME_LOG_BRIDGE_INIT: std::sync::OnceLock<()> = std::sync::OnceLock::new();

fn ensure_shot_outcome_log_bridge() {
    SHOT_OUTCOME_LOG_BRIDGE_INIT.get_or_init(|| {
        if log::set_logger(&SHOT_OUTCOME_LOG_BRIDGE).is_ok() {
            log::set_max_level(log::LevelFilter::Info);
            fc_print!("[FC_Sim][SHOT_OUTCOME_LOG_BRIDGE] status=INSTALLED target=stdout");
        } else {
            // Preserve a host-provided logger; enabling INFO still allows it
            // to receive the feature-gated Open Football observation events.
            log::set_max_level(log::LevelFilter::Info);
            fc_print!("[FC_Sim][SHOT_OUTCOME_LOG_BRIDGE] status=EXISTING_LOGGER max_level=INFO");
        }
    });
}


fn live_shot_bar_config(fixture_id: &str) {
    let fc_env = std::env::var("FC_SIM_SHOT_BAR").unwrap_or_else(|_| String::from("unset"));
    let of_env = std::env::var("OF_SHOT_BAR").unwrap_or_else(|_| String::from("unset"));
    let settle_env = std::env::var("OF_SHOT_SETTLE_MS").unwrap_or_else(|_| String::from("unset"));
    let valid = |raw: &str| raw.trim().parse::<f32>().ok()
        .filter(|value| value.is_finite() && (0.500..=1.200).contains(value));
    let (source, effective) = valid(&fc_env)
        .map(|value| ("FC_SIM_SHOT_BAR", value))
        .or_else(|| valid(&of_env).map(|value| ("OF_SHOT_BAR_FALLBACK", value)))
        .unwrap_or(("CODE_DEFAULT", 0.855));
    fc_print!("[FC_Sim][ShotDecisionConfig] fixture_id={} fc_sim_shot_bar_env={} of_shot_bar_env={} effective_shot_bar={:.3} source={} settle_ms_env={} settle_ms_default=900000 scope=LIVE_FIXTURE_START config_value_logged_not_runtime_application_proof=true",
        fixture_id, fc_env, of_env, effective, source, settle_env);
}

fn log_live_shot_diagnostics(fixture_id: &str, session_id: u64, phase: &str) {
    use std::sync::atomic::Ordering::Relaxed;
    let calls = helper_diag::CALLS.load(Relaxed);
    let hardgate = helper_diag::HOLD_HARDGATE.load(Relaxed);
    let beyond_range = helper_diag::HOLD_FAR.load(Relaxed);
    let no_clear = helper_diag::HOLD_NO_CLEAR.load(Relaxed);
    let reached_roll = helper_diag::REACHED_ROLL.load(Relaxed);
    let approved = helper_diag::ROLL_PASSED.load(Relaxed);
    let pass_deferral = helper_diag::PASS_DEFERRAL.load(Relaxed);
    let holds = reached_roll.saturating_sub(approved + pass_deferral);
    let mean_xg = if reached_roll > 0 {
        helper_diag::SUM_XG_X1000.load(Relaxed) as f64 / 1000.0 / reached_roll as f64
    } else { 0.0 };
    let mean_willingness = if reached_roll > 0 {
        helper_diag::SUM_WILLINGNESS_X1000.load(Relaxed) as f64 / 1000.0 / reached_roll as f64
    } else { 0.0 };
    fc_print!("[FC_Sim][ForwardShotDecisionDiag] fixture_id={} session_id={} phase={} calls={} hardgate={} beyond_range={} no_clear_lane_or_angle={} reached_appetite_roll={} roll_approved={} pass_deferral={} hold_after_roll={} mean_xg={:.3} mean_willingness={:.3}",
        fixture_id, session_id, phase, calls, hardgate, beyond_range, no_clear, reached_roll, approved, pass_deferral, holds, mean_xg, mean_willingness);
    fc_print!("[FC_Sim][ForwardShotBlindGateDiag] fixture_id={} session_id={} phase={} angle_below_8deg={} immediate_pressure_block={} other_blind={}",
        fixture_id, session_id, phase,
        helper_diag::HOLD_BLIND_ANGLE.load(Relaxed),
        helper_diag::HOLD_BLIND_PRESSURE.load(Relaxed),
        helper_diag::HOLD_BLIND_OTHER.load(Relaxed));
    for row in helper_diag::HelperDiag::opportunity_band_summary() {
        fc_print!("[FC_Sim][ForwardShotOpportunityBand] fixture_id={} session_id={} phase={} {}", fixture_id, session_id, phase, row);
    }
    // Keep Godot's bounded output buffer usable: summaries retain all samples,
    // while detailed opportunity traces are capped to a small representative set.
    for trace in helper_diag::HelperDiag::opportunity_trace().into_iter().take(3) {
        fc_print!("[FC_Sim][ForwardShotOpportunityTrace] fixture_id={} session_id={} phase={} {}", fixture_id, session_id, phase, trace);
    }
    // Emit the factors that explain the decision threshold and appetite.
    // The remaining factors are available in the in-memory diagnostic snapshot.
    const FACTORS: [&str; 12] = [
        "urge", "reach", "angle_quality", "lane", "poise", "boldness",
        "situational", "final_appetite", "threshold", "discernment",
        "desire", "shot_history",
    ];
    const BANDS: [&str; 6] = ["under_48", "48_88", "88_132", "132_176", "176_240", "240_plus"];
    let (sums, samples) = helper_diag::HelperDiag::factor_snapshot();
    for (factor_index, factor_name) in FACTORS.iter().enumerate() {
        for band in 0..BANDS.len() {
            let count = samples[band];
            let mean = if count > 0 { sums[factor_index][band] as f64 / 1_000_000.0 / count as f64 } else { 0.0 };
            fc_print!("[FC_Sim][ForwardShotFactorByDistance] fixture_id={} session_id={} phase={} factor={} band={} samples={} mean={:.6}",
                fixture_id, session_id, phase, factor_name, BANDS[band], count, mean);
        }
    }
    for (band_index, band) in BANDS.iter().enumerate() {
        fc_print!("[FC_Sim][ForwardShotDistanceBand] fixture_id={} session_id={} phase={} band={} samples={}",
            fixture_id, session_id, phase, band, samples[band_index]);
    }
    let hold_traces = helper_diag::HelperDiag::hold_trace_snapshot();
    fc_print!("[FC_Sim][ForwardShotHoldSummary] fixture_id={} session_id={} phase={} final_hold={} team_gate={} player_gate={} beyond_range={} no_lane={} no_angle={} sampled_trace={}",
        fixture_id, session_id, phase,
        helper_diag::FINAL_HOLD.load(Relaxed),
        helper_diag::HOLD_TEAM_GATE.load(Relaxed),
        helper_diag::HOLD_PLAYER_GATE.load(Relaxed),
        helper_diag::HOLD_FAR.load(Relaxed),
        helper_diag::HOLD_NO_LANE.load(Relaxed),
        helper_diag::HOLD_NO_ANGLE.load(Relaxed),
        hold_traces.len());
    if hold_traces.is_empty() {
        fc_print!("[FC_Sim][ForwardShotHoldTrace] fixture_id={} session_id={} phase={} sample=none reason=no_hold_trace_sampled",
            fixture_id, session_id, phase);
    } else {
        for trace in hold_traces.into_iter().take(3) {
            fc_print!("[FC_Sim][ForwardShotHoldTrace] fixture_id={} session_id={} phase={} {}", fixture_id, session_id, phase, trace);
        }
    }
}


const NATIVE_BUILD_IDENTITY: &str = "FC_SIM_SEASON1_NATIVE_20270102_SHOT_VOLUME_EPL_CAL_01";

struct FcSimExtension;

#[gdextension]
unsafe impl ExtensionLibrary for FcSimExtension {}

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct OpenFootballRuntime {
    base: Base<RefCounted>,
}

#[godot_api]
impl OpenFootballRuntime {
    #[func]
    fn get_build_identity(&self) -> GString {
        GString::from(NATIVE_BUILD_IDENTITY)
    }

    #[func]
    fn integration_status(&self) -> GString {
        GString::from("GDExtension loaded; Open Football core linked")
    }

    #[func]
    fn engine_source(&self) -> GString {
        GString::from("Open Football core (Apache-2.0)")
    }

    #[func]
    fn get_position_attribute_weights(&self, position_code: GString) -> GString {
        let code = position_code.to_string();
        let Some(position) = native_position_from_fm_code(&code) else {
            return GString::from("[]");
        };
        let weights = PositionWeights::for_position(position);
        let weights: Vec<f32> = weights.to_vec();
        let json = serde_json::to_string(&weights).unwrap_or_else(|_| String::from("[]"));
        GString::from(json.as_str())
    }

    #[func]
    fn apply_career_training(&self, profile_json: GString, player_states_json: GString,
            training_name: GString, training_date: GString, growth_items_json: GString) -> GString {
        let response = run_open_football_career_training(
            profile_json.to_string().as_str(),
            player_states_json.to_string().as_str(),
            training_name.to_string().as_str(),
            training_date.to_string().as_str(),
            growth_items_json.to_string().as_str(),
        );
        GString::from(response.as_str())
    }

    #[func]
    fn preview_fixture_lineup(&self, match_date: GString, home_club_id: GString, away_club_id: GString, player_states_json: GString) -> GString {
        let match_date = match_date.to_string();
        let home_club_id = home_club_id.to_string();
        let away_club_id = away_club_id.to_string();
        let player_states_json = player_states_json.to_string();
        let result = (|| -> Result<serde_json::Value, String> {
            if home_club_id == away_club_id {
                return Err(String::from("Home and away clubs must be different"));
            }
            let date = NaiveDate::parse_from_str(&match_date, "%Y-%m-%d")
                .map_err(|error| format!("Invalid fixture date '{match_date}': {error}"))?;
            let player_states: serde_json::Value = serde_json::from_str(&player_states_json)
                .map_err(|error| format!("Invalid FC_Sim player state payload: {error}"))?;
            if !player_states.is_object() {
                return Err(String::from("FC_Sim player state payload must be a JSON object"));
            }
            let home = build_kleague_squad_with_states(&home_club_id, 1, date, &player_states)?;
            let away = build_kleague_squad_with_states(&away_club_id, 2, date, &player_states)?;
            let player_doc: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON)
                .map_err(|error| format!("Could not parse K League player database: {error}"))?;
            let career = player_states.get("__career_player");
            let home_preview = lineup_team_preview(&home, &home_club_id, 1, &player_doc, career);
            let away_preview = lineup_team_preview(&away, &away_club_id, 2, &player_doc, career);
            let career_native_id = career.and_then(|value| value.get("native_id"))
                .and_then(json_number_to_u64_exact).unwrap_or(0);
            let career_club_id = career.and_then(|value| value.get("club_id"))
                .and_then(|value| value.as_str()).unwrap_or("");
            if career_native_id > 0 {
                let career_team = if career_club_id == home_club_id.as_str() { &home_preview }
                    else if career_club_id == away_club_id.as_str() { &away_preview }
                    else { return Err(String::from("Career player club is not part of this fixture")); };
                let selected = career_team.get("starters").and_then(|value| value.as_array())
                    .map(|players| players.iter().any(|player| {
                        player.get("native_id").and_then(json_number_to_u64_exact) == Some(career_native_id)
                            && player.get("is_career_player").and_then(|value| value.as_bool()) == Some(true)
                    })).unwrap_or(false);
                if !selected {
                    return Err(format!("Career player {career_native_id} is not in Open Football starting XI"));
                }
            }
            Ok(serde_json::json!({
                "status": "LINEUP_PREVIEW_OK",
                "home": home_preview,
                "away": away_preview,
                "career_native_id": career_native_id,
                "career_club_id": career_club_id,
                "simulation_started": false
            }))
        })();
        let response = match result {
            Ok(value) => value,
            Err(error) => serde_json::json!({"status": "LINEUP_PREVIEW_FAILED", "error": error, "simulation_started": false}),
        };
        GString::from(serde_json::to_string(&response).unwrap_or_else(|error| {
            format!("{{\"status\":\"LINEUP_PREVIEW_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error.to_string()))
        }).as_str())
    }

    #[func]
    fn begin_live_fixture(&self, fixture_id: GString, match_date: GString, home_club_id: GString, away_club_id: GString, player_states_json: GString, seed_override: GString) -> GString {
        let already_active = LIVE_MATCH_SESSIONS.with(|sessions| !sessions.borrow().is_empty());
        if already_active {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"A live fixture is already active on this runtime thread\"}");
        }
        let fixture_id = fixture_id.to_string();
        let match_date = match_date.to_string();
        let home_club_id = home_club_id.to_string();
        let away_club_id = away_club_id.to_string();
        let player_states_json = player_states_json.to_string();
        let result = (|| -> Result<String, String> {
            if fixture_id.trim().is_empty() { return Err(String::from("Fixture ID must not be empty")); }
            if home_club_id == away_club_id { return Err(String::from("Home and away clubs must be different")); }
            let date = NaiveDate::parse_from_str(&match_date, "%Y-%m-%d")
                .map_err(|error| format!("Invalid fixture date '{match_date}': {error}"))?;
            let player_states: serde_json::Value = serde_json::from_str(&player_states_json)
                .map_err(|error| format!("Invalid FC_Sim player state payload: {error}"))?;
            if !player_states.is_object() { return Err(String::from("FC_Sim player state payload must be a JSON object")); }
            let balance = player_states.get("__match_balance");
            let read_balance = |key: &str, default: f32| -> f32 {
                balance.and_then(|value| value.get(key))
                    .and_then(|value| value.as_f64())
                    .map(|value| value as f32)
                    .unwrap_or(default)
            };
            let shot_bar_base = read_balance("shot_bar_base", 0.855);
            let shot_settle_ms_value = read_balance("shot_settle_ms", 900_000.0);
            let shot_settle_ms = shot_settle_ms_value.round().clamp(0.0, 1_800_000.0) as u64;
            let box_approach = read_balance("box_approach", 0.480);
            let box_strike = read_balance("box_strike", 0.650);
            let evasion_offset = read_balance("evasion_offset", 64.0);
            let evasion_edge = read_balance("evasion_edge", 0.850);
            let marking_read_span = read_balance("marking_read_span", 24.0);
            // MatchBalanceSettings slider bounds are represented by Godot
            // Vector3 float32 values. Permit only endpoint representation noise.
            const FLOAT_BOUNDARY_EPSILON: f32 = 0.00001;
            let in_range = |value: f32, min: f32, max: f32| {
                value.is_finite()
                    && value >= min - FLOAT_BOUNDARY_EPSILON
                    && value <= max + FLOAT_BOUNDARY_EPSILON
            };
            let ranges_valid = in_range(shot_bar_base, 0.500, 1.200)
                && shot_settle_ms_value.is_finite() && (0.0..=1_800_000.0).contains(&shot_settle_ms_value)
                && in_range(box_approach, 0.400, 0.480)
                && in_range(box_strike, 0.650, 0.850)
                && in_range(evasion_offset, 28.0, 64.0)
                && in_range(evasion_edge, 0.500, 0.850)
                && in_range(marking_read_span, 14.0, 24.0);
            if !ranges_valid {
                return Err(format!(
                    "Invalid match balance values shot_bar_base={shot_bar_base} shot_settle_ms={shot_settle_ms_value} box_approach={box_approach} box_strike={box_strike} evasion_offset={evasion_offset} evasion_edge={evasion_edge} marking_read_span={marking_read_span}"
                ));
            }
            let (home, mut physical_players) = build_kleague_squad_with_states_and_players(&home_club_id, 1, date, &player_states)?;
            let (away, away_physical_players) = build_kleague_squad_with_states_and_players(&away_club_id, 2, date, &player_states)?;
            physical_players.extend(away_physical_players);
            let home_player_ids: Vec<u32> = home.main_squad.iter().chain(home.substitutes.iter()).map(|player| player.id).collect();
            let away_player_ids: Vec<u32> = away.main_squad.iter().chain(away.substitutes.iter()).map(|player| player.id).collect();
            let fixture = FixtureContext::new(&fixture_id, date, CompetitionKind::League, false);
            let mut config = MatchEngineConfig::for_fixture(&fixture, false);
            // Keep fixture-derived environment deterministic, but give every new live attempt
            // its own engine RNG stream so restarting an abandoned fixture does not replay it.
            let session_id = NEXT_LIVE_MATCH_SESSION_ID.fetch_add(1, Ordering::Relaxed);
            let seed_override = seed_override.to_string();
            let live_seed = if seed_override.trim().is_empty() || seed_override.trim() == "0" {
                let seed_clock = std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_nanos() as u64;
                use std::hash::BuildHasher;
                std::collections::hash_map::RandomState::new()
                    .hash_one((seed_clock, fixture_id.as_str(), session_id))
            } else {
                seed_override.trim().parse::<u64>()
                    .map_err(|error| format!("Invalid live seed override '{}': {error}", seed_override.trim()))?
            };
            config.seed = Some(live_seed);
            // Live commentary is sourced from the engine's own event recorder.
            // Enable it only while constructing the session; the context and
            // recording buffer retain their enabled state after the global flag
            // is restored for unrelated runtime work.
            config.match_recordings = true;
            // One active career match is expected. Reset the engine's diagnostic
            // counters at the live-session boundary so final totals belong to this fixture.
            ForwardCensus::reset();
            helper_diag::HelperDiag::reset();
            live_shot_bar_config(&fixture_id);
            let balance = LiveMatchBalance {
                shot_bar_base: shot_bar_base.clamp(0.500, 1.200),
                shot_settle_ms,
                box_approach: box_approach.clamp(0.400, 0.480),
                box_strike: box_strike.clamp(0.650, 0.850),
                evasion_offset: evasion_offset.clamp(28.0, 64.0),
                evasion_edge: evasion_edge.clamp(0.500, 0.850),
                marking_read_span: marking_read_span.clamp(14.0, 24.0),
            };
            let balance_guard = LiveMatchBalanceGuard::activate(balance);
            let applied_shot_bar_base = ShotBarPopulation::fc_sim_live_shot_bar_base();
            let applied_shot_settle_ms = ShotBarPopulation::fc_sim_live_shot_settle_ms();
            let applied_box_approach = BoxMovement::fc_sim_live_box_approach();
            let applied_box_strike = BoxMovement::fc_sim_live_box_strike();
            let applied_evasion_offset = MarkerEvasion::fc_sim_live_evasion_offset();
            let applied_evasion_edge = MarkerEvasion::fc_sim_live_evasion_edge();
            let applied_marking_read_span = MarkerEvasion::fc_sim_live_read_span();
            fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=shot_bar_base value={:.3} source=GAME_SETTINGS scope=LIVE_FIXTURE engine_readback=true",
                fixture_id, applied_shot_bar_base);
            fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=shot_settle_ms value={} unit=ms source=GAME_SETTINGS scope=LIVE_FIXTURE engine_readback=true",
                fixture_id, applied_shot_settle_ms);
            fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=box_approach value={:.3} source=GAME_SETTINGS scope=LIVE_FIXTURE engine_readback=true",
                fixture_id, applied_box_approach);
            fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=box_strike value={:.3} source=GAME_SETTINGS scope=LIVE_FIXTURE engine_readback=true",
                fixture_id, applied_box_strike);
            fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=evasion_offset value={:.3} source=GAME_SETTINGS scope=LIVE_FIXTURE engine_readback=true",
                fixture_id, applied_evasion_offset);
            fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=evasion_edge value={:.3} source=GAME_SETTINGS scope=LIVE_FIXTURE engine_readback=true",
                fixture_id, applied_evasion_edge);
            fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=marking_read_span value={:.3} source=GAME_SETTINGS scope=LIVE_FIXTURE engine_readback=true",
                fixture_id, applied_marking_read_span);
            fc_print!("[FC_Sim][LIVE_MATCH_STARTED] fixture_id={} session_id={} home={} away={} date={} fixture_seed={} live_seed={} seed_source=FRESH_LIVE_ATTEMPT diagnostics_reset=true",
                fixture_id, session_id, home_club_id, away_club_id, date, fixture.seed, live_seed);
            ensure_shot_outcome_log_bridge();
            let previous_events_mode = MatchRuntime::events_mode();
            MatchRuntime::set_events_mode(true);
            let mut session = LiveMatchSession::<840, 545>::new(home, away, config);
            session.capture_last_ball_owner();
            MatchRuntime::set_events_mode(previous_events_mode);
            drop(balance_guard);
            let snapshot = session.snapshot();
            let (events, last_event_count) = session.match_events_since(0);
            let career_player_metadata = player_states.get("__career_player").cloned();
            let entry = LiveMatchEntry {
                session, physical_players, match_date: date, home_player_ids, away_player_ids, career_player_metadata,
                fixture_id: fixture_id.clone(), seed: live_seed, finish_logged: false,
                last_logged_phase: "FIRST_HALF".to_string(),
                halftime_movement_logged: false,
                balance,
                balance_update_pending: false, balance_revision: 0,
                last_event_count,
            };
            LIVE_MATCH_SESSIONS.with(|sessions| { sessions.borrow_mut().insert(session_id, entry); });
            fc_print!("[FC_SIM_LOG_PHASE] phase=FIRST_HALF_START fixture_id={} session_id={} match_clock_ms={}",
                fixture_id, session_id, snapshot.match_clock_ms);
            Ok(live_snapshot_json(session_id as u64, &fixture_id, live_seed, snapshot, events))
        })();
        let response = match result {
            Ok(payload) => payload,
            Err(error) => {
                // A failed start must never leave a thread-local override behind.
                LiveMatchBalance::clear();
                format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error))
            }
        };
        GString::from(response.as_str())
    }

    #[func]
    fn update_live_fixture_balance(&self, session_id: i64, balance_json: GString) -> GString {
        if session_id <= 0 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"session_id must be positive\"}");
        }
        let parsed: serde_json::Value = match serde_json::from_str::<serde_json::Value>(&balance_json.to_string()) {
            Ok(value) if value.is_object() => value,
            Ok(_) => return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"match balance payload must be a JSON object\"}"),
            Err(error) => return GString::from(format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"invalid match balance payload: {}\"}}", escape_json_string(&error.to_string())).as_str()),
        };
        let balance = match parse_live_match_balance(&parsed) {
            Ok(balance) => balance,
            Err(error) => return GString::from(format!(
                "{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}",
                escape_json_string(&error)
            ).as_str()),
        };
        let result = LIVE_MATCH_SESSIONS.with(|sessions| {
            let mut sessions = sessions.borrow_mut();
            let entry = sessions.get_mut(&(session_id as u64))
                .ok_or_else(|| String::from("unknown live match session"))?;
            entry.balance = balance;
            entry.balance_update_pending = true;
            entry.balance_revision = entry.balance_revision.saturating_add(1);
            Ok::<(String, u64), String>((entry.fixture_id.clone(), entry.balance_revision))
        });
        match result {
            Ok((fixture_id, revision)) => {
                fc_print!("[FC_Sim][MatchBalanceUpdated] fixture_id={} session_id={} revision={} values={{\"shot_bar_base\":{:.3},\"shot_settle_ms\":{},\"box_approach\":{:.3},\"box_strike\":{:.3},\"evasion_offset\":{:.1},\"evasion_edge\":{:.3},\"marking_read_span\":{:.1}}} applies=NEXT_ADVANCE_TICK",
                    fixture_id, session_id, revision, balance.shot_bar_base, balance.shot_settle_ms,
                    balance.box_approach, balance.box_strike, balance.evasion_offset,
                    balance.evasion_edge, balance.marking_read_span);
                GString::from(serde_json::json!({
                    "status": "LIVE_MATCH_BALANCE_UPDATED",
                    "applies_on": "NEXT_ADVANCE_TICK",
                    "fixture_id": fixture_id,
                    "revision": revision
                }).to_string().as_str())
            }
            Err(error) => GString::from(format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error)).as_str()),
        }
    }

    #[func]
    fn advance_live_fixture(&self, session_id: i64, tick_budget: i64) -> GString {
        if session_id <= 0 || tick_budget <= 0 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"session_id and tick_budget must be positive\"}");
        }
        let result = LIVE_MATCH_SESSIONS.with(|sessions| {
            let mut sessions = sessions.borrow_mut();
            if !sessions.contains_key(&(session_id as u64)) {
                let known_ids: Vec<u64> = sessions.keys().copied().collect();
                return Err(format!(
                    "Unknown live match session ID; current_thread={:?}; registry_count={}; known_session_ids={:?}",
                    std::thread::current().id(), sessions.len(), known_ids
                ));
            }
            let session = sessions.get_mut(&(session_id as u64)).expect("session checked above");
            let balance_guard = LiveMatchBalanceGuard::activate(session.balance);
            if session.balance_update_pending {
                // Close the previous settings interval before resetting only diagnostic counters.
                // Match state is untouched; the final report now describes the post-change interval.
                log_live_shot_diagnostics(&session.fixture_id, session_id as u64, "PRE_BALANCE_UPDATE");
                helper_diag::HelperDiag::reset();
                time_band_diag::TimeBandDiag::reset();
                fc_print!("[FC_Sim][MatchBalanceDiagnosticBoundary] fixture_id={} session_id={} next_phase=POST_BALANCE_UPDATE counters_reset=true match_state_reset=false",
                    session.fixture_id, session_id);
                // The pending revision is acknowledged only after the next engine advance.
                // This avoids reporting a successful tick application before it has occurred.
                fc_print!("[FC_Sim][MatchBalanceApplyPending] fixture_id={} session_id={} revision={} tick_budget={} phase=WAITING_FOR_ADVANCE",
                    session.fixture_id, session_id, session.balance_revision, tick_budget);
            }
            let match_clock_before = session.session.snapshot().match_clock_ms;
            let advance_started = std::time::Instant::now();
            session.session.advance(tick_budget as usize);
            session.session.capture_last_ball_owner();
            let advance_elapsed_ms = advance_started.elapsed().as_millis();
            let snapshot = session.session.snapshot();
            if snapshot.match_phase != session.last_logged_phase {
                match snapshot.match_phase.as_str() {
                    "HALF_TIME" => {
                        fc_print!("[FC_SIM_LOG_PHASE] phase=FIRST_HALF_END fixture_id={} session_id={} match_clock_ms={} score={}-{}",
                            session.fixture_id, session_id, snapshot.match_clock_ms,
                            snapshot.home_score, snapshot.away_score);
                        fc_print!("[FC_SIM_LOG_PHASE] phase=HALF_TIME_RELOCATION fixture_id={} session_id={} movement_complete={}",
                            session.fixture_id, session_id, snapshot.half_time_movement_complete);
                    }
                    "FULL_TIME" => {
                        fc_print!("[FC_SIM_LOG_PHASE] phase=FULL_TIME_END fixture_id={} session_id={} match_clock_ms={} score={}-{}",
                            session.fixture_id, session_id, snapshot.match_clock_ms,
                            snapshot.home_score, snapshot.away_score);
                    }
                    _ => {}
                }
                session.last_logged_phase = snapshot.match_phase.clone();
            }
            if session.balance_update_pending {
                let applied = (
                    ShotBarPopulation::fc_sim_live_shot_bar_base(),
                    ShotBarPopulation::fc_sim_live_shot_settle_ms(),
                    BoxMovement::fc_sim_live_box_approach(),
                    BoxMovement::fc_sim_live_box_strike(),
                    MarkerEvasion::fc_sim_live_evasion_offset(),
                    MarkerEvasion::fc_sim_live_evasion_edge(),
                    MarkerEvasion::fc_sim_live_read_span(),
                );
                let clock_delta_ms = snapshot.match_clock_ms.saturating_sub(match_clock_before);
                let tick_advanced = clock_delta_ms > 0;
                fc_print!("[FC_Sim][MatchBalanceTickApplied] fixture_id={} session_id={} revision={} values={{\"shot_bar_base\":{:.3},\"shot_settle_ms\":{},\"box_approach\":{:.3},\"box_strike\":{:.3},\"evasion_offset\":{:.1},\"evasion_edge\":{:.3},\"marking_read_span\":{:.1}}} engine_readback=true applied_at_match_clock_ms={} clock_delta_ms={} tick_budget={} tick_advanced={} phase=POST_BALANCE_UPDATE",
                    session.fixture_id, session_id, session.balance_revision,
                    applied.0, applied.1, applied.2, applied.3, applied.4, applied.5, applied.6,
                    snapshot.match_clock_ms, clock_delta_ms, tick_budget, tick_advanced);
                if !tick_advanced {
                    fc_print!("[FC_Sim][MatchBalanceApplyWarning] fixture_id={} session_id={} revision={} reason=NO_MATCH_CLOCK_ADVANCE settings_readback_confirmed=true",
                        session.fixture_id, session_id, session.balance_revision);
                }
                session.balance_update_pending = false;
            }
            drop(balance_guard);
            if advance_elapsed_ms >= 100 {
                fc_print!("[FC_Sim][LiveAdvancePerfDiag] fixture_id={} session_id={} elapsed_ms={} tick_budget={} match_clock_before_ms={} match_clock_after_ms={} match_clock_delta_ms={} status={} period={} playing_phase={}",
                    session.fixture_id, session_id, advance_elapsed_ms, tick_budget,
                    match_clock_before, snapshot.match_clock_ms,
                    snapshot.match_clock_ms.saturating_sub(match_clock_before),
                    snapshot.status, snapshot.period, snapshot.playing_phase);
            }
            if snapshot.is_finished && !session.finish_logged {
                session.finish_logged = true;
                fc_print!("[FC_Sim][LIVE_MATCH_FINISHED] fixture_id={} session_id={} seed={} home_score={} away_score={} match_clock_ms={} period={} status={} finish_source=ADVANCE_SNAPSHOT",
                    session.fixture_id, session_id, session.seed, snapshot.home_score, snapshot.away_score,
                    snapshot.match_clock_ms, snapshot.period, snapshot.status);
                log_live_shot_diagnostics(&session.fixture_id, session_id as u64, "FINAL_WHISTLE");
            }
            let (events, next_event_count) = session.session.match_events_since(session.last_event_count);
            session.last_event_count = next_event_count;
            Ok(live_snapshot_json(session_id as u64, &session.fixture_id, session.seed, snapshot, events))
        });
        GString::from(result.unwrap_or_else(|error| format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error))).as_str())
    }

    #[func]
    fn advance_half_time_movement(&self, session_id: i64, tick_budget: i64) -> GString {
        if session_id <= 0 || tick_budget <= 0 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"session_id and tick_budget must be positive\"}");
        }
        let result: Result<String, String> = LIVE_MATCH_SESSIONS.with(|sessions| {
            let mut sessions = sessions.borrow_mut();
            let entry = sessions.get_mut(&(session_id as u64))
                .ok_or_else(|| String::from("Unknown live match session ID"))?;
            let complete = entry.session.advance_half_time_movement((tick_budget as usize).min(10_000));
            if complete && !entry.halftime_movement_logged {
                entry.halftime_movement_logged = true;
                fc_print!("[FC_SIM_LOG_PHASE] phase=HALF_TIME_RELOCATION_COMPLETE fixture_id={} session_id={}",
                    entry.fixture_id, session_id);
            }
            let mut snapshot = entry.session.snapshot();
            snapshot.half_time_movement_complete = complete;
            let (events, next_event_count) = entry.session.match_events_since(entry.last_event_count);
            entry.last_event_count = next_event_count;
            Ok(live_snapshot_json(session_id as u64, &entry.fixture_id, entry.seed, snapshot, events))
        });
        GString::from(result.unwrap_or_else(|error| format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error))).as_str())
    }

    #[func]
    fn start_second_half(&self, session_id: i64) -> GString {
        if session_id <= 0 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"session_id must be positive\"}");
        }
        let result: Result<String, String> = LIVE_MATCH_SESSIONS.with(|sessions| {
            let mut sessions = sessions.borrow_mut();
            let entry = sessions.get_mut(&(session_id as u64))
                .ok_or_else(|| String::from("Unknown live match session ID"))?;
            if !entry.session.start_second_half() {
                return Err(String::from("Second half cannot start until halftime movement is complete"));
            }
            entry.session.capture_last_ball_owner();
            let snapshot = entry.session.snapshot();
            if snapshot.match_phase != entry.last_logged_phase {
                if snapshot.match_phase == "SECOND_HALF" {
                    fc_print!("[FC_SIM_LOG_PHASE] phase=SECOND_HALF_START fixture_id={} session_id={} match_clock_ms={}",
                        entry.fixture_id, session_id, snapshot.match_clock_ms);
                }
                entry.last_logged_phase = snapshot.match_phase.clone();
            }
            let (events, next_event_count) = entry.session.match_events_since(entry.last_event_count);
            entry.last_event_count = next_event_count;
            Ok(live_snapshot_json(session_id as u64, &entry.fixture_id, entry.seed, snapshot, events))
        });
        GString::from(result.unwrap_or_else(|error| format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error))).as_str())
    }

    #[func]
    fn queue_live_player_action(&self, session_id: i64, player_id: i64, action: GString) -> GString {
        if session_id <= 0 || player_id <= 0 || player_id > u32::MAX as i64 {
            return GString::from(
                serde_json::json!({
                    "status": "LIVE_ACTION_REJECTED",
                    "error": "session_id and player_id must be positive valid IDs"
                }).to_string().as_str()
            );
        }

        let action_name = action.to_string().trim().to_ascii_lowercase();
        let command = match action_name.as_str() {
            "pass" => UserActionCommand::Pass,
            "shoot" => UserActionCommand::Shoot,
            "dribble" => UserActionCommand::Dribble,
            _ => {
                return GString::from(
                    serde_json::json!({
                        "status": "LIVE_ACTION_REJECTED",
                        "error": "action must be pass, shoot, or dribble"
                    }).to_string().as_str()
                );
            }
        };

        let result = LIVE_MATCH_SESSIONS.with(|sessions| {
            let mut sessions = sessions.borrow_mut();
            let entry = sessions.get_mut(&(session_id as u64))
                .ok_or_else(|| String::from("Unknown live match session ID"))?;
            entry.session.queue_player_action(player_id as u32, command)
                .map_err(|error| format!("Player action rejected: {error:?}"))?;
            Ok::<String, String>(serde_json::json!({
                "status": "LIVE_ACTION_QUEUED",
                "session_id": session_id,
                "player_id": player_id,
                "action": action_name,
            }).to_string())
        });

        let response = match result {
            Ok(json) => json,
            Err(error) => serde_json::json!({
                "status": "LIVE_ACTION_REJECTED",
                "error": error,
            }).to_string(),
        };
        GString::from(response.as_str())
    }

    #[func]
    fn restore_live_ball_possession(&self, session_id: i64, last_owner_id: i64, team_id: i64) -> GString {
        if session_id <= 0 || last_owner_id <= 0 || last_owner_id > u32::MAX as i64
            || team_id < 0 || team_id > u32::MAX as i64 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"invalid possession restore IDs\"}");
        }
        let result = LIVE_MATCH_SESSIONS.with(|sessions| {
            let mut sessions = sessions.borrow_mut();
            let entry = sessions.get_mut(&(session_id as u64))
                .ok_or_else(|| String::from("Unknown live match session ID"))?;
            let assigned_owner_id = entry.session.restore_ball_possession(last_owner_id as u32, team_id as u32)
                .ok_or_else(|| format!("Could not assign saved possession owner={} team={}", last_owner_id, team_id))?;
            let snapshot = entry.session.snapshot();
            let (events, next_event_count) = entry.session.match_events_since(entry.last_event_count);
            entry.last_event_count = next_event_count;
            let raw = live_snapshot_json(session_id as u64, &entry.fixture_id, entry.seed, snapshot, events);
            let mut value: serde_json::Value = serde_json::from_str(&raw)
                .map_err(|error| format!("Could not serialize possession-restored snapshot: {error}"))?;
            value["possession_restored"] = serde_json::json!(true);
            value["restored_owner_id"] = serde_json::json!(assigned_owner_id);
            value["saved_owner_id"] = serde_json::json!(last_owner_id);
            value["saved_owner_team_id"] = serde_json::json!(team_id);
            Ok::<String, String>(value.to_string())
        });
        GString::from(result.unwrap_or_else(|error| serde_json::json!({
            "status": "LIVE_MATCH_FAILED",
            "error": error
        }).to_string()).as_str())
    }

    #[func]
    fn get_live_fixture_snapshot(&self, session_id: i64) -> GString {
        if session_id <= 0 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"session_id must be positive\"}");
        }
        let result = LIVE_MATCH_SESSIONS.with(|sessions| {
            let mut sessions = sessions.borrow_mut();
            let Some(session) = sessions.get_mut(&(session_id as u64)) else { return Err(String::from("Unknown live match session ID")); };
            let snapshot = session.session.snapshot();
            let (events, next_event_count) = session.session.match_events_since(session.last_event_count);
            session.last_event_count = next_event_count;
            Ok(live_snapshot_json(session_id as u64, &session.fixture_id, session.seed, snapshot, events))
        });
        GString::from(result.unwrap_or_else(|error| format!("{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error))).as_str())
    }

    #[func]
    fn cancel_live_fixture(&self, session_id: i64) -> GString {
        if session_id <= 0 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"session_id must be positive\"}");
        }
        let removed = LIVE_MATCH_SESSIONS.with(|sessions| {
            sessions.borrow_mut().remove(&(session_id as u64)).is_some()
        });
        if removed {
            LiveMatchBalance::clear();
            GString::from("{\"status\":\"LIVE_MATCH_CANCELLED\"}")
        } else {
            GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"Unknown live match session ID\"}")
        }
    }

    #[func]
    fn finish_live_fixture(&self, session_id: i64) -> GString {
        if session_id <= 0 {
            return GString::from("{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"session_id must be positive\"}");
        }
        let result = LIVE_MATCH_SESSIONS.with(|sessions| -> Result<String, String> {
            let mut sessions = sessions.borrow_mut();
            let entry = sessions.get(&(session_id as u64))
                .ok_or_else(|| String::from("Unknown live match session ID"))?;
            if !entry.session.snapshot().is_finished {
                return Err(String::from("Cannot finish live fixture before the final whistle"));
            }
            let entry = sessions.remove(&(session_id as u64))
                .ok_or_else(|| String::from("Live match session disappeared during finish"))?;
            let final_snapshot = entry.session.snapshot();
            if !entry.finish_logged {
                fc_print!("[FC_Sim][LIVE_MATCH_FINISHED] fixture_id={} session_id={} seed={} home_score={} away_score={} match_clock_ms={} period={} status={} finish_source=FINISH_CALL",
                    entry.fixture_id, session_id, entry.seed, final_snapshot.home_score, final_snapshot.away_score,
                    final_snapshot.match_clock_ms, final_snapshot.period, final_snapshot.status);
                log_live_shot_diagnostics(&entry.fixture_id, session_id as u64, "FINISH_CALL");
            }
            let home_ids = entry.home_player_ids;
            let away_ids = entry.away_player_ids;
            let career_player_metadata = entry.career_player_metadata;
            let home_set: std::collections::HashSet<u32> = home_ids.iter().copied().collect();
            let all_ids: Vec<u32> = home_ids.iter().chain(away_ids.iter()).copied().collect();
            let result = entry.session.into_result();
            let mut physical_players = entry.physical_players;
            let mut physical_state_updates = serde_json::Map::new();
            for (player_id, player) in physical_players.iter_mut() {
                let stats = result.player_stats.get(player_id);
                let appeared = result.physical_snapshots.get(player_id)
                    .map(|snapshot| snapshot.minutes_played > 0.0)
                    .unwrap_or_else(|| stats.map(|line| line.minutes_played > 0).unwrap_or(false));
                apply_fc_sim_disciplinary_result(
                    player,
                    stats.map(|line| line.yellow_cards).unwrap_or(0),
                    stats.map(|line| line.red_cards).unwrap_or(0),
                    appeared,
                    true,
                );
                player.load.daily_decay(entry.match_date);
                if let Some(snapshot) = result.physical_snapshots.get(player_id) {
                    player.on_match_exertion(MatchExertionInputs {
                        minutes: snapshot.minutes_played,
                        starting_condition: snapshot.starting_condition,
                        final_match_energy: snapshot.final_match_energy,
                        high_intensity_load_hint: snapshot.high_intensity_load_hint,
                        injury: snapshot.injury,
                    }, entry.match_date, false);
                }
                physical_state_updates.insert(player_id.to_string(), serialize_fc_physical_state(player));
            }
            let score = result.score.as_ref()
                .ok_or_else(|| String::from("Open Football returned no final score"))?;
            let metadata: serde_json::Value = serde_json::from_str(&build_player_metadata_json_with_extra(&all_ids, career_player_metadata.as_ref())?)
                .map_err(|error| format!("Could not parse final player metadata: {error}"))?;
            let mut player_records = Vec::with_capacity(all_ids.len());
            for player_id in all_ids.iter().copied() {
                let stats = result.player_stats.get(&player_id);
                let physical = result.physical_snapshots.get(&player_id);
                let minutes_played = physical
                    .map(|snapshot| snapshot.minutes_played.round().clamp(0.0, 65535.0) as u16)
                    .or_else(|| stats.map(|line| line.minutes_played))
                    .unwrap_or(0);
                let team_id = if home_set.contains(&player_id) { 1 } else { 2 };
                player_records.push(serde_json::json!({
                    "native_id": player_id, "team_id": team_id,
                    "appeared": minutes_played > 0 || physical.is_some(),
                    "minutes_played": minutes_played,
                    "goals": stats.map(|line| line.goals).unwrap_or(0),
                    "assists": stats.map(|line| line.assists).unwrap_or(0),
                    "own_goals": stats.map(|line| line.own_goals).unwrap_or(0),
                    "shots_total": stats.map(|line| line.shots_total).unwrap_or(0),
                    "shots_on_target": stats.map(|line| line.shots_on_target).unwrap_or(0),
                    "passes_attempted": stats.map(|line| line.passes_attempted).unwrap_or(0),
                    "passes_completed": stats.map(|line| line.passes_completed).unwrap_or(0),
                    "tackles": stats.map(|line| line.tackles).unwrap_or(0),
                    "interceptions": stats.map(|line| line.interceptions).unwrap_or(0),
                    "saves": stats.map(|line| line.saves).unwrap_or(0),
            "shots_faced": stats.map(|line| line.shots_faced).unwrap_or(0),
            "blocks": stats.map(|line| line.blocks).unwrap_or(0),
            "clearances": stats.map(|line| line.clearances).unwrap_or(0),
                    "fouls": stats.map(|line| line.fouls).unwrap_or(0),
                    "yellow_cards": stats.map(|line| line.yellow_cards).unwrap_or(0),
                    "red_cards": stats.map(|line| line.red_cards).unwrap_or(0),
                    "match_rating": stats.map(|line| line.match_rating).unwrap_or(0.0),
                    "xg": stats.map(|line| line.xg).unwrap_or(0.0),
                    "key_passes": stats.map(|line| line.key_passes).unwrap_or(0),
                    "progressive_passes": stats.map(|line| line.progressive_passes).unwrap_or(0),
                    "successful_dribbles": stats.map(|line| line.successful_dribbles).unwrap_or(0),
                    "attempted_dribbles": stats.map(|line| line.attempted_dribbles).unwrap_or(0),
                    "injury_recorded": physical.and_then(|snapshot| snapshot.injury).is_some(),
                    "starting_condition": physical.map(|snapshot| snapshot.starting_condition).unwrap_or(0),
                    "final_match_energy": physical.map(|snapshot| snapshot.final_match_energy).unwrap_or(0)
                }));
            }
            let substitutions: Vec<serde_json::Value> = result.substitutions.iter().map(|sub| {
                serde_json::json!({
                    "team_id": sub.team_id,
                    "player_out_native_id": sub.player_out_id,
                    "player_in_native_id": sub.player_in_id,
                    "match_time_ms": sub.match_time_ms,
                    "reason": format!("{:?}", sub.reason)
                })
            }).collect();
            let payload = serde_json::json!({
                "status": "MATCH_DATA_OK",
                "schema_version": 10,
                "player_physical_states": serde_json::Value::Object(physical_state_updates),
                "field_width": 840,
                "field_height": 545,
                "home_score": score.home_team.get(),
                "away_score": score.away_team.get(),
                "duration_ms": result.match_time_ms,
                "players": metadata,
                "player_match_stats": player_records,
                "substitutions": substitutions
            });
            fc_print!("[FC_Sim][LIVE_MATCH_FINALIZED] fixture_id={} session_id={} home_score={} away_score={} duration_ms={} player_records={} substitutions={} status=MATCH_DATA_OK",
                entry.fixture_id, session_id, score.home_team.get(), score.away_team.get(),
                result.match_time_ms, player_records.len(), substitutions.len());
            serde_json::to_string(&payload)
                .map_err(|error| format!("Could not serialize completed live fixture: {error}"))
        });
        LiveMatchBalance::clear();
        GString::from(result.unwrap_or_else(|error| format!(
            "{{\"status\":\"LIVE_MATCH_FAILED\",\"error\":\"{}\"}}",
            escape_json_string(&error)
        )).as_str())
    }

    #[func]
    fn simulate_kleague_match_data(&self, home_club_id: GString, away_club_id: GString, player_states_json: GString) -> GString {
        match run_kleague_match_data(home_club_id.to_string().as_str(), away_club_id.to_string().as_str(), player_states_json.to_string().as_str()) {
            Ok(data) => GString::from(data.as_str()),
            Err(error) => {
                let message = format!("{{\"status\":\"KLEAGUE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error));
                GString::from(message.as_str())
            }
        }
    }

    #[func]
    fn simulate_fixture_match_data(&self, fixture_id: GString, match_date: GString, home_club_id: GString, away_club_id: GString, player_states_json: GString) -> GString {
        match run_fixture_match_data(
            fixture_id.to_string().as_str(),
            match_date.to_string().as_str(),
            home_club_id.to_string().as_str(),
            away_club_id.to_string().as_str(),
            player_states_json.to_string().as_str()
        ) {
            Ok(data) => GString::from(data.as_str()),
            Err(error) => {
                let message = format!("{{\"status\":\"KLEAGUE_MATCH_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error));
                GString::from(message.as_str())
            }
        }
    }

    #[func]
    fn simulate_scheduled_fixture_match_data(&self, fixture_id: GString, match_date: GString, home_club_id: GString, away_club_id: GString, player_states_json: GString) -> GString {
        match run_scheduled_fixture_match_data(
            fixture_id.to_string().as_str(),
            match_date.to_string().as_str(),
            home_club_id.to_string().as_str(),
            away_club_id.to_string().as_str(),
            player_states_json.to_string().as_str()
        ) {
            Ok(data) => GString::from(data.as_str()),
            Err(error) => GString::from(format!(
                "{{\"status\":\"SCHEDULE_MATCH_FAILED\",\"error\":\"{}\"}}",
                escape_json_string(&error)
            ).as_str())
        }
    }

    #[func]
    fn simulate_fixture_batch_match_data(&self, fixtures_json: GString, player_states_json: GString) -> GString {
        match run_fixture_batch_match_data(
            fixtures_json.to_string().as_str(),
            player_states_json.to_string().as_str()
        ) {
            Ok(data) => GString::from(data.as_str()),
            Err(error) => GString::from(format!(
                "{{\"status\":\"BATCH_MATCH_DATA_FAILED\",\"error\":\"{}\"}}",
                escape_json_string(&error)
            ).as_str())
        }
    }

    #[func]
    fn simulate_demo_match_data(&self) -> GString {
        match run_demo_match_data() {
            Ok(data) => GString::from(data.as_str()),
            Err(error) => {
                let message = format!("{{\"status\":\"MATCH_DATA_FAILED\",\"error\":\"{}\"}}", error.replace('\\', "\\\\").replace('"', "\\\"").replace('\n', " "));
                GString::from(message.as_str())
            }
        }
    }
}


const KLEAGUE_PLAYERS_JSON: &str = include_str!("../../data/k_league_2027/runtime_players.json");
const KLEAGUE_TEAMS_JSON: &str = include_str!("../../data/k_league_2027/runtime_teams.json");

// Immutable season databases are shared by every scheduled fixture. Cache their
// parsed JSON once so a matchday does not repeatedly parse the full 679-player roster.
fn cached_kleague_players() -> Result<&'static serde_json::Value, String> {
    static CACHE: std::sync::OnceLock<Result<serde_json::Value, String>> = std::sync::OnceLock::new();
    CACHE.get_or_init(|| serde_json::from_str(KLEAGUE_PLAYERS_JSON)
        .map_err(|error| format!("Could not parse K League player database: {error}")))
        .as_ref()
        .map_err(|error| error.clone())
}

fn cached_kleague_teams() -> Result<&'static serde_json::Value, String> {
    static CACHE: std::sync::OnceLock<Result<serde_json::Value, String>> = std::sync::OnceLock::new();
    CACHE.get_or_init(|| serde_json::from_str(KLEAGUE_TEAMS_JSON)
        .map_err(|error| format!("Could not parse K League team database: {error}")))
        .as_ref()
        .map_err(|error| error.clone())
}

fn fm_value(stats: &serde_json::Value, key: &str, fallback: &str) -> f32 {
    stats.get(key).and_then(|v| v.as_f64()).map(|v| v as f32)
        .or_else(|| stats.get(fallback).and_then(|v| v.as_f64()).map(|v| v as f32))
        .unwrap_or(50.0)
}

fn fm_skill(stats: &serde_json::Value, key: &str, fallback: &str) -> f32 {
    let value = fm_value(stats, key, fallback).clamp(1.0, 99.0);
    1.0 + (value - 1.0) * (19.0 / 98.0)
}

fn fm_ability(value: &serde_json::Value, key: &str, fallback: u8) -> u8 {
    let raw = value.get(key).and_then(|v| v.as_f64()).unwrap_or(fallback as f64) as f32;
    (1.0 + (raw.clamp(1.0, 99.0) - 1.0) * (199.0 / 98.0)).round() as u8
}


fn native_position_from_fm_code(code: &str) -> Option<PlayerPositionType> {
    use PlayerPositionType::*;
    Some(match code {
        "GK" => Goalkeeper,
        "SW" => Sweeper,
        "DL" => DefenderLeft,
        "DCL" => DefenderCenterLeft,
        "DC" => DefenderCenter,
        "DCR" => DefenderCenterRight,
        "DR" => DefenderRight,
        "DM" => DefensiveMidfielder,
        "ML" => MidfielderLeft,
        "MCL" => MidfielderCenterLeft,
        "MC" => MidfielderCenter,
        "MCR" => MidfielderCenterRight,
        "MR" => MidfielderRight,
        "AML" => AttackingMidfielderLeft,
        "AMC" => AttackingMidfielderCenter,
        "AMR" => AttackingMidfielderRight,
        "WL" | "WBL" => WingbackLeft,
        "WR" | "WBR" => WingbackRight,
        "ST" => Striker,
        "FL" => ForwardLeft,
        "FC" => ForwardCenter,
        "FR" => ForwardRight,
        _ => return None,
    })
}

fn native_positions_from_fm_row(row: &serde_json::Value) -> Vec<PlayerPosition> {
    let mut positions = Vec::new();
    if let Some(codes) = row.get("fm_positions").and_then(|value| value.as_array()) {
        for code in codes.iter().filter_map(|value| value.as_str()) {
            if let Some(position) = native_position_from_fm_code(code) {
                if !positions.iter().any(|entry: &PlayerPosition| entry.position == position) {
                    let level = row.get("fm_position_levels")
                        .and_then(|levels| levels.get(code))
                        .and_then(|value| value.as_u64())
                        .unwrap_or(10)
                        .clamp(0, 20) as u8;
                    positions.push(PlayerPosition { position, level });
                }
            }
        }
    }
    positions
}

fn native_coach_card_from_tactics(tactics: &Tactics) -> CoachCard {
    // Feed Open Football's own formation-derived style signals into the
    // existing match-day coach plan. GamePlan has no separate counter-press
    // dial, so retain neutral values for width, tempo and directness, which
    // the source Tactics API does not expose as individual accessors.
    let mut card = CoachCard::neutral();
    card.preference = GamePlan::from_dials([
        tactics.defensive_line_height(),
        tactics.pressing_intensity(),
        tactics.compactness(),
        0.5, // width: no direct Tactics accessor
        0.5, // tempo: no direct Tactics accessor
        0.5, // directness: no direct Tactics accessor
        tactics.commitment(),
    ]);
    card
}

fn native_tactic_from_team(team: &serde_json::Value) -> Option<MatchTacticType> {
    let raw = team.get("formation").and_then(|value| value.as_str())
        .or_else(|| team.get("tactic").and_then(|value| value.as_str()))?;
    let normalized = raw.trim().to_ascii_uppercase().replace('-', "").replace('_', "").replace(' ', "");
    Some(match normalized.as_str() {
        "442" | "T442" => MatchTacticType::T442,
        "433" | "T433" => MatchTacticType::T433,
        "451" | "T451" => MatchTacticType::T451,
        "4231" | "T4231" => MatchTacticType::T4231,
        "352" | "T352" => MatchTacticType::T352,
        "442DIAMOND" | "T442DIAMOND" => MatchTacticType::T442Diamond,
        "442DIAMONDWIDE" | "T442DIAMONDWIDE" => MatchTacticType::T442DiamondWide,
        "442NARROW" | "T442NARROW" => MatchTacticType::T442Narrow,
        "4141" | "T4141" => MatchTacticType::T4141,
        "4411" | "T4411" => MatchTacticType::T4411,
        "343" | "T343" => MatchTacticType::T343,
        "1333" | "T1333" => MatchTacticType::T1333,
        "4312" | "T4312" => MatchTacticType::T4312,
        "4222" | "T4222" => MatchTacticType::T4222,
        _ => return None,
    })
}

fn native_position_for_group(group: &str) -> PlayerPositionType {
    match group {
        "GK" => PlayerPositionType::Goalkeeper,
        "DF" => PlayerPositionType::DefenderCenter,
        "MF" => PlayerPositionType::MidfielderCenter,
        "FW" => PlayerPositionType::Striker,
        _ => PlayerPositionType::MidfielderCenter,
    }
}

fn native_group_for_position(position: PlayerPositionType) -> &'static str {
    use PlayerPositionType::*;
    match position {
        Goalkeeper => "GK",
        Sweeper | DefenderLeft | DefenderCenterLeft | DefenderCenter | DefenderCenterRight | DefenderRight
        | WingbackLeft | WingbackRight => "DF",
        DefensiveMidfielder | MidfielderLeft | MidfielderCenterLeft | MidfielderCenter
        | MidfielderCenterRight | MidfielderRight | AttackingMidfielderLeft
        | AttackingMidfielderCenter | AttackingMidfielderRight => "MF",
        Striker | ForwardLeft | ForwardCenter | ForwardRight => "FW",
    }
}

const FM_TECHNICAL_KEYS: [&str; 14] = ["corners","crossing","dribbling","finishing","first_touch","free_kick_taking","heading","long_shots","long_throws","marking","passing","penalty_taking","tackling","technique"];
const FM_MENTAL_KEYS: [&str; 14] = ["aggression","anticipation","bravery","composure","concentration","decisions","determination","flair","leadership","off_the_ball","positioning","teamwork","vision","work_rate"];
const FM_PHYSICAL_KEYS: [&str; 8] = ["acceleration","agility","balance","jumping_reach","natural_fitness","pace","stamina","strength"];
const FM_GOALKEEPING_KEYS: [&str; 11] = ["aerial_reach","command_of_area","communication","eccentricity","handling","kicking","one_on_ones","reflexes","rushing_out","punching","throwing"];

fn validate_fm_source_attributes(player: &serde_json::Value) -> Result<(), String> {
    let player_id = player.get("player_id").and_then(|v| v.as_str()).unwrap_or("UNKNOWN");
    let groups = player.get("source_attributes").and_then(|v| v.as_object())
        .ok_or_else(|| format!("Player {player_id}: source_attributes missing or not an object"))?;
    for (group_name, keys) in [("technical", &FM_TECHNICAL_KEYS[..]), ("mental", &FM_MENTAL_KEYS[..]), ("physical", &FM_PHYSICAL_KEYS[..])] {
        let values = groups.get(group_name).and_then(|v| v.as_object())
            .ok_or_else(|| format!("Player {player_id}: source_attributes.{group_name} missing"))?;
        for key in keys {
            let value = values.get(*key).and_then(|v| v.as_f64())
                .ok_or_else(|| format!("Player {player_id}: {group_name}.{key} missing or non-numeric"))?;
            if !(1.0..=99.0).contains(&value) {
                return Err(format!("Player {player_id}: {group_name}.{key}={value} outside FM 1..99"));
            }
        }
    }
    let goalkeeper = groups.get("goalkeeping").and_then(|v| v.as_object())
        .ok_or_else(|| format!("Player {player_id}: source_attributes.goalkeeping missing"))?;
    if player.get("position").and_then(|v| v.as_str()) == Some("GK") {
        for key in FM_GOALKEEPING_KEYS {
            let value = goalkeeper.get(key).and_then(|v| v.as_f64())
                .ok_or_else(|| format!("Player {player_id}: goalkeeping.{key} missing or non-numeric"))?;
            if !(1.0..=99.0).contains(&value) {
                return Err(format!("Player {player_id}: goalkeeping.{key}={value} outside FM 1..99"));
            }
        }
    } else if !goalkeeper.is_empty() {
        return Err(format!("Player {player_id}: non-goalkeeper has goalkeeper source attributes"));
    }
    Ok(())
}

fn fm_source_value(player: &serde_json::Value, group: &str, key: &str) -> f32 {
    player.get("source_attributes")
        .and_then(|attributes| attributes.get(group))
        .and_then(|values| values.get(key))
        .and_then(|value| value.as_f64())
        .unwrap_or(0.0) as f32
}

fn fm_skill_from_raw(raw: f64) -> f32 {
    1.0 + (raw.clamp(1.0, 99.0) as f32 - 1.0) * (19.0 / 98.0)
}

fn fm_skill_from_group(player: &serde_json::Value, group: &str, key: &str) -> f32 {
    let raw = player.get("source_attributes")
        .and_then(|attributes| attributes.get(group))
        .and_then(|values| values.get(key))
        .and_then(|value| value.as_f64())
        .unwrap_or(50.0) as f32;
    fm_skill_from_raw(raw as f64)
}

fn build_fm_skills(player: &serde_json::Value) -> PlayerSkills {
    let mut skills = PlayerSkills::default();
    let t = &mut skills.technical;
    t.corners = fm_skill_from_group(player, "technical", "corners");
    t.crossing = fm_skill_from_group(player, "technical", "crossing");
    t.dribbling = fm_skill_from_group(player, "technical", "dribbling");
    t.finishing = fm_skill_from_group(player, "technical", "finishing");
    t.first_touch = fm_skill_from_group(player, "technical", "first_touch");
    t.free_kicks = fm_skill_from_group(player, "technical", "free_kick_taking");
    t.heading = fm_skill_from_group(player, "technical", "heading");
    t.long_shots = fm_skill_from_group(player, "technical", "long_shots");
    t.long_throws = fm_skill_from_group(player, "technical", "long_throws");
    t.marking = fm_skill_from_group(player, "technical", "marking");
    t.passing = fm_skill_from_group(player, "technical", "passing");
    t.penalty_taking = fm_skill_from_group(player, "technical", "penalty_taking");
    t.tackling = fm_skill_from_group(player, "technical", "tackling");
    t.technique = fm_skill_from_group(player, "technical", "technique");

    let m = &mut skills.mental;
    m.aggression = fm_skill_from_group(player, "mental", "aggression");
    m.anticipation = fm_skill_from_group(player, "mental", "anticipation");
    m.bravery = fm_skill_from_group(player, "mental", "bravery");
    m.composure = fm_skill_from_group(player, "mental", "composure");
    m.concentration = fm_skill_from_group(player, "mental", "concentration");
    m.decisions = fm_skill_from_group(player, "mental", "decisions");
    m.determination = fm_skill_from_group(player, "mental", "determination");
    m.flair = fm_skill_from_group(player, "mental", "flair");
    m.leadership = fm_skill_from_group(player, "mental", "leadership");
    m.off_the_ball = fm_skill_from_group(player, "mental", "off_the_ball");
    m.positioning = fm_skill_from_group(player, "mental", "positioning");
    m.teamwork = fm_skill_from_group(player, "mental", "teamwork");
    m.vision = fm_skill_from_group(player, "mental", "vision");
    m.work_rate = fm_skill_from_group(player, "mental", "work_rate");

    let p = &mut skills.physical;
    p.acceleration = fm_skill_from_group(player, "physical", "acceleration");
    p.agility = fm_skill_from_group(player, "physical", "agility");
    p.balance = fm_skill_from_group(player, "physical", "balance");
    p.jumping = fm_skill_from_group(player, "physical", "jumping_reach");
    p.natural_fitness = fm_skill_from_group(player, "physical", "natural_fitness");
    p.pace = fm_skill_from_group(player, "physical", "pace");
    p.stamina = fm_skill_from_group(player, "physical", "stamina");
    p.strength = fm_skill_from_group(player, "physical", "strength");

    // FM supplies 11 native goalkeeper attributes. The engine's two additional
    // goalkeeper touch/distribution fields use the semantically matching technical source.
    if player.get("source_attributes").and_then(|v| v.get("goalkeeping")).and_then(|v| v.as_object()).map(|v| !v.is_empty()).unwrap_or(false) {
        let g = &mut skills.goalkeeping;
        g.aerial_reach = fm_skill_from_group(player, "goalkeeping", "aerial_reach");
        g.command_of_area = fm_skill_from_group(player, "goalkeeping", "command_of_area");
        g.communication = fm_skill_from_group(player, "goalkeeping", "communication");
        g.eccentricity = fm_skill_from_group(player, "goalkeeping", "eccentricity");
        g.first_touch = fm_skill_from_group(player, "technical", "first_touch");
        g.handling = fm_skill_from_group(player, "goalkeeping", "handling");
        g.kicking = fm_skill_from_group(player, "goalkeeping", "kicking");
        g.one_on_ones = fm_skill_from_group(player, "goalkeeping", "one_on_ones");
        g.passing = fm_skill_from_group(player, "technical", "passing");
        g.punching = fm_skill_from_group(player, "goalkeeping", "punching");
        g.reflexes = fm_skill_from_group(player, "goalkeeping", "reflexes");
        g.rushing_out = fm_skill_from_group(player, "goalkeeping", "rushing_out");
        g.throwing = fm_skill_from_group(player, "goalkeeping", "throwing");
    }
    skills
}

fn build_fm_skills_from_legacy_stats(stats: &serde_json::Value) -> PlayerSkills {
    let mut skills = PlayerSkills::default();
    let t = &mut skills.technical;
    t.corners = fm_skill(stats, "crossing", "passing");
    t.crossing = fm_skill(stats, "crossing", "passing");
    t.dribbling = fm_skill(stats, "dribbling", "ball_control");
    t.finishing = fm_skill(stats, "finishing", "shooting");
    t.first_touch = fm_skill(stats, "ball_control", "dribbling");
    t.free_kicks = fm_skill(stats, "shooting", "passing");
    t.heading = fm_skill(stats, "physical", "strength");
    t.long_shots = fm_skill(stats, "shooting", "finishing");
    t.long_throws = fm_skill(stats, "passing", "ball_control");
    t.marking = fm_skill(stats, "marking", "defending");
    t.passing = fm_skill(stats, "passing", "vision");
    t.penalty_taking = fm_skill(stats, "finishing", "shooting");
    t.tackling = fm_skill(stats, "tackling", "defending");
    t.technique = fm_skill(stats, "ball_control", "dribbling");

    let m = &mut skills.mental;
    m.aggression = fm_skill(stats, "work_rate", "physical");
    m.anticipation = fm_skill(stats, "positioning", "vision");
    m.bravery = fm_skill(stats, "physical", "strength");
    m.composure = fm_skill(stats, "composure", "vision");
    m.concentration = fm_skill(stats, "composure", "positioning");
    m.decisions = fm_skill(stats, "vision", "passing");
    m.determination = fm_skill(stats, "work_rate", "stamina");
    m.flair = fm_skill(stats, "dribbling", "ball_control");
    m.leadership = fm_skill(stats, "work_rate", "composure");
    m.off_the_ball = fm_skill(stats, "positioning", "vision");
    m.positioning = fm_skill(stats, "positioning", "defending");
    m.teamwork = fm_skill(stats, "work_rate", "passing");
    m.vision = fm_skill(stats, "vision", "passing");
    m.work_rate = fm_skill(stats, "work_rate", "stamina");

    let p = &mut skills.physical;
    p.acceleration = fm_skill(stats, "acceleration", "pace");
    p.agility = fm_skill(stats, "agility", "acceleration");
    p.balance = fm_skill(stats, "agility", "physical");
    p.jumping = fm_skill(stats, "physical", "strength");
    p.natural_fitness = fm_skill(stats, "stamina", "physical");
    p.pace = fm_skill(stats, "sprint_speed", "pace");
    p.stamina = fm_skill(stats, "stamina", "physical");
    p.strength = fm_skill(stats, "strength", "physical");

    let g = &mut skills.goalkeeping;
    g.aerial_reach = fm_skill(stats, "goalkeeping", "handling");
    g.command_of_area = fm_skill(stats, "handling", "goalkeeping");
    g.communication = fm_skill(stats, "handling", "goalkeeping");
    g.eccentricity = fm_skill(stats, "goalkeeping", "handling");
    g.first_touch = fm_skill(stats, "ball_control", "passing");
    g.handling = fm_skill(stats, "handling", "goalkeeping");
    g.kicking = fm_skill(stats, "passing", "goalkeeping");
    g.one_on_ones = fm_skill(stats, "reflexes", "goalkeeping");
    g.passing = fm_skill(stats, "passing", "ball_control");
    g.punching = fm_skill(stats, "handling", "goalkeeping");
    g.reflexes = fm_skill(stats, "reflexes", "goalkeeping");
    g.rushing_out = fm_skill(stats, "positioning", "goalkeeping");
    g.throwing = fm_skill(stats, "handling", "goalkeeping");
    skills
}


fn player_load_from_json(value: Option<&serde_json::Value>) -> PlayerLoad {
    let Some(value) = value.filter(|value| value.is_object()) else {
        return PlayerLoad::new();
    };
    let f = |key: &str| value.get(key).and_then(|v| v.as_f64())
        .filter(|v| v.is_finite()).unwrap_or(0.0).clamp(0.0, 1_000_000.0) as f32;
    PlayerLoad {
        minutes_last_7: f("minutes_last_7"),
        minutes_last_30: f("minutes_last_30"),
        friendly_minutes_last_30: f("friendly_minutes_last_30"),
        matches_last_14_bits: value.get("matches_last_14_bits").and_then(|v| v.as_u64()).unwrap_or(0).min(u16::MAX as u64) as u16,
        form_rating: f("form_rating").clamp(0.0, 10.0),
        last_decay_day_ordinal: value.get("last_decay_day_ordinal").and_then(|v| v.as_i64()).unwrap_or(0).clamp(0, i32::MAX as i64) as i32,
        physical_load_7: f("physical_load_7"),
        physical_load_30: f("physical_load_30"),
        high_intensity_load_7: f("high_intensity_load_7"),
        recovery_debt: f("recovery_debt"),
        last_match_load: f("last_match_load"),
    }
}

fn apply_fc_sim_disciplinary_result(
    player: &mut Player,
    yellow_cards: u16,
    red_cards: u16,
    appeared: bool,
    competitive: bool,
) -> u8 {
    if !competitive {
        return 0;
    }
    // Match statistics are stored as u16; the upstream discipline API uses
    // u8. Saturate at the API boundary rather than panicking or truncating.
    let yellow_cards = yellow_cards.min(u16::from(u8::MAX)) as u8;
    let red_cards = red_cards.min(u16::from(u8::MAX)) as u8;
    let family = player.player_attributes.discipline.awaiting;
    // A previously suspended player serves a fixture only when his team
    // completed a competitive match without him. New cards are applied
    // afterward, so a red card cannot be served on the match that caused it.
    if !appeared && player.is_suspended_in(family) {
        player.serve_suspension_match(family);
    }
    player.on_match_disciplinary_result(
        yellow_cards,
        red_cards,
        YELLOW_CARD_BAN_THRESHOLD,
        family,
    )
}

fn serialize_fc_physical_state(player: &Player) -> serde_json::Value {
    let attributes = &player.player_attributes;
    let load = &player.load;
    serde_json::json!({
        "condition": attributes.condition.max(0),
        "fitness": attributes.fitness.max(0),
        "is_injured": attributes.is_injured,
        "is_banned": attributes.is_banned,
        "of_player_attributes": serde_json::to_value(attributes).unwrap_or(serde_json::Value::Null),
        "of_player_skills": serde_json::to_value(&player.skills).unwrap_or(serde_json::Value::Null),
        "of_player_training": serde_json::json!({
            "training_performance": player.training.training_performance,
            "sessions_completed": player.training.sessions_completed
        }),
        "of_player_development": serde_json::to_value(&player.development).unwrap_or(serde_json::Value::Null),
        "of_player_load": {
            "minutes_last_7": load.minutes_last_7,
            "minutes_last_30": load.minutes_last_30,
            "friendly_minutes_last_30": load.friendly_minutes_last_30,
            "matches_last_14_bits": load.matches_last_14_bits,
            "form_rating": load.form_rating,
            "last_decay_day_ordinal": load.last_decay_day_ordinal,
            "physical_load_7": load.physical_load_7,
            "physical_load_30": load.physical_load_30,
            "high_intensity_load_7": load.high_intensity_load_7,
            "recovery_debt": load.recovery_debt,
            "last_match_load": load.last_match_load
        }
    })
}

fn merge_json_objects(base: &mut serde_json::Value, overlay: &serde_json::Value) {
    let (Some(base_map), Some(overlay_map)) = (base.as_object_mut(), overlay.as_object()) else {
        *base = overlay.clone();
        return;
    };
    for (key, overlay_value) in overlay_map {
        if let Some(base_value) = base_map.get_mut(key) {
            if base_value.is_object() && overlay_value.is_object() {
                merge_json_objects(base_value, overlay_value);
            } else {
                *base_value = overlay_value.clone();
            }
        } else {
            base_map.insert(key.clone(), overlay_value.clone());
        }
    }
}

// Godot's JSON bridge can round-trip integral values from a Dictionary as
// floating-point JSON numbers (for example 0.0). Open Football's persisted
// PlayerAttributes schema uses integer fields, so normalize only finite,
// whole-valued numbers before deserializing the snapshot.
fn normalize_integral_json_numbers(value: &mut serde_json::Value) {
    match value {
        serde_json::Value::Object(map) => {
            for child in map.values_mut() {
                normalize_integral_json_numbers(child);
            }
        }
        serde_json::Value::Array(items) => {
            for child in items {
                normalize_integral_json_numbers(child);
            }
        }
        serde_json::Value::Number(number) if number.is_f64() => {
            if let Some(value) = number.as_f64() {
                if value.is_finite()
                    && value.fract() == 0.0
                    && value >= i64::MIN as f64
                    && value <= i64::MAX as f64
                {
                    *number = serde_json::Number::from(value as i64);
                }
            }
        }
        _ => {}
    }
}

fn build_fm_player_for_selection(
    row: &serde_json::Value,
    player_states: &serde_json::Value,
) -> Result<open_football_core::Player, String> {
    let raw_id = row.get("player_id").and_then(|v| v.as_str()).unwrap_or("0");
    let player_id = row.get("native_id").and_then(json_number_to_u64_exact)
        .filter(|value| *value > 0 && *value <= u32::MAX as u64)
        .map(|value| value as u32)
        .or_else(|| raw_id.parse::<u32>().ok())
        .or_else(|| row.get("fm_player_id").and_then(|v| v.as_str()).and_then(|value| value.parse::<u32>().ok()))
        .ok_or_else(|| format!("Invalid native/FM player id for {raw_id}"))?;
    let name = row.get("name").and_then(|v| v.as_str()).unwrap_or("Unknown Player");
    let state_key = player_id.to_string();
    let player_state = player_states.get(&state_key);
    let condition = player_state.and_then(|value| value.get("condition")).and_then(|value| value.as_i64()).unwrap_or(9000).clamp(0, 10000) as i16;
    let fitness = player_state.and_then(|value| value.get("fitness")).and_then(|value| value.as_i64()).unwrap_or(9000).clamp(0, 10000) as i16;
    let is_injured = player_state.and_then(|value| value.get("is_injured")).and_then(|value| value.as_bool()).unwrap_or(false);
    let is_banned = player_state.and_then(|value| value.get("is_banned")).and_then(|value| value.as_bool()).unwrap_or(false);
    if row.get("is_career_player").and_then(|value| value.as_bool()) == Some(true) {
        fc_print!("[FC_Sim][PlayerStateMap] player={} native_id={} condition={} fitness={} is_injured={} is_banned={} source=FC_Sim_PlayerCareerState", name, player_id, condition, fitness, is_injured, is_banned);
    }
    let age = row.get("age").and_then(|v| v.as_u64()).unwrap_or(25).clamp(16, 45) as i32;
    let is_career_player = row.get("is_career_player").and_then(|value| value.as_bool()) == Some(true);
    let birth_month = if is_career_player { 1 } else { 6 };
    let birth_date = NaiveDate::from_ymd_opt(2027 - age, birth_month, 1)
        .ok_or_else(|| format!("Invalid birth date for {name}"))?;
    let empty_stats = serde_json::Value::Null;
    let stats = row.get("stats").unwrap_or(&empty_stats);
    let mut skills = if row.get("source_attributes").is_some() {
        validate_fm_source_attributes(row)?;
        build_fm_skills(row)
    } else {
        // Transitional fallback for older runtime DB files.
        build_fm_skills_from_legacy_stats(stats)
    };
    if let Some(saved_skills) = player_state.and_then(|value| value.get("of_player_skills")) {
        // New career saves may contain an empty skills object before the first
        // official training session. Treat it as an uninitialized legacy value.
        // For partial saves, merge onto the source-derived baseline so missing
        // skill groups/fields do not make the entire career player unloadable.
        if !saved_skills.is_null() {
            let mut merged_skills = serde_json::to_value(&skills)
                .map_err(|error| format!("Could not create baseline Open Football skills for {name} ({player_id}): {error}"))?;
            merge_json_objects(&mut merged_skills, saved_skills);
            skills = serde_json::from_value::<PlayerSkills>(merged_skills)
                .map_err(|error| format!("Could not restore Open Football skills for {name} ({player_id}): {error}"))?;
        }
    }
    let current_ability = fm_ability(row, "fm_ca", 50);
    let potential_ability = fm_ability(row, "fm_pa", current_ability);
    if row.get("is_career_player").and_then(|value| value.as_bool()) == Some(true) {
        fc_print!("[FC_Sim][PlayerSkillMap] player={} id={} fm_position_group={} source_finishing={:.1} source_long_shots={:.1} source_dribbling={:.1} source_positioning={:.1} source_decisions={:.1} source_composure={:.1} source_pace={:.1} mapped_finishing={:.2} mapped_long_shots={:.2} mapped_technique={:.2} mapped_off_the_ball={:.2} mapped_decisions={:.2} mapped_composure={:.2} mapped_pace={:.2} ca={} pa={}",
            name, player_id, row.get("position").and_then(|v| v.as_str()).unwrap_or("UNKNOWN"),
            fm_source_value(row, "technical", "finishing"),
            fm_source_value(row, "technical", "long_shots"),
            fm_source_value(row, "technical", "dribbling"),
            fm_source_value(row, "mental", "positioning"),
            fm_source_value(row, "mental", "decisions"),
            fm_source_value(row, "mental", "composure"),
            fm_source_value(row, "physical", "pace"),
            skills.technical.finishing, skills.technical.long_shots, skills.technical.technique,
            skills.mental.off_the_ball, skills.mental.decisions, skills.mental.composure,
            skills.physical.pace, current_ability, potential_ability);
        fc_print!("[FC_Sim][CareerBodySkillRuntime] player={} native_id={} height_cm={} weight_kg={} source_acceleration={:.1} mapped_acceleration={:.3} source_agility={:.1} mapped_agility={:.3} source_balance={:.1} mapped_balance={:.3} source_jumping_reach={:.1} mapped_jumping={:.3} source_strength={:.1} mapped_strength={:.3} source_heading={:.1} mapped_heading={:.3}",
            name, player_id,
            row.get("height_cm").and_then(json_number_to_u64_exact).unwrap_or(180),
            row.get("weight_kg").and_then(json_number_to_u64_exact).unwrap_or(75),
            fm_source_value(row, "physical", "acceleration"), skills.physical.acceleration,
            fm_source_value(row, "physical", "agility"), skills.physical.agility,
            fm_source_value(row, "physical", "balance"), skills.physical.balance,
            fm_source_value(row, "physical", "jumping_reach"), skills.physical.jumping,
            fm_source_value(row, "physical", "strength"), skills.physical.strength,
            fm_source_value(row, "technical", "heading"), skills.technical.heading);
        if row.get("source_attributes").and_then(|value| value.get("goalkeeping"))
            .and_then(|value| value.as_object()).map(|value| !value.is_empty()).unwrap_or(false) {
            fc_print!("[FC_Sim][CareerBodySkillRuntimeGK] player={} native_id={} source_aerial_reach={:.1} mapped_aerial_reach={:.3}",
                name, player_id, fm_source_value(row, "goalkeeping", "aerial_reach"),
                skills.goalkeeping.aerial_reach);
        }
    }

    // Keep normal runtime logs compact. The concise PlayerSkillMap line above
    // records representative source-to-engine values; full attribute dumps are
    // intentionally excluded from per-player match startup logs.

    let height = row.get("height_cm").and_then(json_number_to_u64_exact).unwrap_or(180).clamp(130, 220) as u8;
    let weight = row.get("weight_kg").and_then(json_number_to_u64_exact).unwrap_or(75).clamp(35, 150) as u8;

    let mut player = PlayerBuilder::new()
        .id(player_id)
        .full_name(FullName::new(String::from("K-League"), name.to_string()))
        .birth_date(birth_date)
        .country_id(1)
        .attributes(PersonAttributes::default())
        .skills(skills)
        .positions({
            let mut listed_positions = native_positions_from_fm_row(row);
            // Preserve only positions present in the source data. When the
            // source has no mapped code, retain the existing broad-position
            // fallback rather than granting an invented exact-slot familiarity.
            if listed_positions.is_empty() {
                let group = row.get("position").and_then(|v| v.as_str()).unwrap_or("MF");
                listed_positions.push(PlayerPosition {
                    position: native_position_for_group(group),
                    level: 10,
                });
            }
            PlayerPositions { positions: listed_positions }
        })
        .player_attributes(PlayerAttributes {
            condition,
            fitness,
            is_injured,
            is_banned,
            height,
            weight,
            current_ability,
            potential_ability,
            ..Default::default()
        })
        .build()
        .map_err(|error| format!("Could not build FM player {name} ({player_id}): {error}"))?;

    // Restore the full Open Football physical attribute and rolling-load state
    // from FC_Sim's durable career payload. Legacy saves retain the old
    // condition/fitness mapping above and start with a clean PlayerLoad.
    let saved_attributes = player_state.and_then(|value| value.get("of_player_attributes"));
    let has_saved_discipline_ledger = saved_attributes
        .and_then(|value| value.get("discipline"))
        .is_some();
    if let Some(saved_attributes) = saved_attributes {
        // Career saves may contain empty or partial Open Football attribute
        // snapshots. Deserialize them over the freshly built player defaults,
        // not over a zero/default PlayerAttributes value: otherwise an empty
        // object silently resets the profile's CA/PA and physical baselines.
        if !saved_attributes.is_null() {
            let mut merged_attributes = serde_json::to_value(&player.player_attributes)
                .map_err(|error| format!("Could not create baseline Open Football attributes for {name} ({player_id}): {error}"))?;
            merge_json_objects(&mut merged_attributes, saved_attributes);
            normalize_integral_json_numbers(&mut merged_attributes);
            player.player_attributes = serde_json::from_value::<PlayerAttributes>(merged_attributes)
                .map_err(|error| format!("Could not restore Open Football attributes for {name} ({player_id}): {error}"))?;
        }
    }
    // The current career profile is authoritative for body measurements.
    // Older Open Football snapshots may still contain measurements from the
    // original roster row; never let those stale values replace the profile.
    player.player_attributes.height = height;
    player.player_attributes.weight = weight;
    // FC_Sim's compact fields remain authoritative for the four values it
    // directly exposes; the serialized Open Football attributes carry the
    // additional injury, recovery, discipline, and physical metadata.
    player.player_attributes.condition = condition;
    player.player_attributes.fitness = fitness;
    player.player_attributes.is_injured = is_injured;
    player.player_attributes.is_banned = is_banned;
    // Migrate a pre-discipline generic ban into one domestic suspension.
    // Older saves cannot identify a competition family or duration, so use
    // the narrowest safe legacy representation instead of silently clearing it.
    if is_banned && !has_saved_discipline_ledger {
        player.player_attributes.discipline.domestic.suspension_matches =
            player.player_attributes.discipline.domestic.suspension_matches.max(1);
    }
    let fixture_family = match player_states.get("__fixture_competition_family").and_then(|value| value.as_str()).unwrap_or("domestic").to_ascii_lowercase().as_str() {
        "continental" => CompetitionFamily::Continental,
        _ => CompetitionFamily::Domestic,
    };
    // The saved discipline ledger is authoritative; select the ban for this
    // fixture's competition family before Open Football chooses the XI.
    player.on_next_fixture_family(fixture_family);
    if let Some(saved_development) = player_state.and_then(|value| value.get("of_player_development")) {
        // Empty/partial development snapshots can exist in career saves created
        // before the first official development blueprint was initialized.
        // Merge them onto the current Open Football default snapshot so newly
        // added fields (e.g. timing) retain their official defaults.
        if !saved_development.is_null() {
            let mut merged_development = serde_json::to_value(&player.development)
                .map_err(|error| format!("Could not create baseline Open Football development state for {name} ({player_id}): {error}"))?;
            merge_json_objects(&mut merged_development, saved_development);
            // Godot's JSON bridge can encode integral development counters
            // (including u8 fields) as floating-point JSON numbers. Normalize
            // whole-valued numbers before restoring the official snapshot.
            normalize_integral_json_numbers(&mut merged_development);
            player.development = serde_json::from_value::<open_football_core::club::player::development::PlayerDevelopment>(
                merged_development
            ).map_err(|error| format!("Could not restore Open Football development state for {name} ({player_id}): {error}"))?;
        }
    }
    player.load = player_load_from_json(player_state.and_then(|value| value.get("of_player_load")));
    if let Some(saved_training) = player_state.and_then(|value| value.get("of_player_training")) {
        if let Some(performance) = saved_training.get("training_performance").and_then(|value| value.as_f64()) {
            if performance.is_finite() {
                player.training.training_performance = (performance as f32).clamp(0.0, 20.0);
            }
        }
        if let Some(completed) = saved_training.get("sessions_completed").and_then(|value| value.as_u64()) {
            player.training.sessions_completed = completed.min(u16::MAX as u64) as u16;
        }
    }

    if is_career_player {
        fc_print!("[FC_Sim][CareerBodySkillRuntimeObject] player={} native_id={} height_cm={} weight_kg={} acceleration={:.3} agility={:.3} balance={:.3} jumping={:.3} strength={:.3} heading={:.3}",
            name, player_id, player.player_attributes.height, player.player_attributes.weight,
            player.skills.physical.acceleration, player.skills.physical.agility,
            player.skills.physical.balance, player.skills.physical.jumping,
            player.skills.physical.strength, player.skills.technical.heading);
    }

    // Open Football's native manager-pin is honored only in competitive
    // fixtures and only after the normal availability/eligibility gates.
    // Apply it exclusively to the user-created career profile row.
    if row.get("is_career_player").and_then(|value| value.as_bool()) == Some(true) {
        player.is_force_match_selection = true;
        fc_print!("[FC_Sim][CareerPlayerForceSelection] player={} native_id={} enabled=true policy=OPEN_FOOTBALL_COMPETITIVE_ONLY", name, player_id);
    }

    Ok(player)
}


fn skill_key_from_fc_training_attribute(key: &str) -> Option<SkillKey> {
    use SkillKey::*;
    Some(match key {
        "corners" => Corners, "crossing" => Crossing, "dribbling" => Dribbling,
        "finishing" => Finishing, "first_touch" => FirstTouch, "free_kick_taking" => FreeKicks,
        "heading" => Heading, "long_shots" => LongShots, "long_throws" => LongThrows,
        "marking" => Marking, "passing" => Passing, "penalty_taking" => PenaltyTaking,
        "tackling" => Tackling, "technique" => Technique,
        "aggression" => Aggression, "anticipation" => Anticipation, "bravery" => Bravery,
        "composure" => Composure, "concentration" => Concentration, "decisions" => Decisions,
        "determination" => Determination, "flair" => Flair, "leadership" => Leadership,
        "off_the_ball" => OffTheBall, "positioning" => Positioning, "teamwork" => Teamwork,
        "vision" => Vision, "work_rate" => WorkRate,
        "acceleration" => Acceleration, "agility" => Agility, "balance" => Balance,
        "jumping_reach" => Jumping, "natural_fitness" => NaturalFitness, "pace" => Pace,
        "stamina" => Stamina, "strength" => Strength,
        "aerial_reach" => GkAerialReach, "command_of_area" => GkCommandOfArea,
        "communication" => GkCommunication, "eccentricity" => GkEccentricity,
        "handling" => GkHandling, "kicking" => GkKicking, "one_on_ones" => GkOneOnOnes,
        "reflexes" => GkReflexes, "rushing_out" => GkRushingOut, "punching" => GkPunching,
        "throwing" => GkThrowing,
        _ => return None,
    })
}

fn run_open_football_career_training(
    profile_json: &str,
    player_states_json: &str,
    training_name: &str,
    training_date: &str,
    growth_items_json: &str,
) -> String {
    let result = (|| -> Result<serde_json::Value, String> {
        let mut row: serde_json::Value = serde_json::from_str(profile_json)
            .map_err(|error| format!("Invalid career profile JSON: {error}"))?;
        if !row.is_object() {
            return Err(String::from("Career profile must be a JSON object"));
        }
        row["is_career_player"] = serde_json::Value::Bool(true);
        let native_id = row.get("native_id").and_then(json_number_to_u64_exact)
            .filter(|value| *value > 0 && *value <= u32::MAX as u64)
            .ok_or_else(|| String::from("Career profile has an invalid native_id"))? as u32;
        if row.get("source_attributes").is_none() {
            return Err(String::from("Career profile has no frozen source_attributes"));
        }
        let states: serde_json::Value = serde_json::from_str(player_states_json)
            .map_err(|error| format!("Invalid FC_Sim player state JSON: {error}"))?;
        if !states.is_object() {
            return Err(String::from("FC_Sim player state payload must be a JSON object"));
        }
        let state_key = native_id.to_string();
        if states.get(&state_key).is_none() {
            return Err(String::from("Career player state is missing from the native payload"));
        }
        let growth_items: Vec<serde_json::Value> = serde_json::from_str(growth_items_json)
            .map_err(|error| format!("Invalid training growth items JSON: {error}"))?;
        if growth_items.is_empty() {
            return Err(String::from("Training growth items are empty"));
        }
        let date = NaiveDate::parse_from_str(training_date, "%Y-%m-%d")
            .map_err(|error| format!("Invalid training date '{training_date}': {error}"))?;
        let mut player = build_fm_player_for_selection(&row, &states)?;
        player.seed_development(date);
        let mut age_at_training = date.year() - player.birth_date.year();
        if (date.month(), date.day()) < (player.birth_date.month(), player.birth_date.day()) {
            age_at_training -= 1;
        }
        let is_goalkeeper = row.get("position").and_then(|value| value.as_str()) == Some("GK");
        let session_type = if is_goalkeeper {
            TrainingType::GoalkeeperTraining
        } else {
            match training_name {
                "골 결정력" => TrainingType::Shooting,
                "프리킥" => TrainingType::SetPieces,
                "중거리 슈팅" => TrainingType::Shooting,
                "드리블" => TrainingType::BallControl,
                "크로스" => TrainingType::Crossing,
                "스피드" => TrainingType::Speed,
                "근력(스테미너)" => TrainingType::Strength,
                _ => return Err(format!("Unsupported FC_Sim training: {training_name}")),
            }
        };
        let session = TrainingSession {
            session_type,
            intensity: TrainingIntensity::Moderate,
            duration_minutes: 60,
            focus_positions: Vec::new(),
            participants: vec![player.id],
        };
        let mut coach = StaffStub::build();
        coach.staff_attributes.coaching.attacking = 12;
        coach.staff_attributes.coaching.defending = 12;
        coach.staff_attributes.coaching.fitness = 12;
        coach.staff_attributes.coaching.mental = 12;
        coach.staff_attributes.coaching.tactical = 12;
        coach.staff_attributes.coaching.technical = 12;
        coach.staff_attributes.mental.determination = 12;
        coach.staff_attributes.goalkeeping.distribution = 12;
        coach.staff_attributes.goalkeeping.handling = 12;
        coach.staff_attributes.goalkeeping.shot_stopping = 12;

        let skills_before = serde_json::to_value(&player.skills)
            .map_err(|error| format!("Could not snapshot pre-training skills: {error}"))?;
        let mut training_result = PlayerTraining::train(
            &player,
            &coach,
            &session,
            date.and_hms_opt(10, 0, 0).ok_or_else(|| String::from("Invalid training time"))?,
            0.60,
        );
        let official_quality = training_result.effects.work.quality();
        let mut work = SessionWork::default();
        work.scale_quality(official_quality);
        let mut applied_xp = 0_i64;
        for item in &growth_items {
            let key_name = item.get("key").and_then(|value| value.as_str())
                .ok_or_else(|| String::from("Training growth item has no attribute key"))?;
            let xp = item.get("xp").and_then(|value| value.as_i64())
                .filter(|value| *value > 0)
                .ok_or_else(|| format!("Training growth XP must be positive for {key_name}"))?;
            let skill_key = skill_key_from_fc_training_attribute(key_name)
                .ok_or_else(|| format!("Open Football has no SkillKey mapping for {key_name}"))?;
            // FC_Sim's awarded XP becomes Open Football practice repetitions.
            // 1 XP = 0.01 reps, calibrated to the core's 0.01..0.06
            // per-skill session doses. The official engine then applies
            // quality, absorption, age plasticity, positional ceilings and PA.
            work.practise(skill_key, xp as f32 * 0.01);
            applied_xp += xp;
        }
        if applied_xp <= 0 {
            return Err(String::from("Training XP total must be positive"));
        }
        training_result.effects.work = work;
        training_result.apply_to_player(&mut player, date);
        let skills_after = serde_json::to_value(&player.skills)
            .map_err(|error| format!("Could not serialize post-training skills: {error}"))?;
        let player_state = serialize_fc_physical_state(&player);
        Ok(serde_json::json!({
            "status": "CAREER_TRAINING_OK",
            "native_id": native_id,
            "training_name": training_name,
            "training_date": training_date,
            "age_at_training": age_at_training,
            "maturation_age": player.development.age(age_at_training as f32),
            "growth_xp_applied": applied_xp,
            "training_performance": player.training.training_performance,
            "training_sessions_completed": player.training.sessions_completed,
            "current_ability": player.player_attributes.current_ability,
            "potential_ability": player.player_attributes.potential_ability,
            "skills_before": skills_before,
            "skills_after": skills_after,
            "player_state": player_state,
            "official_engine": "PlayerTraining::train + PlayerTrainingResult::apply_to_player",
            "growth_limits": "Open Football blueprint, age maturation, positional ceilings and potential ability"
        }))
    })();
    match result {
        Ok(value) => serde_json::to_string(&value)
            .unwrap_or_else(|error| format!("{{\"status\":\"CAREER_TRAINING_FAILED\",\"error\":\"{}\"}}", escape_json_string(&error.to_string()))),
        Err(error) => serde_json::json!({"status":"CAREER_TRAINING_FAILED","error":error}).to_string(),
    }
}


#[cfg(test)]
mod career_training_skill_mapping_tests {
    use super::skill_key_from_fc_training_attribute;

    #[test]
    fn empty_or_partial_saved_career_skills_merge_with_source_baseline() {
        use super::{build_fm_player_for_selection, KLEAGUE_PLAYERS_JSON};
        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("a source-attribute player exists")
            .clone();
        let native_id = row.get("native_id").and_then(super::json_number_to_u64_exact)
            .expect("runtime player native id");

        let mut empty_state = serde_json::Map::new();
        empty_state.insert(native_id.to_string(), serde_json::json!({"of_player_skills": {}}));
        let empty_restored = build_fm_player_for_selection(&row, &serde_json::Value::Object(empty_state))
            .expect("empty legacy skill object falls back to source baseline");
        let baseline = build_fm_player_for_selection(&row, &serde_json::json!({}))
            .expect("baseline player builds");
        assert!((empty_restored.skills.technical.finishing - baseline.skills.technical.finishing).abs() < 0.0001);

        let mut partial_state = serde_json::Map::new();
        partial_state.insert(native_id.to_string(), serde_json::json!({
            "of_player_skills": {"technical": {"finishing": 17.25}}
        }));
        let partial_restored = build_fm_player_for_selection(&row, &serde_json::Value::Object(partial_state))
            .expect("partial saved skill group merges with source baseline");
        assert!((partial_restored.skills.technical.finishing - 17.25).abs() < 0.0001);
        assert!((partial_restored.skills.technical.dribbling - baseline.skills.technical.dribbling).abs() < 0.0001);
    }

    #[test]
    fn empty_or_partial_saved_attributes_preserve_profile_ability_baseline() {
        use super::{build_fm_player_for_selection, KLEAGUE_PLAYERS_JSON};
        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let mut row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("source-attribute player exists").clone();
        row["is_career_player"] = serde_json::Value::Bool(true);
        row["fm_ca"] = serde_json::json!(30);
        row["fm_pa"] = serde_json::json!(99);
        let native_id = row.get("native_id").and_then(super::json_number_to_u64_exact)
            .expect("runtime player native id");

        let baseline = build_fm_player_for_selection(&row, &serde_json::json!({}))
            .expect("baseline player builds");
        let empty_state = serde_json::json!({
            (native_id.to_string()): {"of_player_attributes": {}}
        });
        let empty_restored = build_fm_player_for_selection(&row, &empty_state)
            .expect("empty saved attributes preserve defaults");
        assert_eq!(empty_restored.player_attributes.current_ability,
            baseline.player_attributes.current_ability);
        assert_eq!(empty_restored.player_attributes.potential_ability,
            baseline.player_attributes.potential_ability);

        let partial_state = serde_json::json!({
            (native_id.to_string()): {"of_player_attributes": {
                "height": 190,
                "ability_marked_on_day": 0.0,
                "discipline": {
                    "domestic": {
                        "suspension_matches": 0.0,
                        "yellow_card_running": 0.0
                    }
                }
            }}
        });
        let partial_restored = build_fm_player_for_selection(&row, &partial_state)
            .expect("partial saved attributes with integral float values merge with defaults");
        assert_eq!(partial_restored.player_attributes.current_ability,
            baseline.player_attributes.current_ability);
        assert_eq!(partial_restored.player_attributes.potential_ability,
            baseline.player_attributes.potential_ability);
        assert_eq!(partial_restored.player_attributes.height, 190);
        assert_eq!(partial_restored.player_attributes.ability_marked_on_day, 0);
        assert_eq!(partial_restored.player_attributes.discipline.domestic.suspension_matches, 0);
        assert_eq!(partial_restored.player_attributes.discipline.domestic.yellow_card_running, 0);
        // FC_Sim's compact condition/fitness fields intentionally remain
        // authoritative over the corresponding Open Football snapshot fields.
    }

    #[test]
    fn saved_career_skills_are_restored_into_the_match_player() {
        use super::{build_fm_player_for_selection, KLEAGUE_PLAYERS_JSON};

        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("a source-attribute player exists")
            .clone();
        let native_id = row.get("native_id").and_then(super::json_number_to_u64_exact)
            .expect("runtime player native id");
        let mut trained = build_fm_player_for_selection(&row, &serde_json::json!({}))
            .expect("baseline player builds");
        trained.skills.technical.finishing = 17.25;
        let saved_skills = serde_json::to_value(&trained.skills).expect("skills serialize");
        let mut state_map = serde_json::Map::new();
        state_map.insert(
            native_id.to_string(),
            serde_json::json!({"of_player_skills": saved_skills}),
        );
        let states = serde_json::Value::Object(state_map);
        let restored = build_fm_player_for_selection(&row, &states)
            .expect("player with saved career skills builds");
        assert!(
            (restored.skills.technical.finishing - 17.25).abs() < 0.0001,
            "match player must use the trained career skill rather than frozen source attributes"
        );
    }

    #[test]
    fn every_fc_sim_field_and_goalkeeper_training_attribute_maps_to_open_football() {
        const KEYS: &[&str] = &[
            "corners", "crossing", "dribbling", "finishing", "first_touch",
            "free_kick_taking", "heading", "long_shots", "long_throws", "marking",
            "passing", "penalty_taking", "tackling", "technique",
            "aggression", "anticipation", "bravery", "composure", "concentration",
            "decisions", "determination", "flair", "leadership", "off_the_ball",
            "positioning", "teamwork", "vision", "work_rate",
            "acceleration", "agility", "balance", "jumping_reach",
            "natural_fitness", "pace", "stamina", "strength",
            "aerial_reach", "command_of_area", "communication", "eccentricity",
            "handling", "kicking", "one_on_ones", "reflexes", "rushing_out",
            "punching", "throwing",
        ];
        for key in KEYS {
            assert!(
                skill_key_from_fc_training_attribute(key).is_some(),
                "missing Open Football SkillKey mapping for {key}"
            );
        }
        assert!(skill_key_from_fc_training_attribute("unknown_attribute").is_none());
    }
}

pub fn build_kleague_squad(club_id: &str, team_id: u32, match_date: NaiveDate) -> Result<MatchSquad, String> {
    build_kleague_squad_with_states(club_id, team_id, match_date, &serde_json::Value::Null)
}

#[cfg(test)]
mod career_native_id_json_tests {
    use super::json_number_to_u64_exact;
    use serde_json::json;

    #[test]
    fn accepts_integer_and_whole_float_native_ids_within_u32() {
        assert_eq!(json_number_to_u64_exact(&json!(4_294_110_592_u64)), Some(4_294_110_592));
        assert_eq!(json_number_to_u64_exact(&json!(4_294_110_592.0_f64)), Some(4_294_110_592));
    }

    #[test]
    fn rejects_fractional_string_negative_and_out_of_range_native_ids() {
        assert_eq!(json_number_to_u64_exact(&json!(12.5)), None);
        assert_eq!(json_number_to_u64_exact(&json!("4294110592")), None);
        assert_eq!(json_number_to_u64_exact(&json!(-1)), None);
        assert_eq!(json_number_to_u64_exact(&json!(4_294_967_296_u64)), None);
    }
}

fn json_number_to_u64_exact(value: &serde_json::Value) -> Option<u64> {
    if let Some(integer) = value.as_u64() {
        return Some(integer);
    }
    // Godot may serialize large integer Variants through a floating JSON
    // representation. Accept only finite, whole, exactly representable IDs.
    let number = value.as_f64()?;
    if !number.is_finite() || number < 0.0 || number.fract() != 0.0 || number > u32::MAX as f64 {
        return None;
    }
    let integer = number as u64;
    ((integer as f64) == number).then_some(integer)
}

fn build_kleague_squad_with_states(club_id: &str, team_id: u32, match_date: NaiveDate, player_states: &serde_json::Value) -> Result<MatchSquad, String> {
    Ok(build_kleague_squad_with_states_and_players(club_id, team_id, match_date, player_states)?.0)
}

fn build_kleague_squad_with_states_and_players(club_id: &str, team_id: u32, match_date: NaiveDate, player_states: &serde_json::Value) -> Result<(MatchSquad, HashMap<u32, Player>), String> {
    let player_doc = cached_kleague_players()?;
    let team_doc = cached_kleague_teams()?;
    let team_row = team_doc.get("teams").and_then(|v| v.as_array())
        .and_then(|teams| teams.iter().find(|team| team.get("club_id").and_then(|v| v.as_str()) == Some(club_id)))
        .ok_or_else(|| format!("Unknown K League club id: {club_id}"))?;
    let team_name = team_row.get("name").and_then(|v| v.as_str()).unwrap_or(club_id).to_string();
    let official_team_id = team_row.get("official_team_id").and_then(|v| v.as_str())
        .ok_or_else(|| format!("{club_id} has no official_team_id for Open Football club identity"))?;
    let native_club_id = official_team_id.strip_prefix('K')
        .and_then(|value| value.parse::<u32>().ok())
        .filter(|value| *value > 0)
        .ok_or_else(|| format!("{club_id} has invalid official_team_id: {official_team_id}"))?;
    let mut roster: Vec<serde_json::Value> = player_doc.get("players").and_then(|v| v.as_array())
        .ok_or_else(|| String::from("K League player list is missing"))?
        .iter()
        .filter(|player| {
            player.get("club_id").and_then(|v| v.as_str()) == Some(club_id)
                && player.get("is_real_player").and_then(|v| v.as_bool()) == Some(true)
        })
        .cloned()
        .collect();
    // Keep the user-created career profile outside the frozen master DB and
    // inject it only into the selected club's matchday candidate pool.
    if let Some(career) = player_states.get("__career_player").filter(|value| {
        value.get("club_id").and_then(|v| v.as_str()) == Some(club_id)
    }) {
        let career_id_value = career.get("native_id");
        let career_id = career_id_value.and_then(json_number_to_u64_exact)
            .filter(|value| *value > 0 && *value <= u32::MAX as u64)
            .ok_or_else(|| format!(
                "Career player for {club_id} has an invalid native_id: value={} type={}",
                career_id_value.unwrap_or(&serde_json::Value::Null),
                career_id_value.map(|value| match value {
                    serde_json::Value::Number(_) => "number",
                    serde_json::Value::String(_) => "string",
                    serde_json::Value::Null => "null",
                    _ => "non-number",
                }).unwrap_or("missing")
            ))?;
        if roster.iter().any(|row| row.get("native_id").and_then(|v| v.as_u64()) == Some(career_id)) {
            return Err(format!("Career player native_id {career_id} collides with frozen roster for {club_id}"));
        }
        let attributes = career.get("source_attributes")
            .ok_or_else(|| format!("Career player {career_id} has no frozen source_attributes"))?;
        let position = career.get("position").and_then(|v| v.as_str()).unwrap_or("FW");
        // Legacy career profiles may contain only the broad position group.
        // Do not silently interpret every missing detailed position as ST.
        let fallback_position = career.get("position_code").and_then(|v| v.as_str()).unwrap_or(
            match position {
                "GK" => "GK",
                "DF" => "DC",
                "MF" => "MC",
                _ => "ST",
            }
        );
        let fm_positions: Vec<String> = career.get("fm_positions")
            .and_then(|v| v.as_array())
            .map(|values| values.iter().filter_map(|v| v.as_str().map(String::from)).collect())
            .filter(|values: &Vec<String>| !values.is_empty())
            .unwrap_or_else(|| vec![String::from(fallback_position)]);
        if fm_positions.iter().any(|code| native_position_from_fm_code(code).is_none()) {
            return Err(format!("Career player {career_id} has unsupported detailed position list"));
        }
        let fm_position_levels = career.get("fm_position_levels").cloned().unwrap_or_else(|| {
            serde_json::json!({ (fallback_position): 20 })
        });
        roster.push(serde_json::json!({
            "player_id": format!("CAREER_{career_id}"),
            "native_id": career_id,
            "club_id": club_id,
            "name": career.get("name").and_then(|v| v.as_str()).unwrap_or("Career Player"),
            "display_name_ko": career.get("name").and_then(|v| v.as_str()).unwrap_or("Career Player"),
            "position": position,
            "position_code": fallback_position,
            "fm_positions": fm_positions,
            "fm_position_levels": fm_position_levels,
            "height_cm": career.get("height_cm").and_then(json_number_to_u64_exact).unwrap_or(180),
            "weight_kg": career.get("weight_kg").and_then(json_number_to_u64_exact).unwrap_or(75),
            "age": career.get("age").and_then(json_number_to_u64_exact).unwrap_or(18),
            "shirt_number": career.get("shirt_number").and_then(json_number_to_u64_exact).unwrap_or(99),
            "is_real_player": true,
            "is_career_player": true,
            "source_attributes": attributes,
            "fm_ca": 50,
            "fm_pa": 60,
            "stats": {}
        }));
        fc_print!("[FC_Sim][CareerPlayerCandidate] club={} native_id={} name={} position={} source=CareerProfile", club_id, career_id,
            career.get("name").and_then(|v| v.as_str()).unwrap_or("Career Player"), position);
    }
    if roster.len() < 11 {
        return Err(format!(
            "{club_id} has only {} real registered players; synthetic placeholders are excluded from match squads",
            roster.len()
        ));
    }

    // A missing or unsupported club formation is a data-integrity error:
    // never silently replace a club's declared shape with a generic 4-4-2.
    let selected_tactic = native_tactic_from_team(team_row)
        .ok_or_else(|| format!("{club_id} has no supported primary formation in runtime_teams.json"))?;
    let tactic_source = "runtime_teams.formation_or_tactic";
    let selected_tactics = Tactics::new(selected_tactic);
    let tactical_style = selected_tactics.tactical_style();
    let mut native_coach_card = native_coach_card_from_tactics(&selected_tactics);
    if let Some(match_tactics) = player_states.get("__match_tactics").filter(|value| {
        value.get("club_id").and_then(|v| v.as_str()) == Some(club_id)
    }) {
        let dial = |key: &str, values: &[(&str, f32)], fallback: f32| -> f32 {
            let selected = match_tactics.get(key).and_then(|v| v.as_str()).unwrap_or("");
            values.iter().find(|(name, _)| *name == selected).map(|(_, value)| *value).unwrap_or(fallback)
        };
        let mut press = dial("pressing", &[("low", 0.25), ("normal", 0.55), ("high", 0.90)], native_coach_card.preference.press);
        let mut line = dial("defensive_line", &[("low", 0.25), ("normal", 0.50), ("high", 0.80)], native_coach_card.preference.block_height);
        let width = dial("width", &[("narrow", 0.25), ("normal", 0.50), ("wide", 0.80)], 0.50);
        let mut tempo = dial("tempo", &[("slow", 0.25), ("normal", 0.50), ("fast", 0.80)], 0.50);
        let build_up = match_tactics.get("build_up").and_then(|v| v.as_str()).unwrap_or("balanced");
        let directness = match build_up {
            "counter" => { tempo = tempo.max(0.70); 0.85 },
            "possession" => 0.25,
            _ => 0.50,
        };
        let mentality = match_tactics.get("mentality").and_then(|v| v.as_str()).unwrap_or("balanced");
        let mut commitment = selected_tactics.commitment();
        match mentality {
            "attacking" => { press += 0.10; line += 0.12; commitment += 0.15; },
            "defensive" => { press -= 0.10; line -= 0.15; commitment -= 0.15; },
            _ => {}
        }
        let compactness = if mentality == "defensive" { 0.78 } else if mentality == "attacking" { 0.45 } else { selected_tactics.compactness() };
        native_coach_card.preference = GamePlan::from_dials([
            line.clamp(0.0, 1.0), press.clamp(0.0, 1.0), compactness.clamp(0.0, 1.0),
            width, tempo.clamp(0.0, 1.0), directness, commitment.clamp(0.0, 1.0),
        ]);
        fc_print!("[FC_Sim][CareerTeamTacticsApplied] club={} mentality={} build_up={} pressing={:.2} defensive_line={:.2} width={:.2} tempo={:.2} directness={:.2} commitment={:.2}",
            club_id, mentality, build_up, native_coach_card.preference.press,
            native_coach_card.preference.block_height, width, native_coach_card.preference.tempo,
            directness, native_coach_card.preference.commitment);
    }
    if selected_tactics.positions().len() != 11 {
        return Err(format!(
            "{club_id} formation {} does not define eleven Open Football slots",
            selected_tactic.display_name()
        ));
    }

    // Hydrate the complete registered roster as Open Football Player objects.
    // The native selector, not FC_Sim's former CA-per-slot picker, decides the XI.
    let mut players = roster.iter()
        .map(|row| build_fm_player_for_selection(row, player_states))
        .collect::<Result<Vec<_>, _>>()?;
    for player in players.iter_mut() {
        let previous_day = player.load.last_decay_day_ordinal;
        if previous_day > 0 {
            let elapsed_days = (match_date.num_days_from_ce() - previous_day).clamp(0, 3650);
            for offset in 1..=elapsed_days {
                let day = match_date - chrono::Duration::days((elapsed_days - offset) as i64);
                // The official bridge ages workload and applies recovery
                // atomically, and is idempotent for an already-processed date.
                player.process_career_day_recovery(day);
                // Injury duration counts down after the injured day's decay;
                // the post-injury recovery window starts on the following day.
                if player.player_attributes.is_injured {
                    player.player_attributes.recover_injury_day();
                } else {
                    player.player_attributes.recover_recovery_day();
                }
            }
        } else {
            // Legacy/new saves have no trustworthy recovery start date. Seed
            // the workload clock without inventing historical recovery.
            player.load.daily_decay(match_date);
        }
        if player.player_attributes.is_injured {
            player.statuses.add(match_date, PlayerStatusType::Inj);
        } else {
            player.statuses.remove(PlayerStatusType::Inj);
        }
    }
    let physical_players: HashMap<u32, Player> = players.iter().cloned()
        .map(|player| (player.id, player)).collect();
    let native_team = Team::builder()
        .id(team_id)
        .league_id(None)
        .club_id(native_club_id)
        .name(team_name.clone())
        .slug(club_id.to_ascii_lowercase())
        .team_type(TeamType::Main)
        .tactics(Some(selected_tactics.clone()))
        .players(PlayerCollection::new(players))
        // No manager attributes exist in the runtime team DB. Use Open Football's
        // own documented empty-staff fallback (StaffStub), not invented coach data.
        .staffs(StaffCollection::new(Vec::new()))
        .reputation(TeamReputation::new(0, 0, 0))
        .training_schedule(TrainingSchedule::new(
            NaiveTime::from_hms_opt(9, 0, 0).expect("valid neutral morning time"),
            NaiveTime::from_hms_opt(15, 0, 0).expect("valid neutral afternoon time"),
        ))
        .build()
        .map_err(|error| format!("Could not construct Open Football team {club_id}: {error}"))?;

    let selection_context = SelectionContext {
        date: match_date,
        ..SelectionContext::default()
    };
    let mut squad = native_team.get_enhanced_match_squad(&[], &selection_context);
    // MatchEngine::seed_coaches reads MatchSquad.coach_card. Supplying this
    // native-style-derived card prevents an unrelated random coach profile
    // from replacing the club's formation-derived tactical identity.
    squad.coach_card = Some(native_coach_card);
    if squad.main_squad.len() != 11 {
        return Err(format!(
            "Open Football selector returned {} starters for {club_id}, expected 11",
            squad.main_squad.len()
        ));
    }
    if let Some(career) = player_states.get("__career_player").filter(|value| {
        value.get("club_id").and_then(|v| v.as_str()) == Some(club_id)
    }) {
        let career_id = career.get("native_id").and_then(json_number_to_u64_exact)
            .filter(|value| *value > 0 && *value <= u32::MAX as u64)
            .ok_or_else(|| format!("Career player for {club_id} has an invalid native_id during XI validation"))? as u32;
        let career_position = career.get("position").and_then(|v| v.as_str()).unwrap_or("FW");
        let career_starter = squad.main_squad.iter().find(|player| player.id == career_id)
            .ok_or_else(|| format!(
                "Career player {career_id} entered the candidate pool but Open Football did not select the player in the starting XI; kickoff blocked"
            ))?;
        let assigned_position = career_starter.tactical_position.current_position;
        let assigned_group = native_group_for_position(assigned_position);
        if assigned_group != career_position {
            return Err(format!(
                "Career player {career_id} selected in incompatible tactical slot {assigned_position:?} (group {assigned_group}); profile position is {career_position}; kickoff blocked"
            ));
        }
        fc_print!("[FC_Sim][CareerPlayerStartingXI] club={} native_id={} status=STARTING_XI_CONFIRMED selector=OpenFootball::SquadSelector",
            club_id, career_id);
        fc_print!("[FC_Sim][CareerPlayerPositionSlot] club={} native_id={} profile_position={} assigned_slot={:?} assigned_group={} status=POSITION_GROUP_MATCH",
            club_id, career_id, career_position, assigned_position, assigned_group);
    }

    let mut selected_ids = std::collections::HashSet::new();
    for player in &squad.main_squad {
        if !selected_ids.insert(player.id) {
            return Err(format!("Open Football selector duplicated starter {} for {club_id}", player.id));
        }
        // Per-player selector traces are intentionally omitted from normal logs.
        // Duplicate/eligibility validation remains active for every selected player.
    }
    for player in &squad.substitutes {
        if !selected_ids.insert(player.id) {
            return Err(format!("Open Football selector duplicated matchday player {} for {club_id}", player.id));
        }
    }
    fc_print!(
        "[FC_Sim][NativeSquadSelectionSummary] club={} starters={} substitutes={} selected={} selector=OpenFootball::Team::get_enhanced_match_squad",
        team_name, squad.main_squad.len(), squad.substitutes.len(), selected_ids.len()
    );

    fc_print!(
        "[FC_Sim][TeamTacticsSource] club={} native_club_id={} formation={} source={} style={:?} press={:.2} counter_press={:.2} defensive_line={:.2} compactness={:.2} plan_width={:.2} plan_tempo={:.2} plan_directness={:.2} commitment={:.2} selector=OpenFootball::SquadSelector bench={} coach_card=OpenFootball::Tactics-derived",
        club_id,
        native_club_id,
        selected_tactic.display_name(),
        tactic_source,
        tactical_style,
        selected_tactics.pressing_intensity(),
        selected_tactics.counter_press_intensity(),
        selected_tactics.defensive_line_height(),
        selected_tactics.compactness(),
        native_coach_card.preference.width,
        native_coach_card.preference.tempo,
        native_coach_card.preference.directness,
        native_coach_card.preference.commitment,
        squad.substitutes.len()
    );
    Ok((squad, physical_players))
}

fn lineup_team_preview(
    squad: &MatchSquad,
    club_id: &str,
    team_id: u32,
    player_doc: &serde_json::Value,
    career_player: Option<&serde_json::Value>,
) -> serde_json::Value {
    let career_native_id = career_player.and_then(|value| value.get("native_id"))
        .and_then(json_number_to_u64_exact).unwrap_or(0);
    let career_name = career_player.and_then(|value| value.get("name"))
        .and_then(|value| value.as_str()).unwrap_or("커리어 선수");
    let rows = player_doc.get("players").and_then(|value| value.as_array());
    let preview_player = |player: &open_football_core::r#match::MatchPlayer| {
        let native_id = u64::from(player.id);
        let is_career_player = career_native_id == native_id && career_native_id > 0;
        let source = rows.and_then(|items| items.iter().find(|row| {
            row.get("native_id").and_then(|value| value.as_u64()) == Some(native_id)
        }));
        let name = if is_career_player {
            career_name
        } else {
            source.and_then(|row| row.get("display_name_ko").or_else(|| row.get("name")))
                .and_then(|value| value.as_str()).unwrap_or("이름 미확인")
        };
        let shirt_number = if is_career_player {
            career_player.and_then(|row| row.get("shirt_number"))
                .and_then(json_number_to_u64_exact).unwrap_or(0)
        } else {
            source.and_then(|row| row.get("shirt_number"))
                .and_then(json_number_to_u64_exact).unwrap_or(0)
        };
        let position = player.tactical_position.current_position;
        serde_json::json!({
            "native_id": native_id,
            "team_id": team_id,
            "name": name,
            "shirt_number": shirt_number,
            "position_group": native_group_for_position(position),
            "position_slot": format!("{:?}", position),
            "is_career_player": is_career_player
        })
    };
    let starters: Vec<serde_json::Value> = squad.main_squad.iter().map(preview_player).collect();
    let substitutes: Vec<serde_json::Value> = squad.substitutes.iter().map(preview_player).collect();
    serde_json::json!({
        "club_id": club_id,
        "team_id": team_id,
        "club_name": squad.team_name.clone(),
        "formation": squad.tactics.tactic_type.display_name(),
        "starters": starters,
        "substitutes": substitutes
    })
}

fn run_kleague_match_data(home_club_id: &str, away_club_id: &str, player_states_json: &str) -> Result<String, String> {
    if home_club_id == away_club_id {
        return Err(String::from("Home and away clubs must be different"));
    }
    let date = NaiveDate::from_ymd_opt(2027, 3, 1)
        .ok_or_else(|| String::from("Invalid K League fixture date"))?;
    let player_states: serde_json::Value = serde_json::from_str(player_states_json)
        .map_err(|error| format!("Invalid FC_Sim player state payload: {error}"))?;
    if !player_states.is_object() {
        return Err(String::from("FC_Sim player state payload must be a JSON object"));
    }
    let (home, mut physical_players) = build_kleague_squad_with_states_and_players(home_club_id, 1, date, &player_states)?;
    let (away, away_physical_players) = build_kleague_squad_with_states_and_players(away_club_id, 2, date, &player_states)?;
    physical_players.extend(away_physical_players);
    run_match_data(home, away, date, "fc-sim-kleague-2027", CompetitionKind::League, player_states.get("__career_player"), true, physical_players)
}

fn run_fixture_match_data_with_states(
    fixture_id: &str,
    match_date: &str,
    home_club_id: &str,
    away_club_id: &str,
    player_states: &serde_json::Value,
    include_recording: bool,
) -> Result<String, String> {
    if fixture_id.trim().is_empty() {
        return Err(String::from("Fixture ID must not be empty"));
    }
    if home_club_id.trim().is_empty() || away_club_id.trim().is_empty() || home_club_id == away_club_id {
        return Err(String::from("Fixture must contain two different non-empty club IDs"));
    }
    let date = NaiveDate::parse_from_str(match_date, "%Y-%m-%d")
        .map_err(|error| format!("Invalid fixture date '{match_date}': {error}"))?;
    let (home, mut physical_players) = build_kleague_squad_with_states_and_players(home_club_id, 1, date, player_states)?;
    let (away, away_physical_players) = build_kleague_squad_with_states_and_players(away_club_id, 2, date, player_states)?;
    physical_players.extend(away_physical_players);
    run_match_data(home, away, date, fixture_id, CompetitionKind::League, player_states.get("__career_player"), include_recording, physical_players)
}

fn run_fixture_match_data(fixture_id: &str, match_date: &str, home_club_id: &str, away_club_id: &str, player_states_json: &str) -> Result<String, String> {
    let player_states: serde_json::Value = serde_json::from_str(player_states_json)
        .map_err(|error| format!("Invalid FC_Sim player state payload: {error}"))?;
    if !player_states.is_object() {
        return Err(String::from("Invalid FC_Sim player state payload: expected JSON object"));
    }
    run_fixture_match_data_with_states(fixture_id, match_date, home_club_id, away_club_id, &player_states, true)
}

/// Schedule-only fixture execution: preserve Open Football match results and player
/// statistics, but skip positional recording and timeline serialization.
fn run_scheduled_fixture_match_data(fixture_id: &str, match_date: &str, home_club_id: &str, away_club_id: &str, player_states_json: &str) -> Result<String, String> {
    let player_states: serde_json::Value = serde_json::from_str(player_states_json)
        .map_err(|error| format!("Invalid FC_Sim player state payload: {error}"))?;
    if !player_states.is_object() {
        return Err(String::from("Invalid FC_Sim player state payload: expected JSON object"));
    }
    let previous_quiet = FC_SIM_QUIET_SCHEDULE_LOGS.with(|quiet| {
        let previous = quiet.get();
        quiet.set(true);
        previous
    });
    let result = run_fixture_match_data_with_states(
        fixture_id, match_date, home_club_id, away_club_id, &player_states, false
    );
    FC_SIM_QUIET_SCHEDULE_LOGS.with(|quiet| quiet.set(previous_quiet));
    result
}

fn run_fixture_batch_match_data(fixtures_json: &str, player_states_json: &str) -> Result<String, String> {
    let fixtures: serde_json::Value = serde_json::from_str(fixtures_json)
        .map_err(|error| format!("Invalid fixture batch JSON: {error}"))?;
    let fixture_rows = fixtures.as_array()
        .ok_or_else(|| String::from("Fixture batch must be a JSON array"))?;
    let player_states: serde_json::Value = serde_json::from_str(player_states_json)
        .map_err(|error| format!("Invalid FC_Sim player state payload: {error}"))?;
    if !player_states.is_object() {
        return Err(String::from("FC_Sim player state payload must be a JSON object"));
    }
    let balance_payload = player_states.get("__match_balance")
        .ok_or_else(|| String::from("Fixture batch requires __match_balance from Game Settings"))?;
    let match_balance = parse_live_match_balance(balance_payload)?;

    let mut results = Vec::with_capacity(fixture_rows.len());
    for (index, fixture) in fixture_rows.iter().enumerate() {
        let _balance_guard = LiveMatchBalanceGuard::activate(match_balance);
        fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=shot_bar_base value={:.3} source=GAME_SETTINGS scope=OUTCOME_BATCH engine_override_active=true",
            fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or(""), match_balance.shot_bar_base);
        fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=shot_settle_ms value={} unit=ms source=GAME_SETTINGS scope=OUTCOME_BATCH engine_override_active=true",
            fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or(""), match_balance.shot_settle_ms);
        fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=box_approach value={:.3} source=GAME_SETTINGS scope=OUTCOME_BATCH engine_override_active=true",
            fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or(""), match_balance.box_approach);
        fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=box_strike value={:.3} source=GAME_SETTINGS scope=OUTCOME_BATCH engine_override_active=true",
            fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or(""), match_balance.box_strike);
        fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=evasion_offset value={:.3} source=GAME_SETTINGS scope=OUTCOME_BATCH engine_override_active=true",
            fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or(""), match_balance.evasion_offset);
        fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=evasion_edge value={:.3} source=GAME_SETTINGS scope=OUTCOME_BATCH engine_override_active=true",
            fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or(""), match_balance.evasion_edge);
        fc_print!("[FC_Sim][MatchBalanceApplied] fixture_id={} key=marking_read_span value={:.3} source=GAME_SETTINGS scope=OUTCOME_BATCH engine_override_active=true",
            fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or(""), match_balance.marking_read_span);
        let fixture_id = fixture.get("fixture_id").and_then(|v| v.as_str()).unwrap_or("");
        let match_date = fixture.get("date").and_then(|v| v.as_str()).unwrap_or("");
        let home_id = fixture.get("home_club_id").and_then(|v| v.as_str()).unwrap_or("");
        let away_id = fixture.get("away_club_id").and_then(|v| v.as_str()).unwrap_or("");
        match run_fixture_match_data_with_states(fixture_id, match_date, home_id, away_id, &player_states, false) {
            Ok(raw_match_data) => {
                let match_data: serde_json::Value = serde_json::from_str(&raw_match_data)
                    .map_err(|error| format!("Could not parse native result for fixture {fixture_id}: {error}"))?;
                results.push(serde_json::json!({
                    "index": index,
                    "fixture_id": fixture_id,
                    "match_data": match_data
                }));
            }
            Err(error) => results.push(serde_json::json!({
                "index": index,
                "fixture_id": fixture_id,
                "error": error
            })),
        }
    }
    serde_json::to_string(&serde_json::json!({
        "status": "BATCH_MATCH_DATA_OK",
        "fixture_count": fixture_rows.len(),
        "results": results
    })).map_err(|error| format!("Could not serialize fixture batch results: {error}"))
}

/// Runs the same native match with Open Football's built-in position recorder enabled.
/// Samples the recorded player and ball coordinates every 250 in-match milliseconds.
fn run_demo_match_data() -> Result<String, String> {
    let date = NaiveDate::from_ymd_opt(2027, 3, 1)
        .ok_or_else(|| String::from("Invalid K League fixture date"))?;
    let (home, mut physical_players) = build_kleague_squad_with_states_and_players("SUWON_BLUEWINGS", 1, date, &serde_json::Value::Null)?;
    let (away, away_physical_players) = build_kleague_squad_with_states_and_players("FC_SEOUL", 2, date, &serde_json::Value::Null)?;
    physical_players.extend(away_physical_players);
    run_match_data(home, away, date, "fc-sim-kleague-2027-data", CompetitionKind::Friendly, None, true, physical_players)
}

fn build_player_metadata_json_with_extra(
    player_ids: &[u32],
    extra_player: Option<&serde_json::Value>,
) -> Result<String, String> {
    let player_doc = cached_kleague_players()?;
    let wanted: std::collections::HashSet<u32> = player_ids.iter().copied().collect();
    let rows = player_doc.get("players").and_then(|value| value.as_array())
        .ok_or_else(|| String::from("K League player metadata list is missing"))?;
    let mut output = String::from("[");
    let mut first = true;
    let mut found = 0_usize;
    for row in rows {
        let native_id = row.get("native_id").and_then(json_number_to_u64_exact).unwrap_or(0) as u32;
        if !wanted.contains(&native_id) {
            continue;
        }
        if !first {
            output.push(',');
        }
        first = false;
        found += 1;
        let public_id = row.get("player_id").and_then(|value| value.as_str()).unwrap_or("");
        let name = row.get("display_name_ko").and_then(|value| value.as_str())
            .or_else(|| row.get("name").and_then(|value| value.as_str()))
            .unwrap_or("이름 미확인");
        let club_id = row.get("club_id").and_then(|value| value.as_str()).unwrap_or("");
        let position = row.get("position").and_then(|value| value.as_str()).unwrap_or("");
        let shirt_number = row.get("shirt_number").and_then(|value| value.as_i64())
            .map(|value| value.to_string()).unwrap_or_else(|| String::from("null"));
        let fm_ca = row.get("fm_ca").and_then(|value| value.as_f64())
            .map(|value| value.to_string()).unwrap_or_else(|| String::from("null"));
        let fm_pa = row.get("fm_pa").and_then(|value| value.as_f64())
            .map(|value| value.to_string()).unwrap_or_else(|| String::from("null"));
        let fm_positions = row.get("fm_positions").and_then(|value| serde_json::to_string(value).ok())
            .unwrap_or_else(|| String::from("[]"));
        output.push_str(&format!(
            "{{\"native_id\":{},\"player_id\":\"{}\",\"name\":\"{}\",\"display_name_ko\":\"{}\",\"club_id\":\"{}\",\"position\":\"{}\",\"fm_positions\":{},\"shirt_number\":{},\"fm_ca\":{},\"fm_pa\":{}}}",
            native_id,
            escape_json_string(public_id),
            escape_json_string(name),
            escape_json_string(name),
            escape_json_string(club_id),
            escape_json_string(position),
            fm_positions,
            shirt_number,
            fm_ca,
            fm_pa,
        ));
    }
    // Career-created players are intentionally excluded from the frozen master
    // database. Add the selected career player from the session's captured payload.
    if let Some(career) = extra_player {
        let career_id = career.get("native_id").and_then(json_number_to_u64_exact)
            .filter(|value| *value > 0 && *value <= u32::MAX as u64)
            .unwrap_or(0) as u32;
        if wanted.contains(&career_id) {
            let already_present = rows.iter().any(|row| {
                row.get("native_id").and_then(json_number_to_u64_exact) == Some(career_id as u64)
            });
            if !already_present {
                let name = career.get("name").and_then(|value| value.as_str()).unwrap_or("Career Player");
                let club_id = career.get("club_id").and_then(|value| value.as_str()).unwrap_or("");
                let position = career.get("position").and_then(|value| value.as_str()).unwrap_or("");
                let position_code = career.get("position_code").and_then(|value| value.as_str()).unwrap_or("ST");
                let fm_positions: Vec<String> = career.get("fm_positions")
                    .and_then(|value| value.as_array())
                    .map(|values| values.iter().filter_map(|value| value.as_str().map(String::from)).collect())
                    .filter(|values: &Vec<String>| !values.is_empty())
                    .unwrap_or_else(|| vec![String::from(position_code)]);
                let fm_position_levels = career.get("fm_position_levels").cloned().unwrap_or_else(|| {
                    serde_json::json!({ (position_code): 20 })
                });
                let extra_row = serde_json::json!({
                    "native_id": career_id,
                    "player_id": format!("CAREER_{career_id}"),
                    "name": name,
                    "display_name_ko": name,
                    "club_id": club_id,
                    "position": position,
                    "position_code": position_code,
                    "fm_positions": fm_positions,
                    "fm_position_levels": fm_position_levels,
                    "height_cm": career.get("height_cm").and_then(json_number_to_u64_exact).unwrap_or(180),
                    "weight_kg": career.get("weight_kg").and_then(json_number_to_u64_exact).unwrap_or(75),
                    "shirt_number": career.get("shirt_number").cloned().unwrap_or(serde_json::Value::Null),
                    "fm_ca": 50,
                    "fm_pa": 60
                });
                if !first { output.push(','); }
                output.push_str(&serde_json::to_string(&extra_row)
                    .map_err(|error| format!("Could not serialize career player metadata: {error}"))?);
                found += 1;
            }
        }
    }
    output.push(']');
    if found != wanted.len() {
        let mut matched_ids: std::collections::HashSet<u32> = rows.iter()
            .filter_map(|row| row.get("native_id").and_then(json_number_to_u64_exact))
            .filter(|id| *id <= u32::MAX as u64)
            .map(|id| id as u32)
            .filter(|id| wanted.contains(id))
            .collect();
        let career_id = extra_player
            .and_then(|career| career.get("native_id"))
            .and_then(json_number_to_u64_exact)
            .filter(|id| *id <= u32::MAX as u64)
            .map(|id| id as u32);
        if let Some(id) = career_id {
            if wanted.contains(&id) {
                matched_ids.insert(id);
            }
        }
        let mut missing_ids: Vec<u32> = wanted.difference(&matched_ids).copied().collect();
        missing_ids.sort_unstable();
        return Err(format!(
            "Player metadata mismatch: expected {}, found {}; missing_native_ids={:?}; career_metadata_id={:?}; career_metadata_present={}",
            wanted.len(), found, missing_ids, career_id, extra_player.is_some()
        ));
    }
    Ok(output)
}


fn run_match_data(home: MatchSquad, away: MatchSquad, date: NaiveDate, fixture_id: &str, competition_kind: CompetitionKind, extra_player_metadata: Option<&serde_json::Value>, include_recording: bool, mut physical_players: HashMap<u32, Player>) -> Result<String, String> {
    let home_player_ids: Vec<u32> = home.main_squad.iter().chain(home.substitutes.iter()).map(|player| player.id).collect();
    let away_player_ids: Vec<u32> = away.main_squad.iter().chain(away.substitutes.iter()).map(|player| player.id).collect();
    let home_player_set: std::collections::HashSet<u32> = home_player_ids.iter().copied().collect();
    let player_ids: Vec<u32> = home_player_ids.iter().chain(away_player_ids.iter()).copied().collect();
    fc_print!("[FC_Sim][KLeagueRoster] home_team={} home_players={} away_team={} away_players={} mapped_ids={:?}",
        home.team_name, home_player_ids.len(), away.team_name, away_player_ids.len(), player_ids);
    fc_print!("[FC_Sim][MatchTacticsMap] home_team={} home_tactic={} home_reason={:?} away_team={} away_tactic={} away_reason={:?}",
        home.team_name, home.tactics.tactic_type.display_name(), home.tactics.selected_reason,
        away.team_name, away.tactics.tactic_type.display_name(), away.tactics.selected_reason);
    let career_metadata_id = extra_player_metadata
        .and_then(|career| career.get("native_id"))
        .and_then(json_number_to_u64_exact);
    fc_print!("[FC_Sim][MetadataInput] build={} requested_ids={} career_metadata_present={} career_metadata_id={:?} career_id_requested={}",
        NATIVE_BUILD_IDENTITY,
        player_ids.iter().collect::<std::collections::HashSet<_>>().len(),
        extra_player_metadata.is_some(), career_metadata_id,
        career_metadata_id.map(|id| id <= u32::MAX as u64 && player_ids.contains(&(id as u32))).unwrap_or(false));
    let player_metadata_json = build_player_metadata_json_with_extra(&player_ids, extra_player_metadata)?;
    let fc_shot_bar_env = std::env::var("FC_SIM_SHOT_BAR").unwrap_or_else(|_| String::from("unset"));
    let of_shot_bar_env = std::env::var("OF_SHOT_BAR").unwrap_or_else(|_| String::from("unset"));
    let shot_settle_env = std::env::var("OF_SHOT_SETTLE_MS").unwrap_or_else(|_| String::from("unset"));
    let valid_shot_bar = |raw: &str| raw.trim().parse::<f32>().ok()
        .filter(|value| value.is_finite() && (0.500..=1.200).contains(value));
    let (shot_bar_source, shot_bar_effective) = valid_shot_bar(&fc_shot_bar_env)
        .map(|value| ("FC_SIM_SHOT_BAR", value))
        .or_else(|| valid_shot_bar(&of_shot_bar_env).map(|value| ("OF_SHOT_BAR_FALLBACK", value)))
        .unwrap_or(("CODE_DEFAULT", 0.855));
    fc_print!("[FC_Sim][ShotDecisionConfig] fc_sim_shot_bar_env={} of_shot_bar_env={} effective_shot_bar={:.3} source={} settle_ms_env={} settle_ms_default=900000",
        fc_shot_bar_env, of_shot_bar_env, shot_bar_effective, shot_bar_source, shot_settle_env);
    ForwardCensus::reset();
    MidfielderCensus::reset();
    helper_diag::HelperDiag::reset();
    time_band_diag::TimeBandDiag::reset();
    let fixture = FixtureContext::new(fixture_id, date, competition_kind, false);
    let mut config = MatchEngineConfig::for_fixture(&fixture, include_recording);
    config.seed = Some(fixture.seed);
    config.match_recordings = include_recording;
    fc_print!("[FC_Sim][MatchSetup] fixture_id={} seed={:?} date={} competition={:?} mode={} recording={} field=840x545 build_profile={} half_duration_ms={}",
        fixture_id, config.seed, date, competition_kind,
        if include_recording { "FULL_RECORDING" } else { "SCHEDULE_LIGHTWEIGHT" },
        include_recording,
        if cfg!(debug_assertions) { "debug" } else { "release" },
        open_football_core::r#match::engine::MATCH_HALF_TIME_MS);
    fc_print!("[FC_Sim][NativeEngineStage] stage=PREPARE_COMPLETE fixture_id={} recording={}", fixture_id, include_recording);
    ensure_shot_outcome_log_bridge();
    let previous_events_mode = MatchRuntime::events_mode();
    fc_print!("[FC_Sim][NativeEngineStage] stage=EVENTS_MODE_CAPTURED previous={}", previous_events_mode);
    let keeper_chase_before = KeeperChaseDiag::snapshot();
    MatchRuntime::set_events_mode(true);
    fc_print!("[FC_Sim][NativeEngineStage] stage=EVENTS_MODE_ENABLED fixture_id={}", fixture_id);
    let engine_started = std::time::Instant::now();
    fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_PLAY_BEGIN fixture_id={} half_duration_ms={}",
        fixture_id, open_football_core::r#match::engine::MATCH_HALF_TIME_MS);
    fc_print!("[FC_Sim][NativeEngineStage] stage=SESSION_CONSTRUCT_BEGIN fixture_id={}", fixture_id);
    let mut session = LiveMatchSession::<840, 545>::new(home, away, config);
    fc_print!("[FC_Sim][NativeEngineStage] stage=SESSION_CONSTRUCT_RETURN fixture_id={} elapsed_ms={}",
        fixture_id, engine_started.elapsed().as_millis());
    // Advance one engine tick per call. The prior 5,000-tick call failed
    // after the first one-tick probe returned; isolate the exact call boundary
    // and avoid large opaque native batches during this diagnostic smoke.
    fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_ADVANCE_BEGIN fixture_id={} chunk=1 tick_budget=1 probe=first_tick",
        fixture_id);
    let mut finished = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| session.advance(1))) {
        Ok(value) => value,
        Err(payload) => {
            let message = payload.downcast_ref::<&str>().copied()
                .or_else(|| payload.downcast_ref::<String>().map(String::as_str))
                .unwrap_or("non-string Rust panic");
            fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_ADVANCE_PANIC fixture_id={} chunk=1 message={}",
                fixture_id, message);
            MatchRuntime::set_events_mode(previous_events_mode);
            return Err(format!("Open Football panic during session.advance chunk=1: {message}"));
        }
    };
    // Scheduled fixtures do not produce a live timeline, so advance them in
    // bounded batches. This preserves every engine tick and RNG decision while
    // avoiding hundreds of thousands of one-tick Rust calls for a full match.
    // Live/recorded matches retain the one-tick diagnostic boundary.
    let advance_tick_budget: usize = if include_recording { 1 } else { 100 };
    let mut engine_chunks: u64 = 1;
    fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_ADVANCE_RETURN fixture_id={} chunk=1 tick_budget=1 finished={} elapsed_ms={}",
        fixture_id, finished, engine_started.elapsed().as_millis());
    fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_PLAY_PROGRESS fixture_id={} chunk={} tick_budget=1 elapsed_ms={}",
        fixture_id, engine_chunks, engine_started.elapsed().as_millis());
    fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_LOOP_ENTER fixture_id={} finished={} next_chunk={} next_tick_budget={}",
        fixture_id, finished, engine_chunks + 1, advance_tick_budget);
    let mut halftime_transition_complete = false;
    let mut halftime_movement_chunks = 0_u32;
    while !finished {
        // LiveMatchSession intentionally pauses at halftime until the same
        // repositioning gate used by the live UI is completed. Batch/offline
        // fixtures must drive that gate explicitly or they remain at 45'.
        let snapshot_before_advance = session.snapshot();
        // The clock can reach 45' before PeriodRunner has finalized the
        // first half and LiveMatchSession has swapped ends/set its halftime
        // gate. Only half_time_waiting is the authoritative transition signal.
        if !halftime_transition_complete && snapshot_before_advance.half_time_waiting {
            fc_print!("[FC_Sim][NativeEngineStage] stage=HALFTIME_MOVEMENT_BEGIN fixture_id={} match_clock_ms={} period={} half_time_waiting={}",
                fixture_id, snapshot_before_advance.match_clock_ms, snapshot_before_advance.period,
                snapshot_before_advance.half_time_waiting);
            let mut movement_complete = false;
            while !movement_complete {
                halftime_movement_chunks = halftime_movement_chunks.saturating_add(1);
                if halftime_movement_chunks > 100 {
                    MatchRuntime::set_events_mode(previous_events_mode);
                    return Err(format!(
                        "Halftime movement did not complete within 100 chunks for fixture {fixture_id}"
                    ));
                }
                movement_complete = match std::panic::catch_unwind(
                    std::panic::AssertUnwindSafe(|| session.advance_half_time_movement(10_000))
                ) {
                    Ok(value) => value,
                    Err(payload) => {
                        let message = payload.downcast_ref::<&str>().copied()
                            .or_else(|| payload.downcast_ref::<String>().map(String::as_str))
                            .unwrap_or("non-string Rust panic");
                        MatchRuntime::set_events_mode(previous_events_mode);
                        return Err(format!(
                            "Open Football panic during halftime movement for fixture {fixture_id}: {message}"
                        ));
                    }
                };
            }
            fc_print!("[FC_Sim][NativeEngineStage] stage=HALFTIME_MOVEMENT_COMPLETE fixture_id={} chunks={}",
                fixture_id, halftime_movement_chunks);
            let second_half_started = match std::panic::catch_unwind(
                std::panic::AssertUnwindSafe(|| session.start_second_half())
            ) {
                Ok(value) => value,
                Err(payload) => {
                    let message = payload.downcast_ref::<&str>().copied()
                        .or_else(|| payload.downcast_ref::<String>().map(String::as_str))
                        .unwrap_or("non-string Rust panic");
                    MatchRuntime::set_events_mode(previous_events_mode);
                    return Err(format!(
                        "Open Football panic starting second half for fixture {fixture_id}: {message}"
                    ));
                }
            };
            if !second_half_started {
                MatchRuntime::set_events_mode(previous_events_mode);
                return Err(format!(
                    "Open Football rejected second-half start after completed halftime movement for fixture {fixture_id}"
                ));
            }
            halftime_transition_complete = true;
            fc_print!("[FC_Sim][NativeEngineStage] stage=SECOND_HALF_STARTED fixture_id={} match_clock_ms={}",
                fixture_id, session.snapshot().match_clock_ms);
        }
        if engine_chunks >= 20_000 {
            MatchRuntime::set_events_mode(previous_events_mode);
            return Err(format!(
                "Open Football match exceeded 20000 advance chunks for fixture {fixture_id}; refusing an infinite batch loop"
            ));
        }
        let next_chunk = engine_chunks + 1;
        if include_recording && (next_chunk <= 3 || (801..=900).contains(&next_chunk) || next_chunk % 100 == 0) {
            fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_ADVANCE_BEGIN fixture_id={} chunk={} tick_budget={}",
                fixture_id, next_chunk, advance_tick_budget);
        }
        finished = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| session.advance(advance_tick_budget))) {
            Ok(value) => value,
            Err(payload) => {
                let message = payload.downcast_ref::<&str>().copied()
                    .or_else(|| payload.downcast_ref::<String>().map(String::as_str))
                    .unwrap_or("non-string Rust panic");
                fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_ADVANCE_PANIC fixture_id={} chunk={} tick_budget={} message={}",
                    fixture_id, next_chunk, advance_tick_budget, message);
                MatchRuntime::set_events_mode(previous_events_mode);
                return Err(format!("Open Football panic during session.advance chunk={next_chunk} tick_budget={advance_tick_budget}: {message}"));
            }
        };
        engine_chunks = next_chunk;
        if include_recording && (engine_chunks <= 3 || (801..=900).contains(&engine_chunks) || engine_chunks % 100 == 0) {
            fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_ADVANCE_RETURN fixture_id={} chunk={} tick_budget={} finished={} elapsed_ms={}",
                fixture_id, engine_chunks, advance_tick_budget, finished, engine_started.elapsed().as_millis());
            fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_PLAY_PROGRESS fixture_id={} chunk={} tick_budget={} elapsed_ms={}",
                fixture_id, engine_chunks, advance_tick_budget, engine_started.elapsed().as_millis());
        }
    }
    let result = session.into_result();
    let mut physical_state_updates = serde_json::Map::new();
    for (player_id, player) in physical_players.iter_mut() {
        let stats = result.player_stats.get(player_id);
        let appeared = result.physical_snapshots.get(player_id)
            .map(|snapshot| snapshot.minutes_played > 0.0)
            .unwrap_or_else(|| stats.map(|line| line.minutes_played > 0).unwrap_or(false));
        apply_fc_sim_disciplinary_result(
            player,
            stats.map(|line| line.yellow_cards).unwrap_or(0),
            stats.map(|line| line.red_cards).unwrap_or(0),
            appeared,
            competition_kind != CompetitionKind::Friendly,
        );
        player.load.daily_decay(date);
        if let Some(snapshot) = result.physical_snapshots.get(player_id) {
            player.on_match_exertion(MatchExertionInputs {
                minutes: snapshot.minutes_played,
                starting_condition: snapshot.starting_condition,
                final_match_energy: snapshot.final_match_energy,
                high_intensity_load_hint: snapshot.high_intensity_load_hint,
                injury: snapshot.injury,
            }, date, competition_kind == CompetitionKind::Friendly);
        }
        physical_state_updates.insert(player_id.to_string(), serialize_fc_physical_state(player));
    }
    fc_print!("[FC_Sim][NativeEngineStage] stage=ENGINE_PLAY_RETURN fixture_id={} elapsed_ms={} match_time_ms={} player_stats={} events={}",
        fixture_id, engine_started.elapsed().as_millis(), result.match_time_ms,
        result.player_stats.len(), result.position_data.match_events().len());
    MatchRuntime::set_events_mode(previous_events_mode);
    fc_print!("[FC_Sim][NativeEngineStage] stage=EVENTS_MODE_RESTORED fixture_id={} restored={}",
        fixture_id, previous_events_mode);
    let keeper_chase_after = KeeperChaseDiag::snapshot();
    let keeper_chase_delta: Vec<u64> = keeper_chase_after.iter()
        .zip(keeper_chase_before.iter())
        .map(|(after, before)| after.saturating_sub(*before))
        .collect();
    fc_print!("[FC_Sim][GoalkeeperTakeBallExitDiag] slots=[first_tick_total,ball_owned_all_exits,delivery_his_all_exits,left_keeper_area_all_exits,read_above_all_exits,gather_all_exits,timeout_all_exits,non_first_tick_exit_total] counts={:?}", keeper_chase_delta);
    let forward_census = ForwardCensus::snapshot();
    let midfielder_census = MidfielderCensus::snapshot();
    fc_print!("[FC_Sim][AttackCensus] forward_jobs={:?} runs={:?} run_doors={:?} run_ends={:?}", forward_census.job_ticks, forward_census.runs, forward_census.run_doors, forward_census.run_ends);
    fc_print!("[FC_Sim][AttackCensus] forward_requests={:?} approved={:?} taken={:?} refused={:?}", forward_census.requests, forward_census.approved, forward_census.taken, forward_census.refused);
    let shot_calls = helper_diag::CALLS.load(std::sync::atomic::Ordering::Relaxed);
    let shot_hardgate = helper_diag::HOLD_HARDGATE.load(std::sync::atomic::Ordering::Relaxed);
    let shot_far = helper_diag::HOLD_FAR.load(std::sync::atomic::Ordering::Relaxed);
    let shot_no_clear = helper_diag::HOLD_NO_CLEAR.load(std::sync::atomic::Ordering::Relaxed);
    let shot_reached_roll = helper_diag::REACHED_ROLL.load(std::sync::atomic::Ordering::Relaxed);
    let shot_roll_passed = helper_diag::ROLL_PASSED.load(std::sync::atomic::Ordering::Relaxed);
    let shot_pass_deferral = helper_diag::PASS_DEFERRAL.load(std::sync::atomic::Ordering::Relaxed);
    let shot_hold_after_roll = shot_reached_roll.saturating_sub(shot_roll_passed + shot_pass_deferral);
    let shot_pre_roll_unclassified = shot_calls.saturating_sub(shot_hardgate + shot_far + shot_no_clear + shot_reached_roll);
    let shot_mean_xg = if shot_reached_roll > 0 {
        helper_diag::SUM_XG_X1000.load(std::sync::atomic::Ordering::Relaxed) as f64 / 1000.0 / shot_reached_roll as f64
    } else { 0.0 };
    let shot_mean_willingness = if shot_reached_roll > 0 {
        helper_diag::SUM_WILLINGNESS_X1000.load(std::sync::atomic::Ordering::Relaxed) as f64 / 1000.0 / shot_reached_roll as f64
    } else { 0.0 };
    fc_print!("[FC_Sim][ForwardShotDecisionDiag] calls={} hardgate={} beyond_range={} no_clear_lane_or_angle={} reached_appetite_roll={} roll_approved={} pass_deferral={} hold_after_roll={} pre_roll_unclassified={} mean_xg={:.3} mean_willingness={:.3}",
        shot_calls, shot_hardgate, shot_far, shot_no_clear, shot_reached_roll, shot_roll_passed,
        shot_pass_deferral, shot_hold_after_roll, shot_pre_roll_unclassified, shot_mean_xg, shot_mean_willingness);

    let shot_distance = time_band_diag::TimeBandDiag::distance_snapshot();
    let shot_rejects = time_band_diag::TimeBandDiag::reject_snapshot();
    let shot_factors = time_band_diag::TimeBandDiag::will_factor_snapshot();
    for band in 0..time_band_diag::BANDS {
        let rolls = shot_distance[2][band];
        let factor_means: Vec<f64> = (0..time_band_diag::WFACTORS)
            .map(|factor| {
                if rolls > 0 {
                    shot_factors[factor][band] as f64 / 1_000_000.0 / rolls as f64
                } else { 0.0 }
            })
            .collect();
        let rejects_by_reason = [
            shot_rejects[0][band], shot_rejects[1][band], shot_rejects[2][band],
            shot_rejects[3][band], shot_rejects[4][band],
        ];
        let appetite_threshold_gap = factor_means[8] - factor_means[11];
        fc_print!("[FC_Sim][ForwardShotDistanceBand] band={} calls={} rolls={} approvals={} shots={} queued_lost={} possession_ticks={} xg_x1000={} on_target={} goals={} rejects_far_minxg_sixxg_noclear_pass={:?}",
            band, shot_distance[3][band], rolls, shot_distance[5][band], shot_distance[0][band],
            shot_distance[6][band], shot_distance[4][band], shot_distance[1][band],
            shot_distance[7][band], shot_distance[8][band], rejects_by_reason);
        fc_print!("[FC_Sim][ForwardShotFactorByDistance] band={} roll_samples={} mean_appetite_minus_threshold={:.6} factors_mean=[urge,reach,angle,lane,poise,boldness,situational,psychology,appetite,pressure_clarity,corridor_clarity,threshold,population_quality,match_standard,keeper_quality,defensive_quality,target_size,angle_term,corridor,clear_run,pressure_lift,discernment,desire,shot_history,spread,range_ease,bar_shape,bar_level,bar_population,bar_unfloored,threshold_floor]={:?}",
            band, rolls, appetite_threshold_gap, factor_means);
    }
    fc_print!("[FC_Sim][AttackCensus] midfielder_attack_jobs={:?} ahead={:?} strikes={} strike_ahead={} strike_in_area={}", midfielder_census.attack_job, midfielder_census.attack_job_ahead, midfielder_census.strikes, midfielder_census.strike_ahead, midfielder_census.strike_in_area);
    let score = result
        .score
        .as_ref()
        .ok_or_else(|| String::from("Open Football returned no match score"))?;

    // The engine's position lookup returns the nearest recorded sample. A 250 ms
    // export interval gives the Godot viewer enough points for smooth interpolation.
    let sample_interval_ms = 250_u64;
    let mut player_samples = 0_usize;
    let mut ball_samples = 0_usize;
    let mut frame_count = 0_usize;
    let mut frames = String::new();
    let mut timestamp = 0_u64;

    while include_recording && timestamp <= result.match_time_ms {
        if frame_count > 0 {
            frames.push(',');
        }

        frames.push_str(&format!("{{\"time_ms\":{timestamp},\"ball\":"));
        if let Some(ball) = result.position_data.get_ball_position_at(timestamp) {
            ball_samples += 1;
            frames.push_str(&format!(
                "{{\"x\":{:.3},\"y\":{:.3},\"z\":{:.3}}}",
                ball.x, ball.y, ball.z
            ));
        } else {
            frames.push_str("null");
        }

        frames.push_str(",\"players\":[");
        let mut first_player = true;
        for player_id in player_ids.iter().copied() {
            if let Some(position) = result
                .position_data
                .get_player_position_at(player_id, timestamp)
            {
                if !first_player {
                    frames.push(',');
                }
                first_player = false;
                player_samples += 1;
                let team_id = if home_player_set.contains(&player_id) { 1 } else { 2 };
                frames.push_str(&format!(
                    "{{\"player_id\":{player_id},\"team_id\":{team_id},\"x\":{:.3},\"y\":{:.3},\"z\":{:.3}}}",
                    position.x, position.y, position.z
                ));
            }
        }
        frames.push_str("]}");
        frame_count += 1;

        if timestamp.saturating_add(sample_interval_ms) > result.match_time_ms {
            break;
        }
        timestamp += sample_interval_ms;
    }

    let mut events_json = String::new();
    for (index, event) in result.position_data.match_events().iter().enumerate() {
        if index > 0 {
            events_json.push(',');
        }
        events_json.push_str(&format!(
            "{{\"timestamp\":{},\"category\":\"{}\",\"description\":\"{}\"}}",
            event.timestamp,
            escape_json_string(&event.category),
            escape_json_string(&event.description),
        ));
    }
    let event_count = result.position_data.match_events().len();
    // Open Football records the authoritative player-state transitions when event tracking is enabled.
    // Serialize the recorder once and export only its compact per-player state timeline.
    let player_states_json = if include_recording {
        let recording_value = serde_json::to_value(&result.position_data)
            .map_err(|error| format!("Could not serialize Open Football position recording: {error}"))?;
        recording_value.get("states").cloned()
            .unwrap_or_else(|| serde_json::Value::Object(serde_json::Map::new()))
    } else {
        serde_json::Value::Object(serde_json::Map::new())
    };
    let player_states_json = serde_json::to_string(&player_states_json)
        .map_err(|error| format!("Could not serialize player state timeline: {error}"))?;
    let goal_timeline = format!("{:?}", result.goal_timeline());
    let mut home_shots_total = 0_u32;
    let mut home_shots_on_target = 0_u32;
    let mut away_shots_total = 0_u32;
    let mut away_shots_on_target = 0_u32;
    let mut home_goals_from_stats = 0_u32;
    let mut away_goals_from_stats = 0_u32;
    let mut home_xg = 0.0_f32;
    let mut away_xg = 0.0_f32;
    let mut home_passes_into_box = 0_u32;
    let mut away_passes_into_box = 0_u32;
    for (player_id, stats) in result.player_stats.iter() {
        if home_player_set.contains(player_id) {
            home_shots_total += u32::from(stats.shots_total);
            home_shots_on_target += u32::from(stats.shots_on_target);
            home_goals_from_stats += u32::from(stats.goals);
            home_xg += stats.xg;
            home_passes_into_box += u32::from(stats.passes_into_box);
        } else if away_player_ids.contains(player_id) {
            away_shots_total += u32::from(stats.shots_total);
            away_shots_on_target += u32::from(stats.shots_on_target);
            away_goals_from_stats += u32::from(stats.goals);
            away_xg += stats.xg;
            away_passes_into_box += u32::from(stats.passes_into_box);
        }
    }
    // Export Open Football's authoritative per-player match lines.
    let mut player_match_records = Vec::with_capacity(player_ids.len());
    for player_id in player_ids.iter().copied() {
        let stats = result.player_stats.get(&player_id);
        let physical = result.physical_snapshots.get(&player_id);
        let minutes_played = physical
            .map(|snapshot| snapshot.minutes_played.round().clamp(0.0, 65535.0) as u16)
            .or_else(|| stats.map(|line| line.minutes_played))
            .unwrap_or(0);
        let team_id = if home_player_set.contains(&player_id) { 1 } else { 2 };
        player_match_records.push(serde_json::json!({
            "native_id": player_id, "team_id": team_id,
            "appeared": minutes_played > 0 || physical.is_some(),
            "minutes_played": minutes_played,
            "goals": stats.map(|line| line.goals).unwrap_or(0),
            "assists": stats.map(|line| line.assists).unwrap_or(0),
            "own_goals": stats.map(|line| line.own_goals).unwrap_or(0),
            "shots_total": stats.map(|line| line.shots_total).unwrap_or(0),
            "shots_on_target": stats.map(|line| line.shots_on_target).unwrap_or(0),
            "passes_attempted": stats.map(|line| line.passes_attempted).unwrap_or(0),
            "passes_completed": stats.map(|line| line.passes_completed).unwrap_or(0),
            "tackles": stats.map(|line| line.tackles).unwrap_or(0),
            "interceptions": stats.map(|line| line.interceptions).unwrap_or(0),
            "saves": stats.map(|line| line.saves).unwrap_or(0),
                    "shots_faced": stats.map(|line| line.shots_faced).unwrap_or(0),
                    "blocks": stats.map(|line| line.blocks).unwrap_or(0),
                    "clearances": stats.map(|line| line.clearances).unwrap_or(0),
            "fouls": stats.map(|line| line.fouls).unwrap_or(0),
            "yellow_cards": stats.map(|line| line.yellow_cards).unwrap_or(0),
            "red_cards": stats.map(|line| line.red_cards).unwrap_or(0),
            "match_rating": stats.map(|line| line.match_rating).unwrap_or(0.0),
            "xg": stats.map(|line| line.xg).unwrap_or(0.0),
            "key_passes": stats.map(|line| line.key_passes).unwrap_or(0),
            "progressive_passes": stats.map(|line| line.progressive_passes).unwrap_or(0),
            "successful_dribbles": stats.map(|line| line.successful_dribbles).unwrap_or(0),
            "attempted_dribbles": stats.map(|line| line.attempted_dribbles).unwrap_or(0),
            "injury_recorded": physical.and_then(|snapshot| snapshot.injury).is_some(),
            "starting_condition": physical.map(|snapshot| snapshot.starting_condition).unwrap_or(0),
            "final_match_energy": physical.map(|snapshot| snapshot.final_match_energy).unwrap_or(0)
        }));
    }
    let player_match_stats_json = serde_json::to_string(&player_match_records)
        .map_err(|error| format!("Could not serialize per-player match statistics: {error}"))?;
    let substitution_records: Vec<serde_json::Value> = result.substitutions.iter().map(|sub| {
        serde_json::json!({
            "team_id": sub.team_id, "player_out_native_id": sub.player_out_id,
            "player_in_native_id": sub.player_in_id, "match_time_ms": sub.match_time_ms,
            "reason": format!("{:?}", sub.reason)
        })
    }).collect();
    let substitutions_json = serde_json::to_string(&substitution_records)
        .map_err(|error| format!("Could not serialize substitutions: {error}"))?;
    let mut shot_events_json = String::new();
    let mut shot_event_count = 0_usize;
    for event in result.position_data.match_events().iter() {
        let searchable = format!("{} {}", event.category, event.description).to_lowercase();
        if !searchable.contains("shoot") && !searchable.contains("shot") {
            continue;
        }
        if shot_event_count > 0 {
            shot_events_json.push(',');
        }
        shot_events_json.push_str(&format!(
            "{{\"timestamp\":{},\"category\":\"{}\",\"description\":\"{}\"}}",
            event.timestamp,
            escape_json_string(&event.category),
            escape_json_string(&event.description),
        ));
        shot_event_count += 1;
    }

    let attack_census = [
        format!("{:?}", forward_census.job_ticks),
        format!("{:?}", forward_census.runs),
        format!("{:?}", forward_census.run_doors),
        format!("{:?}", forward_census.run_ends),
        format!("{:?}", forward_census.requests),
        format!("{:?}", forward_census.approved),
        format!("{:?}", forward_census.taken),
        format!("{:?}", forward_census.refused),
        format!("{:?}", midfielder_census.attack_job),
        format!("{:?}", midfielder_census.attack_job_ahead),
        midfielder_census.strikes.to_string(),
        midfielder_census.strike_ahead.to_string(),
        midfielder_census.strike_in_area.to_string(),
    ];

    let opportunity_summary = helper_diag::HelperDiag::opportunity_summary();
    let opportunity_records: Vec<serde_json::Value> = helper_diag::HelperDiag::opportunity_jsonl_snapshot()
        .into_iter()
        .map(|line| serde_json::from_str(&line)
            .map_err(|error| format!("Could not parse shot opportunity diagnostic: {error}")))
        .collect::<Result<Vec<_>, _>>()?;
    let opportunity_hold_outcomes = opportunity_records.iter()
        .filter(|row| row.get("outcome_code").and_then(|value| value.as_u64()) == Some(3))
        .count() as u64;
    let shot_decision_diagnostics = serde_json::json!({
        "schema_version": 1,
        "urge_response_exponent": open_football_core::shot_decision_math::ShotDecisionMath::URGE_RESPONSE_EXPONENT,
        "summary": {
            "unique_opportunities": opportunity_summary[0],
            "better_placed": opportunity_summary[1],
            "shoot_outcomes": opportunity_summary[2],
            "pass_outcomes": opportunity_summary[3],
            "hold_outcomes": opportunity_hold_outcomes,
            "samples": opportunity_summary[4],
            "dropped_opportunities": helper_diag::HelperDiag::opportunity_capture_dropped()
        },
        "caller_labels": helper_diag::CALLER_LABELS,
        "caller_outcomes_shoot_pass_hold": helper_diag::HelperDiag::caller_outcome_snapshot(),
        "opportunities": opportunity_records
    });
    let mut output = format!(
        "{{\"status\":\"MATCH_DATA_OK\",\"schema_version\":10,\"field_width\":840,\"field_height\":545,\"home_score\":{},\"away_score\":{},\"goal_count\":{},\"players\":{},\"goal_timeline_debug\":\"{}\",\"home_shots_total\":{},\"home_shots_on_target\":{},\"away_shots_total\":{},\"away_shots_on_target\":{},\"home_goals_from_stats\":{},\"away_goals_from_stats\":{},\"home_xg\":{:.3},\"away_xg\":{:.3},\"home_passes_into_box\":{},\"away_passes_into_box\":{},\"shot_event_count\":{},\"shot_events\":[{}],\"attack_census\":{{\"forward_job_ticks\":\"{}\",\"forward_runs\":\"{}\",\"forward_run_doors\":\"{}\",\"forward_run_ends\":\"{}\",\"forward_requests\":\"{}\",\"forward_approved\":\"{}\",\"forward_taken\":\"{}\",\"forward_refused\":\"{}\",\"midfielder_attack_jobs\":\"{}\",\"midfielder_attack_ahead\":\"{}\",\"midfielder_strikes\":\"{}\",\"midfielder_strikes_ahead\":\"{}\",\"midfielder_strikes_in_area\":\"{}\"}},\"duration_ms\":{},\"sample_interval_ms\":{},\"frame_count\":{},\"player_sample_count\":{},\"ball_sample_count\":{},\"event_count\":{},\"events\":[{}],\"player_states\":{},\"player_physical_states\":{},\"frames\":[{}]}}",
        score.home_team.get(),
        score.away_team.get(),
        result.goal_timeline().len(),
        player_metadata_json,
        escape_json_string(&goal_timeline),
        home_shots_total,
        home_shots_on_target,
        away_shots_total,
        away_shots_on_target,
        home_goals_from_stats,
        away_goals_from_stats,
        home_xg,
        away_xg,
        home_passes_into_box,
        away_passes_into_box,
        shot_event_count,
        shot_events_json,
        escape_json_string(&attack_census[0]),
        escape_json_string(&attack_census[1]),
        escape_json_string(&attack_census[2]),
        escape_json_string(&attack_census[3]),
        escape_json_string(&attack_census[4]),
        escape_json_string(&attack_census[5]),
        escape_json_string(&attack_census[6]),
        escape_json_string(&attack_census[7]),
        escape_json_string(&attack_census[8]),
        escape_json_string(&attack_census[9]),
        escape_json_string(&attack_census[10]),
        escape_json_string(&attack_census[11]),
        escape_json_string(&attack_census[12]),
        result.match_time_ms,
        sample_interval_ms,
        frame_count,
        player_samples,
        ball_samples,
        event_count,
        events_json,
        player_states_json,
        serde_json::Value::Object(physical_state_updates),
        frames
    );
    let _ = output.pop();
    output.push_str(",\"shot_decision_diagnostics\":");
    output.push_str(&serde_json::to_string(&shot_decision_diagnostics)
        .map_err(|error| format!("Could not serialize shot decision diagnostics: {error}"))?);
    output.push_str(",\"player_match_stats\":");
    output.push_str(&player_match_stats_json);
    output.push_str(",\"substitutions\":");
    output.push_str(&substitutions_json);
    output.push('}');
    Ok(output)
}

fn escape_json_string(value: &str) -> String {
    let mut escaped = String::with_capacity(value.len());
    for character in value.chars() {
        match character {
            '\\' => escaped.push_str("\\\\"),
            '"' => escaped.push_str("\\\""),
            '\n' => escaped.push_str("\\n"),
            '\r' => escaped.push_str("\\r"),
            '\t' => escaped.push_str("\\t"),
            character if character.is_control() => escaped.push(' '),
            character => escaped.push(character),
        }
    }
    escaped
}


#[cfg(test)]
mod fc_sim_source_attribute_tests {
    use super::*;
    use serde_json::json;

    fn sample_player() -> serde_json::Value {
        json!({
            "player_id":"test-1","position":"GK",
            "source_attributes":{
                "technical":{"corners":50,"crossing":50,"dribbling":50,"finishing":50,"first_touch":50,"free_kick_taking":50,"heading":50,"long_shots":50,"long_throws":50,"marking":50,"passing":50,"penalty_taking":50,"tackling":50,"technique":50},
                "mental":{"aggression":50,"anticipation":50,"bravery":50,"composure":50,"concentration":50,"decisions":50,"determination":50,"flair":50,"leadership":50,"off_the_ball":50,"positioning":50,"teamwork":50,"vision":50,"work_rate":50},
                "physical":{"acceleration":50,"agility":50,"balance":50,"jumping_reach":50,"natural_fitness":50,"pace":50,"stamina":50,"strength":50},
                "goalkeeping":{"aerial_reach":50,"command_of_area":50,"communication":50,"eccentricity":50,"handling":50,"kicking":50,"one_on_ones":50,"reflexes":50,"rushing_out":50,"punching":50,"throwing":50}
            }
        })
    }

    #[test]
    fn fm_scale_endpoints_and_midpoint_are_mapped() {
        assert!((fm_skill_from_raw(1.0)-1.0).abs()<0.0001);
        assert!((fm_skill_from_raw(99.0)-20.0).abs()<0.0001);
        assert!((fm_skill_from_raw(50.0)-(1.0+49.0*19.0/98.0)).abs()<0.0001);
    }
    #[test]
    fn complete_goalkeeper_profile_is_accepted() { assert!(validate_fm_source_attributes(&sample_player()).is_ok()); }
    #[test]
    fn missing_attribute_is_rejected() {
        let mut p=sample_player(); p["source_attributes"]["technical"].as_object_mut().unwrap().remove("finishing");
        assert!(validate_fm_source_attributes(&p).err().unwrap().contains("technical.finishing"));
    }
    #[test]
    fn out_of_range_attribute_is_rejected() {
        let mut p=sample_player(); p["source_attributes"]["physical"]["pace"]=json!(100);
        assert!(validate_fm_source_attributes(&p).err().unwrap().contains("outside FM 1..99"));
    }
    #[test]
    fn non_goalkeeper_cannot_have_goalkeeper_attributes() {
        let mut p=sample_player(); p["position"]=json!("CB");
        assert!(validate_fm_source_attributes(&p).err().unwrap().contains("non-goalkeeper"));
    }
    #[test]
    fn non_numeric_attribute_is_rejected() {
        let mut p=sample_player(); p["source_attributes"]["mental"]["decisions"]=json!("65");
        assert!(validate_fm_source_attributes(&p).err().unwrap().contains("mental.decisions"));
    }
    #[test]
    fn all_runtime_database_players_pass_source_attribute_validation() {
        let document: serde_json::Value = serde_json::from_str(KLEAGUE_PLAYERS_JSON).unwrap();
        let players = document["players"].as_array().unwrap();
        assert!(!players.is_empty(), "runtime player database must not be empty");
        for player in players {
            validate_fm_source_attributes(player).unwrap_or_else(|error| {
                panic!("Runtime DB source attribute validation failed: {error}")
            });
        }
    }

    #[test]
    fn source_attributes_map_to_every_open_football_skill_field() {
        let mut player = sample_player();
        player["position"] = json!("GK");

        // Distinct values make swapped or accidentally reused source keys detectable.
        let groups = [
            ("technical", &FM_TECHNICAL_KEYS[..], 10_u32),
            ("mental", &FM_MENTAL_KEYS[..], 30_u32),
            ("physical", &FM_PHYSICAL_KEYS[..], 50_u32),
            ("goalkeeping", &FM_GOALKEEPING_KEYS[..], 70_u32),
        ];
        for (group, keys, base) in groups {
            for (index, key) in keys.iter().enumerate() {
                player["source_attributes"][group][*key] = json!(base + index as u32);
            }
        }

        let skills = build_fm_skills(&player);
        let expected = |raw: f64| fm_skill_from_raw(raw);

        macro_rules! check {
            ($actual:expr, $raw:expr, $label:expr) => {
                assert!((($actual) - expected($raw as f64)).abs() < 0.0001, "mapping mismatch: {}", $label);
            };
        }

        let t = &skills.technical;
        for (actual, index, label) in [
            (t.corners, 0, "technical.corners"), (t.crossing, 1, "technical.crossing"),
            (t.dribbling, 2, "technical.dribbling"), (t.finishing, 3, "technical.finishing"),
            (t.first_touch, 4, "technical.first_touch"), (t.free_kicks, 5, "technical.free_kick_taking"),
            (t.heading, 6, "technical.heading"), (t.long_shots, 7, "technical.long_shots"),
            (t.long_throws, 8, "technical.long_throws"), (t.marking, 9, "technical.marking"),
            (t.passing, 10, "technical.passing"), (t.penalty_taking, 11, "technical.penalty_taking"),
            (t.tackling, 12, "technical.tackling"), (t.technique, 13, "technical.technique"),
        ] {
            check!(actual, 10 + index, label);
        }

        let m = &skills.mental;
        for (actual, index, label) in [
            (m.aggression, 0, "mental.aggression"), (m.anticipation, 1, "mental.anticipation"),
            (m.bravery, 2, "mental.bravery"), (m.composure, 3, "mental.composure"),
            (m.concentration, 4, "mental.concentration"), (m.decisions, 5, "mental.decisions"),
            (m.determination, 6, "mental.determination"), (m.flair, 7, "mental.flair"),
            (m.leadership, 8, "mental.leadership"), (m.off_the_ball, 9, "mental.off_the_ball"),
            (m.positioning, 10, "mental.positioning"), (m.teamwork, 11, "mental.teamwork"),
            (m.vision, 12, "mental.vision"), (m.work_rate, 13, "mental.work_rate"),
        ] {
            check!(actual, 30 + index, label);
        }

        let p = &skills.physical;
        for (actual, index, label) in [
            (p.acceleration, 0, "physical.acceleration"), (p.agility, 1, "physical.agility"),
            (p.balance, 2, "physical.balance"), (p.jumping, 3, "physical.jumping_reach"),
            (p.natural_fitness, 4, "physical.natural_fitness"), (p.pace, 5, "physical.pace"),
            (p.stamina, 6, "physical.stamina"), (p.strength, 7, "physical.strength"),
        ] {
            check!(actual, 50 + index, label);
        }

        let g = &skills.goalkeeping;
        for (actual, index, label) in [
            (g.aerial_reach, 0, "goalkeeping.aerial_reach"),
            (g.command_of_area, 1, "goalkeeping.command_of_area"),
            (g.communication, 2, "goalkeeping.communication"),
            (g.eccentricity, 3, "goalkeeping.eccentricity"),
            (g.handling, 4, "goalkeeping.handling"), (g.kicking, 5, "goalkeeping.kicking"),
            (g.one_on_ones, 6, "goalkeeping.one_on_ones"), (g.reflexes, 7, "goalkeeping.reflexes"),
            (g.rushing_out, 8, "goalkeeping.rushing_out"), (g.punching, 9, "goalkeeping.punching"),
            (g.throwing, 10, "goalkeeping.throwing"),
        ] {
            check!(actual, 70 + index, label);
        }
        check!(g.first_touch, 14, "goalkeeping.first_touch <- technical.first_touch");
        check!(g.passing, 20, "goalkeeping.passing <- technical.passing");
    }

    #[test]
    fn field_player_skills_do_not_receive_goalkeeper_source_values() {
        let mut player = sample_player();
        player["position"] = json!("CB");
        player["source_attributes"]["goalkeeping"] = json!({});
        assert!(validate_fm_source_attributes(&player).is_ok());
        let skills = build_fm_skills(&player);
        let defaults = PlayerSkills::default();
        let g = &skills.goalkeeping;
        let d = &defaults.goalkeeping;
        for (actual, default_value, label) in [
            (g.aerial_reach, d.aerial_reach, "aerial_reach"),
            (g.command_of_area, d.command_of_area, "command_of_area"),
            (g.communication, d.communication, "communication"),
            (g.eccentricity, d.eccentricity, "eccentricity"),
            (g.first_touch, d.first_touch, "first_touch"),
            (g.handling, d.handling, "handling"),
            (g.kicking, d.kicking, "kicking"),
            (g.one_on_ones, d.one_on_ones, "one_on_ones"),
            (g.passing, d.passing, "passing"),
            (g.punching, d.punching, "punching"),
            (g.reflexes, d.reflexes, "reflexes"),
            (g.rushing_out, d.rushing_out, "rushing_out"),
            (g.throwing, d.throwing, "throwing"),
        ] {
            assert!((actual - default_value).abs() < 0.0001, "field player unexpectedly received goalkeeper value: {label}");
        }
    }

}


// Local full-database regression audit. This deliberately calls the production
// build_fm_skills() function rather than maintaining a second mapping implementation.
#[cfg(test)]
mod fc_sim_full_player_mapping_audit {
    use super::*;

    fn assert_player_skill(
        player: &serde_json::Value,
        player_id: &str,
        actual: f32,
        group: &str,
        key: &str,
        checked: &mut usize,
    ) {
        let expected = fm_skill_from_group(player, group, key);
        let error = (actual - expected).abs();
        assert!(
            error <= 0.0001,
            "PLAYER_SKILL_MAPPING_MISMATCH player_id={} group={} key={} actual={:.6} expected={:.6} error={:.6}",
            player_id, group, key, actual, expected, error
        );
        *checked += 1;
    }

    #[test]
    fn all_runtime_players_match_production_open_football_skill_mapping() {
        let document: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime_players.json must parse");
        let players = document["players"]
            .as_array()
            .expect("runtime_players.json must contain players array");

        let player_count = players.len();
        assert!(player_count > 0, "runtime player database must not be empty");

        let defaults = PlayerSkills::default();
        let mut total_fields_checked = 0usize;
        let mut goalkeeper_players = 0usize;
        let mut field_players = 0usize;

        for player in players {
            validate_fm_source_attributes(player)
                .unwrap_or_else(|error| panic!("SOURCE_ATTRIBUTE_INVALID: {error}"));

            let player_id = player
                .get("player_id")
                .and_then(|v| v.as_str())
                .unwrap_or("UNKNOWN");
            let name = player
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("UNKNOWN");
            let position = player
                .get("position")
                .and_then(|v| v.as_str())
                .unwrap_or("UNKNOWN");

            // This is the exact production mapping function used to build match players.
            let mapped = build_fm_skills(player);
            let mut checked = 0usize;

            macro_rules! check {
                ($actual:expr, $group:expr, $key:expr) => {
                    assert_player_skill(
                        player,
                        player_id,
                        $actual,
                        $group,
                        $key,
                        &mut checked,
                    );
                };
            }

            // Technical: 14 fields.
            check!(mapped.technical.corners, "technical", "corners");
            check!(mapped.technical.crossing, "technical", "crossing");
            check!(mapped.technical.dribbling, "technical", "dribbling");
            check!(mapped.technical.finishing, "technical", "finishing");
            check!(mapped.technical.first_touch, "technical", "first_touch");
            check!(mapped.technical.free_kicks, "technical", "free_kick_taking");
            check!(mapped.technical.heading, "technical", "heading");
            check!(mapped.technical.long_shots, "technical", "long_shots");
            check!(mapped.technical.long_throws, "technical", "long_throws");
            check!(mapped.technical.marking, "technical", "marking");
            check!(mapped.technical.passing, "technical", "passing");
            check!(mapped.technical.penalty_taking, "technical", "penalty_taking");
            check!(mapped.technical.tackling, "technical", "tackling");
            check!(mapped.technical.technique, "technical", "technique");

            // Mental: 14 fields.
            check!(mapped.mental.aggression, "mental", "aggression");
            check!(mapped.mental.anticipation, "mental", "anticipation");
            check!(mapped.mental.bravery, "mental", "bravery");
            check!(mapped.mental.composure, "mental", "composure");
            check!(mapped.mental.concentration, "mental", "concentration");
            check!(mapped.mental.decisions, "mental", "decisions");
            check!(mapped.mental.determination, "mental", "determination");
            check!(mapped.mental.flair, "mental", "flair");
            check!(mapped.mental.leadership, "mental", "leadership");
            check!(mapped.mental.off_the_ball, "mental", "off_the_ball");
            check!(mapped.mental.positioning, "mental", "positioning");
            check!(mapped.mental.teamwork, "mental", "teamwork");
            check!(mapped.mental.vision, "mental", "vision");
            check!(mapped.mental.work_rate, "mental", "work_rate");

            // Physical: 8 fields.
            check!(mapped.physical.acceleration, "physical", "acceleration");
            check!(mapped.physical.agility, "physical", "agility");
            check!(mapped.physical.balance, "physical", "balance");
            check!(mapped.physical.jumping, "physical", "jumping_reach");
            check!(mapped.physical.natural_fitness, "physical", "natural_fitness");
            check!(mapped.physical.pace, "physical", "pace");
            check!(mapped.physical.stamina, "physical", "stamina");
            check!(mapped.physical.strength, "physical", "strength");

            // Goalkeeper: 11 FM fields + two documented technical-source aliases.
            // Outfield players must retain all 13 Open Football goalkeeper defaults.
            let goalkeeper_values = [
                ("aerial_reach", mapped.goalkeeping.aerial_reach, defaults.goalkeeping.aerial_reach),
                ("command_of_area", mapped.goalkeeping.command_of_area, defaults.goalkeeping.command_of_area),
                ("communication", mapped.goalkeeping.communication, defaults.goalkeeping.communication),
                ("eccentricity", mapped.goalkeeping.eccentricity, defaults.goalkeeping.eccentricity),
                ("first_touch", mapped.goalkeeping.first_touch, defaults.goalkeeping.first_touch),
                ("handling", mapped.goalkeeping.handling, defaults.goalkeeping.handling),
                ("kicking", mapped.goalkeeping.kicking, defaults.goalkeeping.kicking),
                ("one_on_ones", mapped.goalkeeping.one_on_ones, defaults.goalkeeping.one_on_ones),
                ("passing", mapped.goalkeeping.passing, defaults.goalkeeping.passing),
                ("punching", mapped.goalkeeping.punching, defaults.goalkeeping.punching),
                ("reflexes", mapped.goalkeeping.reflexes, defaults.goalkeeping.reflexes),
                ("rushing_out", mapped.goalkeeping.rushing_out, defaults.goalkeeping.rushing_out),
                ("throwing", mapped.goalkeeping.throwing, defaults.goalkeeping.throwing),
            ];

            if position == "GK" {
                goalkeeper_players += 1;
                check!(mapped.goalkeeping.aerial_reach, "goalkeeping", "aerial_reach");
                check!(mapped.goalkeeping.command_of_area, "goalkeeping", "command_of_area");
                check!(mapped.goalkeeping.communication, "goalkeeping", "communication");
                check!(mapped.goalkeeping.eccentricity, "goalkeeping", "eccentricity");
                check!(mapped.goalkeeping.first_touch, "technical", "first_touch");
                check!(mapped.goalkeeping.handling, "goalkeeping", "handling");
                check!(mapped.goalkeeping.kicking, "goalkeeping", "kicking");
                check!(mapped.goalkeeping.one_on_ones, "goalkeeping", "one_on_ones");
                check!(mapped.goalkeeping.passing, "technical", "passing");
                check!(mapped.goalkeeping.punching, "goalkeeping", "punching");
                check!(mapped.goalkeeping.reflexes, "goalkeeping", "reflexes");
                check!(mapped.goalkeeping.rushing_out, "goalkeeping", "rushing_out");
                check!(mapped.goalkeeping.throwing, "goalkeeping", "throwing");
            } else {
                field_players += 1;
                for (field, actual, default_value) in goalkeeper_values {
                    let error = (actual - default_value).abs();
                    assert!(
                        error <= 0.0001,
                        "UNEXPECTED_OUTFIELD_GOALKEEPER_SKILL player_id={} field={} actual={:.6} default={:.6}",
                        player_id, field, actual, default_value
                    );
                    checked += 1;
                }
            }

            assert_eq!(
                checked,
                49,
                "unexpected mapped skill field count for player_id={}",
                player_id
            );
            total_fields_checked += checked;

            println!(
                "[FC_Sim][PlayerMapping687] player_id={} name={} position={} fields_checked={} result=PASS",
                player_id, name, position, checked
            );
        }

        assert_eq!(goalkeeper_players + field_players, player_count);
        assert_eq!(total_fields_checked, player_count * 49);

        println!(
            "[FC_SIM_PLAYER_MAPPING_AUDIT_SUMMARY] players={} fields_checked={} goalkeepers={} field_players={} mismatches=0 result=PASS",
            players.len(),
            total_fields_checked,
            goalkeeper_players,
            field_players
        );
    }
}


// Integration audit: build every registered 2027 K League club squad through
// the same production path used by live Open Football match creation.
#[cfg(test)]
mod fc_sim_28_team_squad_audit {
    use super::*;
    use std::collections::{HashMap, HashSet};

    #[test]
    fn paju_matchday_squad_excludes_all_synthetic_placeholders() {
        let players_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime_players.json must parse");
        let players = players_doc["players"].as_array().expect("players array missing");
        let synthetic_ids: HashSet<u32> = players.iter()
            .filter(|player| {
                player["club_id"] == "PAJU_FRONTIER"
                    && player["is_real_player"].as_bool() == Some(false)
            })
            .filter_map(|player| player["native_id"].as_u64().map(|id| id as u32))
            .collect();
        let real_ids: HashSet<u32> = players.iter()
            .filter(|player| {
                player["club_id"] == "PAJU_FRONTIER"
                    && player["is_real_player"].as_bool() == Some(true)
            })
            .filter_map(|player| player["native_id"].as_u64().map(|id| id as u32))
            .collect();

        assert_eq!(synthetic_ids.len(), 18, "Paju placeholder inventory changed");
        assert!(real_ids.len() >= 11, "Paju needs at least eleven real registered players");

        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("valid fixture date");
        let squad = build_kleague_squad("PAJU_FRONTIER", 1, date)
            .expect("Paju squad must build from real players");
        let selected: Vec<u32> = squad.main_squad.iter()
            .chain(squad.substitutes.iter())
            .map(|player| player.id)
            .collect();

        assert_eq!(squad.main_squad.len(), 11);
        assert!(selected.iter().all(|id| real_ids.contains(id)),
            "Paju matchday squad contains a player outside its real runtime roster");
        assert!(selected.iter().all(|id| !synthetic_ids.contains(id)),
            "Paju synthetic placeholder entered the matchday squad");
    }

    #[test]
    fn all_runtime_kleague_clubs_build_valid_open_football_squads() {
        let players_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime_players.json must parse");
        let teams_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_TEAMS_JSON).expect("runtime_teams.json must parse");
        let players = players_doc["players"].as_array().expect("players array missing");
        let teams = teams_doc["teams"].as_array().expect("teams array missing");

        assert!(!teams.is_empty(), "runtime team database must not be empty");
        assert!(!players.is_empty(), "runtime player database must not be empty");
        assert!(!teams.iter().any(|team| team["club_id"] == "GIMCHEON_SANGMU"));
        assert!(!players.iter().any(|player| player["club_id"] == "GIMCHEON_SANGMU"));
        let real_player_count = players.iter()
            .filter(|player| player["is_real_player"].as_bool() == Some(true))
            .count();
        let synthetic_player_count = players.iter()
            .filter(|player| player["is_real_player"].as_bool() == Some(false))
            .count();
        assert_eq!(real_player_count + synthetic_player_count, players.len(),
            "every runtime player must be explicitly real or synthetic");
        assert_eq!(players.iter().filter(|player| {
            player["is_real_player"].as_bool() == Some(true)
                && player["birth_date"].as_str().is_some_and(|date| !date.is_empty())
        }).count(), real_player_count, "all real player birth dates must reach the native runtime");

        let mut team_ids = HashSet::new();
        let mut roster_counts: HashMap<String, usize> = HashMap::new();
        let mut goalkeeper_rosters = HashSet::new();
        let mut goalkeeper_count = 0usize;
        for player in players {
            validate_fm_source_attributes(player)
                .unwrap_or_else(|error| panic!("SOURCE_ATTRIBUTE_INVALID: {error}"));
            let player_id = player["player_id"].as_str().expect("player_id missing");
            let club_id = player["club_id"].as_str().expect("club_id missing");
            assert!(!player_id.is_empty(), "empty player_id");
            *roster_counts.entry(club_id.to_string()).or_default() += 1;
            if player["position"].as_str() == Some("GK")
                && player["is_real_player"].as_bool() == Some(true)
            {
                goalkeeper_count += 1;
                goalkeeper_rosters.insert(club_id.to_string());
            }
        }

        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("valid fixture date");
        let mut selected_players_total = 0usize;
        let mut clubs_by_league: HashMap<String, usize> = HashMap::new();

        for (index, team) in teams.iter().enumerate() {
            let club_id = team["club_id"].as_str().expect("club_id missing");
            let team_name = team["name"].as_str().unwrap_or(club_id);
            let league = team["league"].as_str().unwrap_or("UNKNOWN");
            assert!(team_ids.insert(club_id.to_string()), "duplicate club_id={club_id}");
            let registered = *roster_counts.get(club_id).unwrap_or(&0);
            let real_registered = players.iter().filter(|player| {
                player["club_id"].as_str() == Some(club_id)
                    && player["is_real_player"].as_bool() == Some(true)
            }).count();
            assert!(real_registered >= 11,
                "{team_name} has only {real_registered} real registered players (total={registered})");
            assert!(goalkeeper_rosters.contains(club_id), "{team_name} has no registered goalkeeper");

            let squad = build_kleague_squad(club_id, (index + 1) as u32, date)
                .unwrap_or_else(|error| panic!("SQUAD_BUILD_FAILED club={club_id}: {error}"));
            assert_eq!(squad.main_squad.len(), 11, "{team_name} starting XI size");
            assert!(squad.substitutes.len() <= 9, "{team_name} substitute count exceeds 9");

            let real_roster_ids: HashSet<u32> = players.iter()
                .filter(|player| {
                    player["club_id"].as_str() == Some(club_id)
                        && player["is_real_player"].as_bool() == Some(true)
                })
                .filter_map(|player| player["native_id"].as_u64().map(|id| id as u32))
                .collect();
            let mut ids = HashSet::new();
            for player in squad.main_squad.iter().chain(squad.substitutes.iter()) {
                assert!(ids.insert(player.id), "duplicate selected player id={} club={club_id}", player.id);
                assert!(real_roster_ids.contains(&player.id),
                    "synthetic or foreign player selected: player_id={} club={club_id}", player.id);
            }
            assert_eq!(ids.len(), squad.main_squad.len() + squad.substitutes.len());
            selected_players_total += ids.len();
            *clubs_by_league.entry(league.to_string()).or_default() += 1;

            println!(
                "[FC_SIM_KLEAGUE_28_TEAM_SQUAD] club_id={} team={} league={} registered={} starters={} substitutes={} selected={} result=PASS",
                club_id, team_name, league, registered, squad.main_squad.len(),
                squad.substitutes.len(), ids.len()
            );
        }

        assert_eq!(team_ids.len(), teams.len());
        assert!(roster_counts.keys().all(|club_id| team_ids.contains(club_id)), "runtime contains players without a registered club");
        assert_eq!(roster_counts.values().sum::<usize>(), players.len());
        assert_eq!(clubs_by_league.get("K1").copied().unwrap_or(0), 14);
        assert!(clubs_by_league.get("K2").copied().unwrap_or(0) > 0, "runtime database must contain K2 clubs");

        println!(
            "[FC_SIM_KLEAGUE_28_TEAM_SQUAD_AUDIT_SUMMARY] teams={} players={} goalkeepers={} k1={} k2={} squad_builds={} selected_player_entries={} result=PASS",
            team_ids.len(), players.len(), goalkeeper_count,
            clubs_by_league.get("K1").copied().unwrap_or(0),
            clubs_by_league.get("K2").copied().unwrap_or(0),
            team_ids.len(), selected_players_total
        );
    }
}


// Deterministic, standalone pilot: execute real Open Football matches using
// the production 2027 K League roster builder. No Godot API is called here.
#[cfg(test)]
mod fc_sim_kleague_match_simulation_pilot {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn two_real_kleague_fixtures_complete_and_emit_player_statistics() {
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("valid fixture date");
        let fixtures = [
            ("SUWON_BLUEWINGS", "FC_SEOUL", "fc-sim-pilot-k1-suwon-seoul"),
            ("PAJU_FRONTIER", "GIMPO_FC", "fc-sim-pilot-k2-paju-gimpo"),
        ];
        let mut total_player_records = 0usize;
        let mut total_shots = 0u32;
        let mut total_goals = 0u32;

        for (home_id, away_id, fixture_id) in fixtures {
            let home = build_kleague_squad(home_id, 1, date)
                .unwrap_or_else(|error| panic!("HOME_SQUAD_FAILED club={home_id}: {error}"));
            let away = build_kleague_squad(away_id, 2, date)
                .unwrap_or_else(|error| panic!("AWAY_SQUAD_FAILED club={away_id}: {error}"));

            let home_name = home.team_name.clone();
            let away_name = away.team_name.clone();
            let home_ids: HashSet<u32> = home.main_squad.iter()
                .chain(home.substitutes.iter()).map(|player| player.id).collect();
            let away_ids: HashSet<u32> = away.main_squad.iter()
                .chain(away.substitutes.iter()).map(|player| player.id).collect();
            assert_eq!(home_ids.len(), home.main_squad.len() + home.substitutes.len());
            assert_eq!(away_ids.len(), away.main_squad.len() + away.substitutes.len());
            assert!(home_ids.is_disjoint(&away_ids), "same player selected for both teams");

            let fixture = FixtureContext::new(fixture_id, date, CompetitionKind::Friendly, false);
            let mut config = MatchEngineConfig::for_fixture(&fixture, false);
            config.seed = Some(fixture.seed);
            let result = FootballEngine::<840, 545>::play_with_config(home, away, config);

            let score = result.score.as_ref()
                .unwrap_or_else(|| panic!("MATCH_SCORE_MISSING fixture={fixture_id}"));
            assert!(result.match_time_ms > 0, "MATCH_DURATION_ZERO fixture={fixture_id}");
            assert!(!result.player_stats.is_empty(), "PLAYER_STATS_EMPTY fixture={fixture_id}");

            let mut fixture_shots = 0u32;
            let mut fixture_goals = 0u32;
            let mut fixture_shots_on_target = 0u32;
            let mut fixture_passes_into_box = 0u32;
            let mut fixture_xg = 0.0f32;
            for (player_id, stats) in result.player_stats.iter() {
                assert!(
                    home_ids.contains(player_id) || away_ids.contains(player_id),
                    "UNKNOWN_MATCH_STAT_PLAYER fixture={} player_id={}",
                    fixture_id, player_id
                );
                fixture_shots += u32::from(stats.shots_total);
                fixture_goals += u32::from(stats.goals);
                fixture_shots_on_target += u32::from(stats.shots_on_target);
                fixture_passes_into_box += u32::from(stats.passes_into_box);
                fixture_xg += stats.xg;
            }

            assert!(fixture_shots_on_target <= fixture_shots,
                "shots on target exceed total shots fixture={fixture_id}");
            assert!(fixture_shots > 0 || fixture_goals == 0,
                "invalid shot/goal relationship fixture={fixture_id}");
            total_player_records += result.player_stats.len();
            total_shots += fixture_shots;
            total_goals += fixture_goals;

            println!(
                "[FC_SIM_KLEAGUE_MATCH_PILOT] fixture={} home={} away={} score={}-{} duration_ms={} player_stat_records={} shots={} shots_on_target={} passes_into_box={} xg={:.3} goals={} selected_home={} selected_away={} result=PASS",
                fixture_id, home_name, away_name, score.home_team.get(), score.away_team.get(),
                result.match_time_ms, result.player_stats.len(), fixture_shots, fixture_shots_on_target,
                fixture_passes_into_box, fixture_xg, fixture_goals, home_ids.len(), away_ids.len()
            );
        }

        assert_eq!(fixtures.len(), 2);
        assert!(total_player_records > 0);
        println!(
            "[FC_SIM_KLEAGUE_MATCH_PILOT_SUMMARY] fixtures={} player_stat_records={} shots={} player_goals={} result=PASS",
            fixtures.len(), total_player_records, total_shots, total_goals
        );
    }
}


// Expanded competition sample: 7 K1 + 7 K2 fixtures, using the same
// production squad builder and Open Football match engine as live matches.
#[cfg(test)]
mod fc_sim_kleague_14_match_expansion {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn fourteen_kleague_fixtures_run_with_player_statistics() {
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("valid fixture date");
        let fixtures = [
            ("JEONBUK_MOTORS", "ULSAN_HD", "k1-jeonbuk-ulsan"),
            ("FC_SEOUL", "POHANG_STEELERS", "k1-seoul-pohang"),
            ("GANGWON_FC", "GWANGJU_FC", "k1-gangwon-gwangju"),
            ("DAEJEON_HANA", "INCHEON_UNITED", "k1-daejeon-incheon"),
            ("JEJU_SK", "FC_ANYANG", "k1-jeju-anyang"),
            ("BUCHEON_FC", "DAEGU_FC", "k1-bucheon-daegu"),
            ("SUWON_BLUEWINGS", "SUWON_FC", "k1-suwon-suwonfc"),
            ("SEONGNAM_FC", "BUSAN_IPARK", "k2-seongnam-busan"),
            ("GYEONGNAM_FC", "JEONNAM_DRAGONS", "k2-gyeongnam-jeonnam"),
            ("SEOUL_ELAND", "CHUNGNAM_ASAN", "k2-eland-asan"),
            ("GIMPO_FC", "ANSAN_GREENERS", "k2-gimpo-ansan"),
            ("CHUNGBUK_CHEONGJU", "CHEONAN_CITY", "k2-cheongju-cheonan"),
            ("HWASEONG_FC", "GIMHAE_FC2008", "k2-hwaseong-gimhae"),
            ("PAJU_FRONTIER", "YONGIN_FC", "k2-paju-yongin"),
        ];

        let mut total_player_records = 0usize;
        let mut total_shots = 0u32;
        let mut total_shots_on_target = 0u32;
        let mut total_goals = 0u32;
        let mut total_box_passes = 0u32;
        let mut total_xg = 0.0f32;
        let mut k1_fixtures = 0usize;
        let mut k2_fixtures = 0usize;

        for (index, (home_id, away_id, fixture_id)) in fixtures.iter().enumerate() {
            let home = build_kleague_squad(home_id, (index * 2 + 1) as u32, date)
                .unwrap_or_else(|error| panic!("HOME_SQUAD_FAILED club={home_id}: {error}"));
            let away = build_kleague_squad(away_id, (index * 2 + 2) as u32, date)
                .unwrap_or_else(|error| panic!("AWAY_SQUAD_FAILED club={away_id}: {error}"));

            let home_name = home.team_name.clone();
            let away_name = away.team_name.clone();
            let home_ids: HashSet<u32> = home.main_squad.iter()
                .chain(home.substitutes.iter()).map(|player| player.id).collect();
            let away_ids: HashSet<u32> = away.main_squad.iter()
                .chain(away.substitutes.iter()).map(|player| player.id).collect();
            assert_eq!(home_ids.len(), home.main_squad.len() + home.substitutes.len());
            assert_eq!(away_ids.len(), away.main_squad.len() + away.substitutes.len());
            assert!(home_ids.is_disjoint(&away_ids), "same player selected for both teams");

            let fixture = FixtureContext::new(fixture_id, date, CompetitionKind::Friendly, false);
            let mut config = MatchEngineConfig::for_fixture(&fixture, false);
            config.seed = Some(fixture.seed);
            // Isolate the existing Open Football shot-decision diagnostics per fixture.
            // This observes the engine's native decision path; it does not alter gameplay.
            helper_diag::HelperDiag::reset();
            time_band_diag::TimeBandDiag::reset();
            let result = FootballEngine::<840, 545>::play_with_config(home, away, config);

            let calls = helper_diag::CALLS.load(std::sync::atomic::Ordering::Relaxed);
            let hardgate = helper_diag::HOLD_HARDGATE.load(std::sync::atomic::Ordering::Relaxed);
            let far = helper_diag::HOLD_FAR.load(std::sync::atomic::Ordering::Relaxed);
            let no_clear = helper_diag::HOLD_NO_CLEAR.load(std::sync::atomic::Ordering::Relaxed);
            let reached_roll = helper_diag::REACHED_ROLL.load(std::sync::atomic::Ordering::Relaxed);
            let approved = helper_diag::ROLL_PASSED.load(std::sync::atomic::Ordering::Relaxed);
            let pass_deferral = helper_diag::PASS_DEFERRAL.load(std::sync::atomic::Ordering::Relaxed);
            let hold_after_roll = reached_roll.saturating_sub(approved + pass_deferral);
            let mean_roll_xg = if reached_roll > 0 {
                helper_diag::SUM_XG_X1000.load(std::sync::atomic::Ordering::Relaxed) as f64
                    / 1000.0 / reached_roll as f64
            } else { 0.0 };
            let mean_willingness = if reached_roll > 0 {
                helper_diag::SUM_WILLINGNESS_X1000.load(std::sync::atomic::Ordering::Relaxed) as f64
                    / 1000.0 / reached_roll as f64
            } else { 0.0 };
            let distance_diag = time_band_diag::TimeBandDiag::distance_snapshot();
            let reject_diag = time_band_diag::TimeBandDiag::reject_snapshot();
            let factor_diag = time_band_diag::TimeBandDiag::will_factor_snapshot();
            println!(
                "[FC_SIM_SHOT_DECISION_DIAG] fixture={} calls={} hardgate={} beyond_range={} no_clear={} reached_roll={} approved={} pass_deferral={} hold_after_roll={} mean_roll_xg={:.4} mean_willingness={:.4}",
                fixture_id, calls, hardgate, far, no_clear, reached_roll, approved,
                pass_deferral, hold_after_roll, mean_roll_xg, mean_willingness
            );
            println!(
                "[FC_SIM_SHOT_CALLSITE_DIAG] fixture={} callers={:?} outcomes_shoot_pass_hold={:?}",
                fixture_id,
                helper_diag::CALLER_LABELS,
                helper_diag::HelperDiag::caller_outcome_snapshot()
            );
            println!(
                "[FC_SIM_SHOT_CALLSITE_OPPORTUNITY_DIAG] fixture={} callers={:?} samples_opportunities_repeated_opportunities_max_per_opportunity={:?}",
                fixture_id,
                helper_diag::CALLER_LABELS,
                helper_diag::HelperDiag::opportunity_caller_snapshot()
            );
            println!(
                "[FC_SIM_SHOT_DISTANCE_DIAG] fixture={} shots={:?} xg_x1000={:?} rolls={:?} calls={:?} approved={:?} queued_lost={:?} on_target={:?} goals={:?} rejects_far_minxg_sixxg_noclear_pass={:?}",
                fixture_id, distance_diag[0], distance_diag[1], distance_diag[2],
                distance_diag[3], distance_diag[5], distance_diag[6], distance_diag[7],
                distance_diag[8], reject_diag
            );
            println!(
                "[FC_SIM_SHOT_FACTOR_DIAG] fixture={} appetite_by_distance_rolls={:?} factor_sums_x1e6={:?}",
                fixture_id, distance_diag[2], factor_diag
            );

            // Native Open Football source attribution: actual shot emitters,
            // position groups, long-range approval callers, and possession geography.
            let position_distance = time_band_diag::TimeBandDiag::pos_dist_snapshot();
            let emit_mid = time_band_diag::TimeBandDiag::emit_tag_snapshot();
            let emit_close = time_band_diag::TimeBandDiag::close_tag_snapshot();
            let emit_edge = time_band_diag::TimeBandDiag::edge_tag_snapshot();
            let approval_tags = time_band_diag::TimeBandDiag::tag_snapshot();
            let possession_by_distance: [u64; 6] = std::array::from_fn(|i| {
                time_band_diag::POSSESSION_TICKS_BY_DIST[i]
                    .load(std::sync::atomic::Ordering::Relaxed)
            });
            println!(
                "[FC_SIM_SHOT_POSITION_DIAG] fixture={} groups_gk_def_mid_fwd_by_distance={:?}",
                fixture_id, position_distance
            );
            println!(
                "[FC_SIM_SHOT_POSSESSION_DIAG] fixture={} owned_ticks_by_distance={:?}",
                fixture_id, possession_by_distance
            );
            println!(
                "[FC_SIM_SHOT_EMIT_TAG_DIAG] fixture={} tags={:?} mid_6_11m={:?} close_under_6m={:?} edge_11_16_5m={:?}",
                fixture_id, time_band_diag::ETAG_NAMES, emit_mid, emit_close, emit_edge
            );
            println!(
                "[FC_SIM_SHOT_APPROVAL_TAG_DIAG] fixture={} tags={:?} long_range_approval_by_caller={:?}",
                fixture_id, time_band_diag::TAG_NAMES, approval_tags
            );
            let opportunity_summary = helper_diag::HelperDiag::opportunity_summary();
            let opportunity_count = opportunity_summary[0];
            let opportunity_samples = opportunity_summary[4];
            let mean_samples_per_opportunity = if opportunity_count > 0 {
                opportunity_samples as f64 / opportunity_count as f64
            } else { 0.0 };
            println!(
                "[FC_SIM_SHOT_OPPORTUNITY_DIAG] fixture={} unique={} better_placed={} shoot_outcomes={} pass_outcomes={} samples={} mean_samples_per_opportunity={:.2}",
                fixture_id, opportunity_count, opportunity_summary[1], opportunity_summary[2],
                opportunity_summary[3], opportunity_samples, mean_samples_per_opportunity
            );
            for trace in helper_diag::HelperDiag::opportunity_trace().into_iter().take(8) {
                println!("[FC_SIM_SHOT_OPPORTUNITY_TRACE] fixture={} {}", fixture_id, trace);
            }
            let score = result.score.as_ref()
                .unwrap_or_else(|| panic!("MATCH_SCORE_MISSING fixture={fixture_id}"));
            assert!(result.match_time_ms > 0, "MATCH_DURATION_ZERO fixture={fixture_id}");
            assert!(!result.player_stats.is_empty(), "PLAYER_STATS_EMPTY fixture={fixture_id}");

            let mut shots = 0u32;
            let mut shots_on_target = 0u32;
            let mut goals = 0u32;
            let mut box_passes = 0u32;
            let mut xg = 0.0f32;
            for (player_id, stats) in result.player_stats.iter() {
                assert!(home_ids.contains(player_id) || away_ids.contains(player_id),
                    "UNKNOWN_MATCH_STAT_PLAYER fixture={} player_id={}", fixture_id, player_id);
                shots += u32::from(stats.shots_total);
                shots_on_target += u32::from(stats.shots_on_target);
                goals += u32::from(stats.goals);
                box_passes += u32::from(stats.passes_into_box);
                xg += stats.xg;
            }
            assert!(shots_on_target <= shots,
                "SHOTS_ON_TARGET_EXCEED_TOTAL fixture={fixture_id}");
            assert!(shots > 0 || goals == 0,
                "GOAL_WITHOUT_SHOT fixture={fixture_id}");

            if fixture_id.starts_with("k1-") { k1_fixtures += 1; }
            if fixture_id.starts_with("k2-") { k2_fixtures += 1; }
            total_player_records += result.player_stats.len();
            total_shots += shots;
            total_shots_on_target += shots_on_target;
            total_goals += goals;
            total_box_passes += box_passes;
            total_xg += xg;

            println!(
                "[FC_SIM_KLEAGUE_14_MATCH] fixture={} home={} away={} score={}-{} duration_ms={} player_stat_records={} shots={} shots_on_target={} passes_into_box={} xg={:.3} goals={} selected_home={} selected_away={} result=PASS",
                fixture_id, home_name, away_name, score.home_team.get(), score.away_team.get(),
                result.match_time_ms, result.player_stats.len(), shots, shots_on_target,
                box_passes, xg, goals, home_ids.len(), away_ids.len()
            );
        }

        assert_eq!(fixtures.len(), 14);
        assert_eq!(k1_fixtures, 7);
        assert_eq!(k2_fixtures, 7);
        assert!(total_player_records > 0);
        println!(
            "[FC_SIM_KLEAGUE_14_MATCH_SUMMARY] fixtures={} k1={} k2={} player_stat_records={} shots={} shots_on_target={} passes_into_box={} xg={:.3} goals={} result=PASS",
            fixtures.len(), k1_fixtures, k2_fixtures, total_player_records,
            total_shots, total_shots_on_target, total_box_passes, total_xg, total_goals
        );
    }
}


// Full K League regular-season validation: 14 clubs per division, double
// round-robin (home/away) = 182 fixtures per division, 364 total.
// Uses the production runtime DB, squad builder, and upstream Open Football engine.
#[cfg(test)]
mod fc_sim_full_kleague_round_robin {
    use super::*;
    use chrono::Duration;
    use open_football_core::r#match::MatchStatisticType;
    use std::collections::HashSet;

    const K1: [&str; 14] = [
        "JEONBUK_MOTORS", "ULSAN_HD", "FC_SEOUL", "POHANG_STEELERS",
        "GANGWON_FC", "GWANGJU_FC", "DAEJEON_HANA", "INCHEON_UNITED",
        "JEJU_SK", "FC_ANYANG", "BUCHEON_FC", "DAEGU_FC",
        "SUWON_BLUEWINGS", "SUWON_FC",
    ];
    const K2: [&str; 14] = [
        "SEONGNAM_FC", "BUSAN_IPARK", "GYEONGNAM_FC", "JEONNAM_DRAGONS",
        "SEOUL_ELAND", "CHUNGNAM_ASAN", "GIMPO_FC", "ANSAN_GREENERS",
        "CHUNGBUK_CHEONGJU", "CHEONAN_CITY", "HWASEONG_FC", "GIMHAE_FC2008",
        "PAJU_FRONTIER", "YONGIN_FC",
    ];

    #[test]
    fn full_kleague_double_round_robin_364_matches() {
        let start = NaiveDate::from_ymd_opt(2027, 3, 1).expect("valid season date");
        let expected_half_duration_ms = if cfg!(debug_assertions) { 300_000_u64 } else { 2_700_000_u64 };
        println!(
            "[FC_SIM_KLEAGUE_SIMULATION_CONFIG] build_profile={} half_duration_ms={} regulation_duration_ms={}",
            if cfg!(debug_assertions) { "debug" } else { "release" },
            expected_half_duration_ms,
            expected_half_duration_ms * 2
        );
        let mut fixture_index = 0usize;
        let mut total_shots = 0u64;
        let mut total_sot = 0u64;
        let mut total_goals = 0u64;
        let mut total_own_goals = 0u64;
        let mut total_score_goals = 0u64;
        let mut goal_audit_mismatches = 0u64;
        let mut total_xg = 0.0f64;
        let mut total_player_stat_records = 0u64;
        let mut league_fixtures = [0usize; 2];

        for (league_index, clubs) in [(&K1[..], "K1"), (&K2[..], "K2")].iter().enumerate() {
            let (club_ids, league_name) = *clubs;
            assert_eq!(club_ids.len(), 14);
            for home_index in 0..club_ids.len() {
                for away_index in (home_index + 1)..club_ids.len() {
                    for reverse in [false, true] {
                        let (home_id, away_id) = if reverse {
                            (club_ids[away_index], club_ids[home_index])
                        } else {
                            (club_ids[home_index], club_ids[away_index])
                        };
                        let date = start + Duration::days(fixture_index as i64);
                        let fixture_id = format!("{}-RR-{:03}-{}-{}", league_name, fixture_index + 1, home_id, away_id);
                        let home = build_kleague_squad(home_id, (fixture_index * 2 + 1) as u32, date)
                            .unwrap_or_else(|e| panic!("HOME_SQUAD_FAILED {fixture_id}: {e}"));
                        let away = build_kleague_squad(away_id, (fixture_index * 2 + 2) as u32, date)
                            .unwrap_or_else(|e| panic!("AWAY_SQUAD_FAILED {fixture_id}: {e}"));

                        let home_name = home.team_name.clone();
                        let away_name = away.team_name.clone();
                        let home_ids: HashSet<u32> = home.main_squad.iter().chain(home.substitutes.iter()).map(|p| p.id).collect();
                        let away_ids: HashSet<u32> = away.main_squad.iter().chain(away.substitutes.iter()).map(|p| p.id).collect();
                        assert_eq!(home_ids.len(), home.main_squad.len() + home.substitutes.len(), "DUPLICATE_HOME_PLAYER {fixture_id}");
                        assert_eq!(away_ids.len(), away.main_squad.len() + away.substitutes.len(), "DUPLICATE_AWAY_PLAYER {fixture_id}");
                        assert!(home_ids.is_disjoint(&away_ids), "PLAYER_IN_BOTH_TEAMS {fixture_id}");

                        let fixture = FixtureContext::new(&fixture_id, date, CompetitionKind::League, false);
                        let mut config = MatchEngineConfig::for_fixture(&fixture, false);
                        config.seed = Some(fixture.seed);
                        let result = FootballEngine::<840, 545>::play_with_config(home, away, config);
                        let score = result.score.as_ref().unwrap_or_else(|| panic!("MATCH_SCORE_MISSING {fixture_id}"));
                        assert!(result.match_time_ms > 0, "MATCH_DURATION_ZERO {fixture_id}");
                        if !cfg!(debug_assertions) {
                            assert!(
                                result.match_time_ms >= 5_400_000,
                                "MATCH_SHORTER_THAN_90_MINUTES fixture={} duration_ms={}",
                                fixture_id, result.match_time_ms
                            );
                        }
                        assert!(!result.player_stats.is_empty(), "PLAYER_STATS_EMPTY {fixture_id}");

                        let mut shots = 0u64;
                        let mut sot = 0u64;
                        let mut goals = 0u64;
                        let mut home_regular_goals = 0u64;
                        let mut away_regular_goals = 0u64;
                        let mut home_own_goals = 0u64;
                        let mut away_own_goals = 0u64;
                        let mut xg = 0.0f64;
                        for (player_id, stats) in result.player_stats.iter() {
                            assert!(home_ids.contains(player_id) || away_ids.contains(player_id),
                                "UNKNOWN_STAT_PLAYER {fixture_id} player={player_id}");
                            shots += u64::from(stats.shots_total);
                            sot += u64::from(stats.shots_on_target);
                            goals += u64::from(stats.goals);
                            if home_ids.contains(player_id) {
                                home_regular_goals += u64::from(stats.goals);
                                home_own_goals += u64::from(stats.own_goals);
                            } else {
                                away_regular_goals += u64::from(stats.goals);
                                away_own_goals += u64::from(stats.own_goals);
                            }
                            xg += f64::from(stats.xg);
                        }
                        assert!(sot <= shots, "SOT_EXCEEDS_SHOTS {fixture_id}");
                        assert!(shots > 0 || goals == 0, "GOAL_WITHOUT_SHOT {fixture_id}");

                        // A player's own goal is credited to the opposing team.
                        // Compare the score against both regular and own-goal stat lines.
                        let stats_home_score = home_regular_goals + away_own_goals;
                        let stats_away_score = away_regular_goals + home_own_goals;
                        let score_home = u64::from(score.home_team.get());
                        let score_away = u64::from(score.away_team.get());
                        let goal_audit_ok = stats_home_score == score_home && stats_away_score == score_away;

                        if !goal_audit_ok || home_own_goals + away_own_goals > 0 {
                            println!(
                                "[FC_SIM_KLEAGUE_GOAL_AUDIT] fixture={} home={} away={} score={}-{} home_regular={} away_regular={} home_own={} away_own={} reconstructed_score={}-{} status={}",
                                fixture_id, home_name, away_name, score_home, score_away,
                                home_regular_goals, away_regular_goals, home_own_goals, away_own_goals,
                                stats_home_score, stats_away_score,
                                if goal_audit_ok { "PASS" } else { "MISMATCH" }
                            );
                            for goal in score.detail().iter().filter(|g| g.stat_type == MatchStatisticType::Goal) {
                                let scorer_side = if home_ids.contains(&goal.player_id) {
                                    "HOME"
                                } else if away_ids.contains(&goal.player_id) {
                                    "AWAY"
                                } else {
                                    "UNKNOWN"
                                };
                                println!(
                                    "[FC_SIM_KLEAGUE_GOAL_EVENT] fixture={} time={} player_id={} scorer_side={} own_goal={} origin={:?}",
                                    fixture_id, goal.time, goal.player_id, scorer_side, goal.is_auto_goal, goal.origin
                                );
                            }
                        }

                        total_shots += shots;
                        total_sot += sot;
                        let fixture_own_goals = home_own_goals + away_own_goals;
                        total_goals += goals + fixture_own_goals;
                        total_own_goals += fixture_own_goals;
                        total_score_goals += score_home + score_away;
                        if !goal_audit_ok {
                            goal_audit_mismatches += 1;
                        }
                        total_xg += xg;
                        total_player_stat_records += result.player_stats.len() as u64;
                        league_fixtures[league_index] += 1;
                        println!(
                            "[FC_SIM_KLEAGUE_FULL_FIXTURE] index={} league={} fixture={} home={} away={} score={}-{} duration_ms={} stat_players={} shots={} sot={} xg={:.3} goals={} own_goals={} score_audit={} status=PASS",
                            fixture_index + 1, league_name, fixture_id, home_name, away_name,
                            score.home_team.get(), score.away_team.get(), result.match_time_ms,
                            result.player_stats.len(), shots, sot, xg, goals,
                            home_own_goals + away_own_goals,
                            if goal_audit_ok { "PASS" } else { "GOAL_MISMATCH" }
                        );
                        fixture_index += 1;
                    }
                }
            }
        }

        assert_eq!(fixture_index, 364, "FULL_SEASON_FIXTURE_COUNT");
        assert_eq!(league_fixtures, [182, 182], "DIVISION_FIXTURE_COUNT");
        println!(
            "[FC_SIM_KLEAGUE_FULL_SEASON_SUMMARY] fixtures={} k1={} k2={} player_stat_records={} shots={} shots_on_target={} goals={} own_goals={} score_goals={} goal_audit_mismatches={} xg={:.3} result={}",
            fixture_index, league_fixtures[0], league_fixtures[1],
            total_player_stat_records, total_shots, total_sot, total_goals, total_own_goals,
            total_score_goals, goal_audit_mismatches, total_xg,
            if goal_audit_mismatches == 0 { "PASS" } else { "GOAL_MISMATCH" }
        );
        assert_eq!(goal_audit_mismatches, 0, "FULL_SEASON_GOAL_SCORE_RECONCILIATION");
    }
}


// Explicit CI-only experiment: each seeded live session uses 0.820 for the
// first half, performs the real engine halftime transition, then updates the
// live balance to 0.900 before the second-half kickoff. This is intentionally
// ignored by normal cargo test runs; the dedicated Actions workflow opts in.
#[cfg(test)]
mod fc_sim_halftime_balance_ab {
    use super::*;
    use std::collections::HashSet;
    use std::sync::atomic::Ordering::Relaxed;

    const MATCHES: usize = 100;
    const TICK_BUDGET: usize = 100;
    const HOME: &str = "SUWON_BLUEWINGS";
    const AWAY: &str = "FC_SEOUL";
    const BASE_SEED: u64 = 7_045_471_627_906_345_742;

    fn balance(shot_bar_base: f32) -> LiveMatchBalance {
        LiveMatchBalance {
            shot_bar_base,
            shot_settle_ms: 900_000,
            box_approach: 0.480,
            box_strike: 0.650,
            evasion_offset: 64.0,
            evasion_edge: 0.850,
            marking_read_span: 24.0,
        }
    }

    #[derive(Default)]
    struct HalfStats {
        decisions: u64,
        reached_roll: u64,
        approved: u64,
        pass_deferral: u64,
        hold_after_roll: u64,
        shots: u64,
        on_target: u64,
        shot_goals: u64,
        diagnostic_lines: Vec<String>,
    }

    fn capture_half_stats(phase: &str) -> HalfStats {
        let distance = time_band_diag::TimeBandDiag::distance_snapshot();
        let calls = helper_diag::CALLS.load(Relaxed);
        let hardgate = helper_diag::HOLD_HARDGATE.load(Relaxed);
        let beyond_range = helper_diag::HOLD_FAR.load(Relaxed);
        let no_clear = helper_diag::HOLD_NO_CLEAR.load(Relaxed);
        let reached_roll = helper_diag::REACHED_ROLL.load(Relaxed);
        let approved = helper_diag::ROLL_PASSED.load(Relaxed);
        let pass_deferral = helper_diag::PASS_DEFERRAL.load(Relaxed);
        let hold_after_roll = reached_roll.saturating_sub(approved.saturating_add(pass_deferral));
        let pre_roll_unclassified = calls.saturating_sub(
            hardgate.saturating_add(beyond_range).saturating_add(no_clear).saturating_add(reached_roll)
        );
        let mut stats = HalfStats {
            decisions: calls,
            reached_roll,
            approved,
            pass_deferral,
            hold_after_roll,
            ..HalfStats::default()
        };
        for band in 0..time_band_diag::BANDS {
            stats.shots += distance[0][band];
            stats.on_target += distance[7][band];
            stats.shot_goals += distance[8][band];
        }

        stats.diagnostic_lines.push(format!(
            "[FC_SIM_SHOT_HOLD_REASONS] phase={} calls={} hardgate={} beyond_range={} no_clear_lane_or_angle={} pre_roll_unclassified={} reached_roll={} roll_approved={} pass_deferral={} hold_after_roll={} blind_angle={} blind_pressure={} blind_other={} final_hold={} team_gate={} player_gate={} hold_far={} no_lane={} no_angle={}",
            phase, calls, hardgate, beyond_range, no_clear, pre_roll_unclassified,
            reached_roll, approved, pass_deferral, hold_after_roll,
            helper_diag::HOLD_BLIND_ANGLE.load(Relaxed),
            helper_diag::HOLD_BLIND_PRESSURE.load(Relaxed),
            helper_diag::HOLD_BLIND_OTHER.load(Relaxed),
            helper_diag::FINAL_HOLD.load(Relaxed),
            helper_diag::HOLD_TEAM_GATE.load(Relaxed),
            helper_diag::HOLD_PLAYER_GATE.load(Relaxed),
            helper_diag::HOLD_FAR.load(Relaxed),
            helper_diag::HOLD_NO_LANE.load(Relaxed),
            helper_diag::HOLD_NO_ANGLE.load(Relaxed)
        ));

        for row in helper_diag::HelperDiag::opportunity_band_summary() {
            stats.diagnostic_lines.push(format!(
                "[FC_SIM_SHOT_OPPORTUNITY_BAND] phase={} {}", phase, row
            ));
        }

        let (factor_sums, samples) = helper_diag::HelperDiag::factor_snapshot();
        const BANDS: [&str; 6] = ["under_48", "48_88", "88_132", "132_176", "176_240", "240_plus"];
        for (band, band_name) in BANDS.iter().enumerate() {
            let mean = |factor: usize| {
                if samples[band] > 0 {
                    factor_sums[factor][band] as f64 / 1_000_000.0 / samples[band] as f64
                } else { 0.0 }
            };
            stats.diagnostic_lines.push(format!(
                "[FC_SIM_SHOT_DISTANCE_BAND] phase={} band={} samples={} mean_appetite={:.6} mean_threshold={:.6} mean_discernment={:.6}",
                phase, band_name, samples[band], mean(7), mean(8), mean(9)
            ));
        }

        for trace in helper_diag::HelperDiag::hold_trace_snapshot().into_iter().take(3) {
            stats.diagnostic_lines.push(format!(
                "[FC_SIM_SHOT_HOLD_TRACE] phase={} {}", phase, trace
            ));
        }
        stats
    }

    fn advance_to_halftime(
        session: &mut LiveMatchSession<840, 545>,
        first_half_balance: LiveMatchBalance,
        fixture_id: &str,
    ) {
        for _ in 0..10_000 {
            if session.snapshot().half_time_waiting {
                return;
            }
            let _guard = LiveMatchBalanceGuard::activate(first_half_balance);
            let finished = session.advance(TICK_BUDGET);
            assert!(!finished, "MATCH_FINISHED_BEFORE_HALFTIME fixture={fixture_id}");
        }
        panic!("HALFTIME_NOT_REACHED fixture={fixture_id}");
    }

    fn advance_to_fulltime(
        session: &mut LiveMatchSession<840, 545>,
        second_half_balance: LiveMatchBalance,
        fixture_id: &str,
    ) {
        for _ in 0..10_000 {
            if session.snapshot().is_finished {
                return;
            }
            let _guard = LiveMatchBalanceGuard::activate(second_half_balance);
            if session.advance(TICK_BUDGET) {
                return;
            }
        }
        panic!("FULLTIME_NOT_REACHED fixture={fixture_id}");
    }

    #[test]
    #[ignore = "Runs 100 full seeded live matches with a real halftime balance update; invoked only by the dedicated GitHub Actions workflow."]
    fn run_100_live_matches_first_half_0820_second_half_0900() {
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("valid test date");
        let first_balance = balance(0.820);
        let second_balance = balance(0.900);
        let previous_events_mode = MatchRuntime::events_mode();
        MatchRuntime::set_events_mode(false);

        let mut total_first = HalfStats::default();
        let mut total_second = HalfStats::default();
        let mut total_first_half_goals = 0u64;
        let mut total_second_half_goals = 0u64;
        let mut total_home_goals = 0u64;
        let mut total_away_goals = 0u64;

        for index in 0..MATCHES {
            let seed = BASE_SEED + index as u64;
            let fixture_id = format!("FC_SIM_BALANCE_AB_{:03}", index + 1);
            let home = build_kleague_squad(HOME, 1, date)
                .unwrap_or_else(|error| panic!("HOME_SQUAD_BUILD_FAILED fixture={fixture_id}: {error}"));
            let away = build_kleague_squad(AWAY, 2, date)
                .unwrap_or_else(|error| panic!("AWAY_SQUAD_BUILD_FAILED fixture={fixture_id}: {error}"));
            let fixture = FixtureContext::new(&fixture_id, date, CompetitionKind::League, false);
            let mut config = MatchEngineConfig::for_fixture(&fixture, false);
            config.seed = Some(seed);
            config.match_recordings = false;

            helper_diag::HelperDiag::reset();
            time_band_diag::TimeBandDiag::reset();
            let mut session = {
                let _guard = LiveMatchBalanceGuard::activate(first_balance);
                LiveMatchSession::<840, 545>::new(home, away, config)
            };
            {
                let _guard = LiveMatchBalanceGuard::activate(first_balance);
                assert!((ShotBarPopulation::fc_sim_live_shot_bar_base() - 0.820).abs() < 0.0001,
                    "FIRST_HALF_ENGINE_READBACK_FAILED fixture={fixture_id}");
            }

            advance_to_halftime(&mut session, first_balance, &fixture_id);
            let halftime = session.snapshot();
            assert!(halftime.half_time_waiting, "HALFTIME_WAIT_FLAG_MISSING fixture={fixture_id}");
            assert!(session.advance_half_time_movement(0),
                "HALFTIME_RELOCATION_FAILED fixture={fixture_id}");
            assert!(session.start_second_half(),
                "SECOND_HALF_START_FAILED fixture={fixture_id}");

            let first_stats = capture_half_stats("FIRST_HALF");
            helper_diag::HelperDiag::reset();
            time_band_diag::TimeBandDiag::reset();

            {
                let _guard = LiveMatchBalanceGuard::activate(second_balance);
                assert!((ShotBarPopulation::fc_sim_live_shot_bar_base() - 0.900).abs() < 0.0001,
                    "SECOND_HALF_ENGINE_READBACK_FAILED fixture={fixture_id}");
            }
            advance_to_fulltime(&mut session, second_balance, &fixture_id);
            let fulltime = session.snapshot();
            assert!(fulltime.is_finished, "FULLTIME_FLAG_MISSING fixture={fixture_id}");
            let second_stats = capture_half_stats("SECOND_HALF");

            total_first.decisions += first_stats.decisions;
            total_first.reached_roll += first_stats.reached_roll;
            total_first.approved += first_stats.approved;
            total_first.pass_deferral += first_stats.pass_deferral;
            total_first.hold_after_roll += first_stats.hold_after_roll;
            total_first.shots += first_stats.shots;
            total_first.on_target += first_stats.on_target;
            total_first.shot_goals += first_stats.shot_goals;

            total_second.decisions += second_stats.decisions;
            total_second.reached_roll += second_stats.reached_roll;
            total_second.approved += second_stats.approved;
            total_second.pass_deferral += second_stats.pass_deferral;
            total_second.hold_after_roll += second_stats.hold_after_roll;
            total_second.shots += second_stats.shots;
            total_second.on_target += second_stats.on_target;
            total_second.shot_goals += second_stats.shot_goals;

            let first_goals = u64::from(halftime.home_score) + u64::from(halftime.away_score);
            let full_goals = u64::from(fulltime.home_score) + u64::from(fulltime.away_score);
            let second_goals = full_goals.saturating_sub(first_goals);
            total_first_half_goals += first_goals;
            total_second_half_goals += second_goals;
            total_home_goals += u64::from(fulltime.home_score);
            total_away_goals += u64::from(fulltime.away_score);

            let result = session.into_result();
            assert!(result.match_time_ms > 0, "MATCH_DURATION_ZERO fixture={fixture_id}");
            assert!(!result.player_stats.is_empty(), "PLAYER_STATS_EMPTY fixture={fixture_id}");

            println!(
                "[FC_SIM_HALFTIME_BALANCE_AB_MATCH] index={} seed={} fixture={} first_bar=0.820 second_bar=0.900 halftime_score={}-{} fulltime_score={}-{} first_shots={} first_sot={} first_shot_goals={} first_decisions={} first_rolls={} first_approved={} first_hold={} second_shots={} second_sot={} second_shot_goals={} second_decisions={} second_rolls={} second_approved={} second_hold={} duration_ms={} status=PASS",
                index + 1, seed, fixture_id,
                halftime.home_score, halftime.away_score,
                fulltime.home_score, fulltime.away_score,
                first_stats.shots, first_stats.on_target, first_stats.shot_goals,
                first_stats.decisions, first_stats.reached_roll, first_stats.approved,
                first_stats.hold_after_roll,
                second_stats.shots, second_stats.on_target, second_stats.shot_goals,
                second_stats.decisions, second_stats.reached_roll, second_stats.approved,
                second_stats.hold_after_roll, result.match_time_ms
            );
        }

        MatchRuntime::set_events_mode(previous_events_mode);
        println!(
            "[FC_SIM_HALFTIME_BALANCE_AB_SUMMARY] matches={} home={} away={} first_bar=0.820 second_bar=0.900 first_shots={} first_sot={} first_shot_goals={} first_decisions={} first_rolls={} first_approved={} first_hold={} first_half_goals={} second_shots={} second_sot={} second_shot_goals={} second_decisions={} second_rolls={} second_approved={} second_hold={} second_half_goals={} fulltime_home_goals={} fulltime_away_goals={} result=PASS",
            MATCHES, HOME, AWAY,
            total_first.shots, total_first.on_target, total_first.shot_goals,
            total_first.decisions, total_first.reached_roll, total_first.approved,
            total_first.hold_after_roll, total_first_half_goals,
            total_second.shots, total_second.on_target, total_second.shot_goals,
            total_second.decisions, total_second.reached_roll, total_second.approved,
            total_second.hold_after_roll, total_second_half_goals,
            total_home_goals, total_away_goals
        );
    }

    struct PairedOutcome {
        first: HalfStats,
        second: HalfStats,
        first_half_goals: u64,
        second_half_goals: u64,
        home_goals: u64,
        away_goals: u64,
        player_shot_lines: Vec<String>,
    }

    fn run_paired_fixture(
        seed: u64,
        first_balance: LiveMatchBalance,
        second_balance: LiveMatchBalance,
        fixture_id: &str,
    ) -> PairedOutcome {
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("valid test date");
        let home = build_kleague_squad(HOME, 1, date)
            .unwrap_or_else(|error| panic!("HOME_SQUAD_BUILD_FAILED fixture={fixture_id}: {error}"));
        let away = build_kleague_squad(AWAY, 2, date)
            .unwrap_or_else(|error| panic!("AWAY_SQUAD_BUILD_FAILED fixture={fixture_id}: {error}"));
        let home_ids: HashSet<u32> = home.main_squad.iter()
            .chain(home.substitutes.iter()).map(|player| player.id).collect();
        let away_ids: HashSet<u32> = away.main_squad.iter()
            .chain(away.substitutes.iter()).map(|player| player.id).collect();
        assert!(home_ids.is_disjoint(&away_ids), "PLAYER_IN_BOTH_TEAMS fixture={fixture_id}");
        let fixture = FixtureContext::new(fixture_id, date, CompetitionKind::League, false);
        let mut config = MatchEngineConfig::for_fixture(&fixture, false);
        config.seed = Some(seed);
        config.match_recordings = false;

        helper_diag::HelperDiag::reset();
        time_band_diag::TimeBandDiag::reset();
        let mut session = {
            let _guard = LiveMatchBalanceGuard::activate(first_balance);
            LiveMatchSession::<840, 545>::new(home, away, config)
        };
        {
            let _guard = LiveMatchBalanceGuard::activate(first_balance);
            assert!(
                (ShotBarPopulation::fc_sim_live_shot_bar_base() - first_balance.shot_bar_base).abs() < 0.0001,
                "FIRST_HALF_ENGINE_READBACK_FAILED fixture={fixture_id}"
            );
        }

        advance_to_halftime(&mut session, first_balance, fixture_id);
        let halftime = session.snapshot();
        assert!(halftime.half_time_waiting, "HALFTIME_WAIT_FLAG_MISSING fixture={fixture_id}");
        assert!(session.advance_half_time_movement(0), "HALFTIME_RELOCATION_FAILED fixture={fixture_id}");
        assert!(session.start_second_half(), "SECOND_HALF_START_FAILED fixture={fixture_id}");

        let first = capture_half_stats("FIRST_HALF");
        helper_diag::HelperDiag::reset();
        time_band_diag::TimeBandDiag::reset();

        {
            let _guard = LiveMatchBalanceGuard::activate(second_balance);
            assert!(
                (ShotBarPopulation::fc_sim_live_shot_bar_base() - second_balance.shot_bar_base).abs() < 0.0001,
                "SECOND_HALF_ENGINE_READBACK_FAILED fixture={fixture_id}"
            );
        }
        advance_to_fulltime(&mut session, second_balance, fixture_id);
        let fulltime = session.snapshot();
        assert!(fulltime.is_finished, "FULLTIME_FLAG_MISSING fixture={fixture_id}");
        let second = capture_half_stats("SECOND_HALF");

        let first_half_goals = u64::from(halftime.home_score) + u64::from(halftime.away_score);
        let fulltime_goals = u64::from(fulltime.home_score) + u64::from(fulltime.away_score);
        let result = session.into_result();
        assert!(result.match_time_ms > 0, "MATCH_DURATION_ZERO fixture={fixture_id}");
        assert!(!result.player_stats.is_empty(), "PLAYER_STATS_EMPTY fixture={fixture_id}");
        let mut player_shot_lines = Vec::new();
        let mut home_shots = 0u64;
        let mut home_sot = 0u64;
        let mut home_goals = 0u64;
        let mut home_xg = 0.0f64;
        let mut away_shots = 0u64;
        let mut away_sot = 0u64;
        let mut away_goals = 0u64;
        let mut away_xg = 0.0f64;
        for (player_id, stats) in result.player_stats.iter() {
            let side = if home_ids.contains(player_id) {
                home_shots += stats.shots_total as u64;
                home_sot += stats.shots_on_target as u64;
                home_goals += stats.goals as u64;
                home_xg += stats.xg as f64;
                "HOME"
            } else if away_ids.contains(player_id) {
                away_shots += stats.shots_total as u64;
                away_sot += stats.shots_on_target as u64;
                away_goals += stats.goals as u64;
                away_xg += stats.xg as f64;
                "AWAY"
            } else {
                panic!("UNKNOWN_MATCH_STAT_PLAYER fixture={} player_id={}", fixture_id, player_id);
            };
            player_shot_lines.push(format!(
                "[FC_SIM_PLAYER_SHOT] fixture={} player_id={} side={} shots={} on_target={} goals={} xg={:.3}",
                fixture_id, player_id, side, stats.shots_total, stats.shots_on_target,
                stats.goals, stats.xg
            ));
        }
        // PlayerStats is the authoritative match-result source. The time-band
        // counters are a separate decision-path diagnostic and can diverge
        // (for example, shots recorded through paths not covered by that
        // diagnostic). Keep both values and report the delta instead of
        // aborting the entire 20-match balance experiment on instrumentation.
        let player_total_shots = home_shots + away_shots;
        let player_total_sot = home_sot + away_sot;
        let player_total_goals = home_goals + away_goals;
        let diagnostic_total_shots = first.shots + second.shots;
        let diagnostic_total_sot = first.on_target + second.on_target;
        player_shot_lines.push(format!(
            "[FC_SIM_SHOT_TEAM_TOTAL] fixture={} side=HOME players={} shots={} on_target={} goals={} xg={:.3}",
            fixture_id, home_ids.len(), home_shots, home_sot, home_goals, home_xg
        ));
        player_shot_lines.push(format!(
            "[FC_SIM_SHOT_TEAM_TOTAL] fixture={} side=AWAY players={} shots={} on_target={} goals={} xg={:.3}",
            fixture_id, away_ids.len(), away_shots, away_sot, away_goals, away_xg
        ));
        player_shot_lines.push(format!(
            "[FC_SIM_SHOT_RECONCILIATION] fixture={} player_shots={} diagnostic_shots={} shots_delta={} player_sot={} diagnostic_sot={} sot_delta={} player_goals={} first_diag_shots={} second_diag_shots={} first_diag_sot={} second_diag_sot={}",
            fixture_id,
            player_total_shots, diagnostic_total_shots,
            player_total_shots as i64 - diagnostic_total_shots as i64,
            player_total_sot, diagnostic_total_sot,
            player_total_sot as i64 - diagnostic_total_sot as i64,
            player_total_goals, first.shots, second.shots, first.on_target, second.on_target
        ));

        PairedOutcome {
            first,
            second,
            first_half_goals,
            second_half_goals: fulltime_goals.saturating_sub(first_half_goals),
            home_goals: u64::from(fulltime.home_score),
            away_goals: u64::from(fulltime.away_score),
            player_shot_lines,
        }
    }

    #[test]
    #[ignore = "Runs 100 paired same-seed live matches: 0.820->0.820 control versus 0.820->0.900 experiment."]
    fn run_100_paired_live_matches_control_0820_vs_experiment_0900() {
        let first_balance = balance(0.820);
        let control_second = balance(0.820);
        let experiment_second = balance(0.900);
        let previous_events_mode = MatchRuntime::events_mode();
        MatchRuntime::set_events_mode(false);

        let mut control = HalfStats::default();
        let mut experiment = HalfStats::default();
        let mut control_second_goals = 0u64;
        let mut experiment_second_goals = 0u64;
        let mut control_first_goals = 0u64;
        let mut experiment_first_goals = 0u64;
        let mut control_home_goals = 0u64;
        let mut control_away_goals = 0u64;
        let mut experiment_home_goals = 0u64;
        let mut experiment_away_goals = 0u64;

        for index in 0..MATCHES {
            let seed = BASE_SEED + index as u64;
            let fixture_id = format!("FC_SIM_BALANCE_PAIRED_{:03}", index + 1);
            let baseline = run_paired_fixture(seed, first_balance, control_second, &fixture_id);
            let changed = run_paired_fixture(seed, first_balance, experiment_second, &fixture_id);

            assert_eq!(baseline.first.decisions, changed.first.decisions, "PAIRED_FIRST_HALF_DECISIONS_MISMATCH fixture={fixture_id}");
            assert_eq!(baseline.first.reached_roll, changed.first.reached_roll, "PAIRED_FIRST_HALF_ROLLS_MISMATCH fixture={fixture_id}");
            assert_eq!(baseline.first.approved, changed.first.approved, "PAIRED_FIRST_HALF_APPROVED_MISMATCH fixture={fixture_id}");
            assert_eq!(baseline.first.hold_after_roll, changed.first.hold_after_roll, "PAIRED_FIRST_HALF_HOLD_MISMATCH fixture={fixture_id}");
            assert_eq!(baseline.first.shots, changed.first.shots, "PAIRED_FIRST_HALF_SHOTS_MISMATCH fixture={fixture_id}");
            assert_eq!(baseline.first.on_target, changed.first.on_target, "PAIRED_FIRST_HALF_SOT_MISMATCH fixture={fixture_id}");
            assert_eq!(baseline.first_half_goals, changed.first_half_goals, "PAIRED_FIRST_HALF_SCORE_MISMATCH fixture={fixture_id}");

            control.decisions += baseline.second.decisions;
            control.reached_roll += baseline.second.reached_roll;
            control.approved += baseline.second.approved;
            control.pass_deferral += baseline.second.pass_deferral;
            control.hold_after_roll += baseline.second.hold_after_roll;
            control.shots += baseline.second.shots;
            control.on_target += baseline.second.on_target;
            control.shot_goals += baseline.second.shot_goals;

            experiment.decisions += changed.second.decisions;
            experiment.reached_roll += changed.second.reached_roll;
            experiment.approved += changed.second.approved;
            experiment.pass_deferral += changed.second.pass_deferral;
            experiment.hold_after_roll += changed.second.hold_after_roll;
            experiment.shots += changed.second.shots;
            experiment.on_target += changed.second.on_target;
            experiment.shot_goals += changed.second.shot_goals;

            control_first_goals += baseline.first_half_goals;
            experiment_first_goals += changed.first_half_goals;
            control_second_goals += baseline.second_half_goals;
            experiment_second_goals += changed.second_half_goals;
            control_home_goals += baseline.home_goals;
            control_away_goals += baseline.away_goals;
            experiment_home_goals += changed.home_goals;
            experiment_away_goals += changed.away_goals;

            println!(
                "[FC_SIM_HALFTIME_BALANCE_PAIRED_MATCH] index={} seed={} control_second_bar=0.820 experiment_second_bar=0.900 control_second_shots={} experiment_second_shots={} control_second_sot={} experiment_second_sot={} control_second_goals={} experiment_second_goals={} control_second_hold={} experiment_second_hold={} status=PASS",
                index + 1, seed,
                baseline.second.shots, changed.second.shots,
                baseline.second.on_target, changed.second.on_target,
                baseline.second_half_goals, changed.second_half_goals,
                baseline.second.hold_after_roll, changed.second.hold_after_roll
            );
        }

        MatchRuntime::set_events_mode(previous_events_mode);
        println!(
            "[FC_SIM_HALFTIME_BALANCE_PAIRED_SUMMARY] matches={} home={} away={} first_bar=0.820 control_second_bar=0.820 experiment_second_bar=0.900 control_second_shots={} experiment_second_shots={} control_second_sot={} experiment_second_sot={} control_second_shot_goals={} experiment_second_shot_goals={} control_second_decisions={} experiment_second_decisions={} control_second_rolls={} experiment_second_rolls={} control_second_approved={} experiment_second_approved={} control_second_hold={} experiment_second_hold={} control_first_half_goals={} experiment_first_half_goals={} control_second_half_goals={} experiment_second_half_goals={} control_fulltime_home_goals={} control_fulltime_away_goals={} experiment_fulltime_home_goals={} experiment_fulltime_away_goals={} result=PASS",
            MATCHES, HOME, AWAY,
            control.shots, experiment.shots,
            control.on_target, experiment.on_target,
            control.shot_goals, experiment.shot_goals,
            control.decisions, experiment.decisions,
            control.reached_roll, experiment.reached_roll,
            control.approved, experiment.approved,
            control.hold_after_roll, experiment.hold_after_roll,
            control_first_goals, experiment_first_goals,
            control_second_goals, experiment_second_goals,
            control_home_goals, control_away_goals,
            experiment_home_goals, experiment_away_goals
        );
    }


    fn add_half_stats(total: &mut HalfStats, part: &HalfStats) {
        total.decisions += part.decisions;
        total.reached_roll += part.reached_roll;
        total.approved += part.approved;
        total.pass_deferral += part.pass_deferral;
        total.hold_after_roll += part.hold_after_roll;
        total.shots += part.shots;
        total.on_target += part.on_target;
        total.shot_goals += part.shot_goals;
    }

    fn run_independent_10_batch(label: &str, shot_bar: f32, seed_offset: u64) {
        let setting = balance(shot_bar);
        let previous_events_mode = MatchRuntime::events_mode();
        MatchRuntime::set_events_mode(false);

        let mut first = HalfStats::default();
        let mut second = HalfStats::default();
        let mut first_goals = 0u64;
        let mut second_goals = 0u64;
        let mut home_goals = 0u64;
        let mut away_goals = 0u64;

        for index in 0..10usize {
            let seed = BASE_SEED + seed_offset + index as u64;
            let fixture_id = format!("FC_SIM_BALANCE_{}_10MATCH_{:03}", label, index + 1);
            let outcome = run_paired_fixture(seed, setting, setting, &fixture_id);
            for line in &outcome.player_shot_lines {
                println!("{line}");
            }
            for line in outcome.first.diagnostic_lines.iter().chain(outcome.second.diagnostic_lines.iter()) {
                println!("{line}");
            }
            add_half_stats(&mut first, &outcome.first);
            add_half_stats(&mut second, &outcome.second);
            first_goals += outcome.first_half_goals;
            second_goals += outcome.second_half_goals;
            home_goals += outcome.home_goals;
            away_goals += outcome.away_goals;

            println!(
                "[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_MATCH] group={} index={} seed={} shot_bar={:.3} first_shots={} first_sot={} first_shot_goals={} first_decisions={} first_rolls={} first_approved={} first_hold={} first_goals={} second_shots={} second_sot={} second_shot_goals={} second_decisions={} second_rolls={} second_approved={} second_hold={} second_goals={} fulltime_home={} fulltime_away={} status=PASS",
                label, index + 1, seed, shot_bar,
                outcome.first.shots, outcome.first.on_target, outcome.first.shot_goals,
                outcome.first.decisions, outcome.first.reached_roll, outcome.first.approved,
                outcome.first.hold_after_roll, outcome.first_half_goals,
                outcome.second.shots, outcome.second.on_target, outcome.second.shot_goals,
                outcome.second.decisions, outcome.second.reached_roll, outcome.second.approved,
                outcome.second.hold_after_roll, outcome.second_half_goals,
                outcome.home_goals, outcome.away_goals
            );
        }

        MatchRuntime::set_events_mode(previous_events_mode);
        println!(
            "[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_SUMMARY] group={} matches=10 home={} away={} shot_bar={:.3} first_shots={} first_sot={} first_shot_goals={} first_decisions={} first_rolls={} first_approved={} first_hold={} first_goals={} second_shots={} second_sot={} second_shot_goals={} second_decisions={} second_rolls={} second_approved={} second_hold={} second_goals={} total_shots={} total_sot={} total_shot_goals={} total_decisions={} total_rolls={} total_approved={} total_hold={} total_goals={} fulltime_home_goals={} fulltime_away_goals={} result=PASS",
            label, HOME, AWAY, shot_bar,
            first.shots, first.on_target, first.shot_goals, first.decisions,
            first.reached_roll, first.approved, first.hold_after_roll, first_goals,
            second.shots, second.on_target, second.shot_goals, second.decisions,
            second.reached_roll, second.approved, second.hold_after_roll, second_goals,
            first.shots + second.shots, first.on_target + second.on_target,
            first.shot_goals + second.shot_goals, first.decisions + second.decisions,
            first.reached_roll + second.reached_roll, first.approved + second.approved,
            first.hold_after_roll + second.hold_after_roll, first_goals + second_goals,
            home_goals, away_goals
        );
    }

    #[test]
    #[ignore = "Runs 10 seeded live matches at 0.820 and 10 at 0.920 for an independent shot-bar comparison."]
    fn run_10_matches_shotbar_0820_vs_0920() {
        // Both groups use the same ten seeds so the shot-bar setting is the
        // controlled variable; each group is a separate full-match run.
        run_independent_10_batch("A082", 0.820, 0);
        run_independent_10_batch("B092", 0.920, 0);
    }

}


#[cfg(test)]
mod fc_sim_physical_state_bridge_tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn player_load_payload_restores_every_open_football_load_field() {
        let payload = json!({
            "minutes_last_7": 188.5,
            "minutes_last_30": 640.25,
            "friendly_minutes_last_30": 35.0,
            "matches_last_14_bits": 19,
            "form_rating": 7.25,
            "last_decay_day_ordinal": 740_000,
            "physical_load_7": 172.5,
            "physical_load_30": 520.0,
            "high_intensity_load_7": 48.75,
            "recovery_debt": 210.0,
            "last_match_load": 92.5
        });
        let load = player_load_from_json(Some(&payload));
        assert_eq!(load.minutes_last_7, 188.5);
        assert_eq!(load.minutes_last_30, 640.25);
        assert_eq!(load.friendly_minutes_last_30, 35.0);
        assert_eq!(load.matches_last_14_bits, 19);
        assert_eq!(load.form_rating, 7.25);
        assert_eq!(load.last_decay_day_ordinal, 740_000);
        assert_eq!(load.physical_load_7, 172.5);
        assert_eq!(load.physical_load_30, 520.0);
        assert_eq!(load.high_intensity_load_7, 48.75);
        assert_eq!(load.recovery_debt, 210.0);
        assert_eq!(load.last_match_load, 92.5);
    }

    #[test]
    fn official_daily_recovery_catches_up_each_missed_career_day_once() {
        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("runtime player with source attributes exists");
        let native_id = row["native_id"].as_u64().expect("native ID");
        let fixture_date = NaiveDate::from_ymd_opt(2027, 3, 10).expect("fixture date");
        let first_recovery_day = fixture_date - chrono::Duration::days(3);
        let states = json!({
            (native_id.to_string()): {
                "condition": 5000,
                "fitness": 8000,
                "of_player_load": {
                    "minutes_last_7": 90.0,
                    "minutes_last_30": 180.0,
                    "friendly_minutes_last_30": 0.0,
                    "matches_last_14_bits": 1,
                    "form_rating": 6.5,
                    "last_decay_day_ordinal": first_recovery_day.num_days_from_ce(),
                    "physical_load_7": 90.0,
                    "physical_load_30": 180.0,
                    "high_intensity_load_7": 20.0,
                    "recovery_debt": 300.0,
                    "last_match_load": 90.0
                }
            }
        });
        let mut player = build_fm_player_for_selection(row, &states)
            .expect("runtime player builds from FC_Sim state");
        player.player_attributes.condition = 5000;
        let initial_condition = player.player_attributes.condition;
        let initial_day = player.load.last_decay_day_ordinal;

        let elapsed_days = fixture_date.num_days_from_ce() - initial_day;
        for offset in 1..=elapsed_days {
            let day = fixture_date - chrono::Duration::days((elapsed_days - offset) as i64);
            player.process_career_day_recovery(day);
            if player.player_attributes.is_injured {
                player.player_attributes.recover_injury_day();
            } else {
                player.player_attributes.recover_recovery_day();
            }
        }

        assert_eq!(player.load.last_decay_day_ordinal, fixture_date.num_days_from_ce());
        assert!(player.player_attributes.condition > initial_condition,
            "official daily recovery must restore condition over a multi-day gap");
        assert!(player.load.physical_load_7 < 90.0,
            "rolling physical load must decay while career days are processed");
        let recovered_condition = player.player_attributes.condition;
        player.process_career_day_recovery(fixture_date);
        assert_eq!(player.player_attributes.condition, recovered_condition,
            "replaying the same calendar day must not apply a second recovery pass");
    }

    #[test]
    fn official_daily_recovery_advances_injury_and_rehabilitation_countdowns_once_per_day() {
        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("runtime player with source attributes exists");
        let mut player = build_fm_player_for_selection(row, &json!({}))
            .expect("runtime player builds");
        let start = NaiveDate::from_ymd_opt(2027, 3, 1).expect("start date");
        player.load.last_decay_day_ordinal = start.num_days_from_ce();
        player.player_attributes.is_injured = true;
        player.player_attributes.injury_days_remaining = 2;
        player.player_attributes.recovery_days_remaining = 2;

        for day_offset in 1..=2 {
            let day = start + chrono::Duration::days(day_offset);
            player.process_career_day_recovery(day);
            if player.player_attributes.is_injured {
                player.player_attributes.recover_injury_day();
            } else {
                player.player_attributes.recover_recovery_day();
            }
        }
        assert!(!player.player_attributes.is_injured,
            "two elapsed career days must complete a two-day injury countdown");
        assert_eq!(player.player_attributes.injury_days_remaining, 0);
        assert_eq!(player.player_attributes.recovery_days_remaining, 2,
            "rehabilitation begins after the injury countdown, not on the same day");

        for day_offset in 3..=4 {
            let day = start + chrono::Duration::days(day_offset);
            player.process_career_day_recovery(day);
            if player.player_attributes.is_injured {
                player.player_attributes.recover_injury_day();
            } else {
                player.player_attributes.recover_recovery_day();
            }
        }
        assert_eq!(player.player_attributes.recovery_days_remaining, 0,
            "two additional elapsed days must complete the rehabilitation countdown");
        assert_eq!(player.load.last_decay_day_ordinal,
            (start + chrono::Duration::days(4)).num_days_from_ce());
    }

    #[test]
    fn official_post_match_exertion_updates_and_exports_player_physical_state() {
        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("runtime player with source attributes exists");
        let native_id = row["native_id"].as_u64().expect("native ID");
        let states = json!({
            (native_id.to_string()): {
                "condition": 9000,
                "fitness": 9000,
                "of_player_load": {
                    "minutes_last_7": 0.0,
                    "minutes_last_30": 0.0,
                    "friendly_minutes_last_30": 0.0,
                    "matches_last_14_bits": 0,
                    "form_rating": 0.0,
                    "last_decay_day_ordinal": 0,
                    "physical_load_7": 0.0,
                    "physical_load_30": 0.0,
                    "high_intensity_load_7": 0.0,
                    "recovery_debt": 0.0,
                    "last_match_load": 0.0
                }
            }
        });
        let mut player = build_fm_player_for_selection(row, &states)
            .expect("runtime player builds from FC_Sim state");
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("fixture date");
        player.load.daily_decay(date);
        let starting_condition = player.player_attributes.condition;
        player.on_match_exertion(MatchExertionInputs {
            minutes: 90.0,
            starting_condition,
            final_match_energy: 5200,
            high_intensity_load_hint: 0.25,
            injury: None,
        }, date, false);

        assert!(player.load.minutes_last_7 > 0.0);
        assert!(player.load.physical_load_7 > 0.0);
        let exported = serialize_fc_physical_state(&player);
        assert!(exported["of_player_attributes"].is_object());
        assert!(exported["of_player_load"]["minutes_last_7"].as_f64().unwrap_or(0.0) > 0.0);
        assert_eq!(exported["condition"].as_i64(), Some(i64::from(player.player_attributes.condition.max(0))));
    }

    #[test]
    fn empty_or_partial_saved_development_merges_with_official_defaults() {
        use super::{build_fm_player_for_selection, KLEAGUE_PLAYERS_JSON};
        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("runtime player with source attributes exists")
            .clone();
        let native_id = row["native_id"].as_u64().expect("native ID");
        let baseline = build_fm_player_for_selection(&row, &serde_json::json!({}))
            .expect("baseline player builds");
        
        let empty_state = serde_json::json!({
            (native_id.to_string()): {"of_player_development": {}}
        });
        let empty_restored = build_fm_player_for_selection(&row, &empty_state)
            .expect("empty development snapshot uses official defaults");
        assert_eq!(
            serde_json::to_value(&baseline.development).expect("baseline serializes"),
            serde_json::to_value(&empty_restored.development).expect("empty snapshot serializes")
        );

        let baseline_json = serde_json::to_value(&baseline.development).expect("baseline serializes");
        let first_key = baseline_json.as_object().and_then(|map| map.keys().next())
            .expect("development snapshot has fields").clone();
        let partial_state = serde_json::json!({
            (native_id.to_string()): {"of_player_development": { (first_key.clone()): baseline_json[&first_key].clone() }}
        });
        let partial_restored = build_fm_player_for_selection(&row, &partial_state)
            .expect("partial development snapshot merges with official defaults");
        assert_eq!(
            serde_json::to_value(&baseline.development).expect("baseline serializes"),
            serde_json::to_value(&partial_restored.development).expect("partial snapshot serializes")
        );
    }

    #[test]
    fn open_football_development_snapshot_round_trips_after_blueprint_is_drawn() {
        let player_doc: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = player_doc["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("runtime player with source attributes exists")
            .clone();
        let native_id = row["native_id"].as_u64().expect("native ID");
        let mut player = build_fm_player_for_selection(&row, &json!({}))
            .expect("runtime player builds");
        let date = NaiveDate::from_ymd_opt(2027, 3, 1).expect("career date");
        player.begin_development(date);

        let mut exported = serialize_fc_physical_state(&player);
        assert!(exported["of_player_development"].is_object(),
            "native state must include the complete Open Football development snapshot");
        // Simulate Godot's Dictionary -> JSON bridge, which may represent
        // integral values as floats even when the source field is u8/u16.
        fn floatify_integral_numbers(value: &mut serde_json::Value) {
            match value {
                serde_json::Value::Object(map) => {
                    for child in map.values_mut() {
                        floatify_integral_numbers(child);
                    }
                }
                serde_json::Value::Array(items) => {
                    for child in items {
                        floatify_integral_numbers(child);
                    }
                }
                serde_json::Value::Number(number) if number.is_i64() || number.is_u64() => {
                    if let Some(integer) = number.as_i64() {
                        *number = serde_json::Number::from_f64(integer as f64)
                            .expect("integer converts to finite float");
                    } else if let Some(integer) = number.as_u64() {
                        *number = serde_json::Number::from_f64(integer as f64)
                            .expect("unsigned integer converts to finite float");
                    }
                }
                _ => {}
            }
        }
        floatify_integral_numbers(&mut exported["of_player_development"]);
        let states = json!({ (native_id.to_string()): exported });
        let restored = build_fm_player_for_selection(&row, &states)
            .expect("player restores from persisted development snapshot");
        assert_eq!(
            serde_json::to_value(&player.development).expect("serialize original development"),
            serde_json::to_value(&restored.development).expect("serialize restored development"),
            "blueprint, opening allocation, growth ledger, football and pace must survive save/reload"
        );
    }

}


#[cfg(test)]
mod fc_sim_discipline_bridge_tests {
    use super::*;
    use serde_json::json;

    fn sample_roster_player() -> (serde_json::Value, u32) {
        let document: serde_json::Value =
            serde_json::from_str(KLEAGUE_PLAYERS_JSON).expect("runtime player DB parses");
        let row = document["players"].as_array()
            .and_then(|players| players.iter().find(|row| row.get("source_attributes").is_some()))
            .expect("runtime player with source attributes exists")
            .clone();
        let native_id = row["native_id"].as_u64().expect("native ID") as u32;
        (row, native_id)
    }

    #[test]
    fn legacy_player_attributes_without_discipline_load_with_default_ledger() {
        let legacy = json!({
            "condition": 7100,
            "fitness": 8200,
            "is_injured": false,
            "is_banned": false
        });
        let restored: PlayerAttributes =
            serde_json::from_value(legacy).expect("legacy PlayerAttributes remain readable");
        assert_eq!(restored.condition, 7100);
        assert_eq!(restored.fitness, 8200);
        assert_eq!(restored.discipline.domestic.suspension_matches, 0);
        assert_eq!(restored.discipline.domestic.yellow_card_running, 0);
        assert_eq!(restored.discipline.continental.suspension_matches, 0);
    }

    #[test]
    fn legacy_generic_ban_migrates_to_one_domestic_suspension() {
        let (row, native_id) = sample_roster_player();
        let states = json!({
            "__fixture_competition_family": "domestic",
            (native_id.to_string()): {
                "condition": 7000,
                "fitness": 8000,
                "is_injured": false,
                "is_banned": true,
                "of_player_attributes": {
                    "condition": 7000,
                    "fitness": 8000,
                    "is_banned": true
                }
            }
        });
        let player = build_fm_player_for_selection(&row, &states)
            .expect("legacy banned player state builds");
        assert!(player.player_attributes.is_banned);
        assert_eq!(player.player_attributes.discipline.domestic.suspension_matches, 1);
    }

    #[test]
    fn yellow_accumulation_creates_and_persists_domestic_suspension() {
        let (row, native_id) = sample_roster_player();
        let mut states = json!({"__fixture_competition_family": "domestic"});
        let mut player = build_fm_player_for_selection(&row, &states)
            .expect("runtime player builds");
        for _ in 0..4 {
            apply_fc_sim_disciplinary_result(&mut player, 1, 0, true, true);
        }
        assert!(!player.is_suspended_in(CompetitionFamily::Domestic));
        apply_fc_sim_disciplinary_result(&mut player, 1, 0, true, true);
        assert!(player.is_suspended_in(CompetitionFamily::Domestic));
        assert!(player.player_attributes.is_banned);

        let saved = serialize_fc_physical_state(&player);
        states[native_id.to_string()] = saved;
        let restored = build_fm_player_for_selection(&row, &states)
            .expect("discipline state restores from career attributes");
        assert!(restored.is_suspended_in(CompetitionFamily::Domestic));
        assert!(restored.player_attributes.is_banned);
        assert_eq!(restored.player_attributes.discipline.domestic.yellow_card_running, 0);
    }

    #[test]
    fn suspension_is_served_only_when_player_misses_competitive_fixture() {
        let (row, _) = sample_roster_player();
        let mut player = build_fm_player_for_selection(
            &row,
            &json!({"__fixture_competition_family": "domestic"}),
        ).expect("runtime player builds");
        apply_fc_sim_disciplinary_result(&mut player, 0, 1, true, true);
        assert!(player.is_suspended_in(CompetitionFamily::Domestic));
        assert_eq!(
            apply_fc_sim_disciplinary_result(&mut player, 0, 0, false, true),
            0
        );
        assert!(!player.is_suspended_in(CompetitionFamily::Domestic));
        assert!(!player.player_attributes.is_banned);
    }

    #[test]
    fn domestic_suspension_does_not_block_continental_fixture() {
        let (row, _) = sample_roster_player();
        let mut player = build_fm_player_for_selection(
            &row,
            &json!({"__fixture_competition_family": "domestic"}),
        ).expect("runtime player builds");
        apply_fc_sim_disciplinary_result(&mut player, 0, 1, true, true);
        player.on_next_fixture_family(CompetitionFamily::Continental);
        assert!(!player.player_attributes.is_banned);
        assert!(player.is_suspended_in(CompetitionFamily::Domestic));
        assert!(!player.is_suspended_in(CompetitionFamily::Continental));
        player.on_next_fixture_family(CompetitionFamily::Domestic);
        assert!(player.player_attributes.is_banned);
    }

    #[test]
    fn friendly_fixture_does_not_serve_or_add_competitive_suspensions() {
        let (row, _) = sample_roster_player();
        let mut player = build_fm_player_for_selection(
            &row,
            &json!({"__fixture_competition_family": "domestic"}),
        ).expect("runtime player builds");
        apply_fc_sim_disciplinary_result(&mut player, 0, 1, true, true);
        let before = player.player_attributes.discipline.domestic.suspension_matches;
        apply_fc_sim_disciplinary_result(&mut player, 0, 0, false, false);
        assert_eq!(player.player_attributes.discipline.domestic.suspension_matches, before);
        assert!(player.player_attributes.is_banned);
    }
}

#[cfg(test)]
mod shot_outcome_log_capture_policy_tests {
    #[test]
    fn schedule_logs_remain_quiet_without_explicit_shot_capture() {
        let quiet_schedule = true;
        let capture_requested = false;
        assert!(!super::should_emit_shot_outcome_log(quiet_schedule, capture_requested));
    }

    #[test]
    fn explicit_shot_capture_bypasses_only_the_schedule_log_suppression() {
        let quiet_schedule = true;
        let capture_requested = true;
        assert!(super::should_emit_shot_outcome_log(quiet_schedule, capture_requested));
    }

    #[test]
    fn live_match_shot_logs_remain_enabled_without_capture_flag() {
        let quiet_schedule = false;
        let capture_requested = false;
        assert!(super::should_emit_shot_outcome_log(quiet_schedule, capture_requested));
    }
}

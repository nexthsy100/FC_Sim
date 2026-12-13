use chrono::NaiveDate;
use godot::prelude::*;
use open_football_core::club::player::builder::PlayerBuilder;
use open_football_core::club::player::{PlayerPosition, PlayerPositions};
use open_football_core::club::team::tactics::MatchTacticType;
use open_football_core::r#match::{
    CompetitionKind, FixtureContext, FootballEngine, MatchEngineConfig, MatchPlayer, MatchSquad,
};
use open_football_core::shared::fullname::FullName;
use open_football_core::{
    PersonAttributes, PlayerAttributes, PlayerPositionType, PlayerSkills, Tactics,
};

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
    fn integration_status(&self) -> GString {
        GString::from("GDExtension loaded; Open Football core linked")
    }

    #[func]
    fn engine_source(&self) -> GString {
        GString::from("Open Football core (Apache-2.0)")
    }

    #[func]
    fn simulate_demo_match(&self) -> GString {
        match run_demo_match() {
            Ok(report) => GString::from(report.as_str()),
            Err(error) => {
                let message = format!("MATCH_SIMULATION_FAILED\n{error}");
                GString::from(message.as_str())
            }
        }
    }
}

fn build_demo_squad(team_id: u32, first_player_id: u32, date: NaiveDate) -> Result<MatchSquad, String> {
    const POSITIONS: [PlayerPositionType; 11] = [
        PlayerPositionType::Goalkeeper,
        PlayerPositionType::DefenderLeft,
        PlayerPositionType::DefenderCenterLeft,
        PlayerPositionType::DefenderCenterRight,
        PlayerPositionType::DefenderRight,
        PlayerPositionType::MidfielderLeft,
        PlayerPositionType::MidfielderCenterLeft,
        PlayerPositionType::MidfielderCenterRight,
        PlayerPositionType::MidfielderRight,
        PlayerPositionType::ForwardLeft,
        PlayerPositionType::ForwardRight,
    ];

    let birth_date = NaiveDate::from_ymd_opt(1998, 5, 1)
        .ok_or_else(|| String::from("Invalid demo player birth date"))?;
    let mut main_squad = Vec::with_capacity(POSITIONS.len());

    for (index, position) in POSITIONS.iter().copied().enumerate() {
        let player_id = first_player_id + index as u32;
        let mut skills = PlayerSkills::default();
        skills.physical.pace = 14.0;
        skills.physical.acceleration = 14.0;
        skills.physical.agility = 14.0;
        skills.physical.stamina = 14.0;
        skills.physical.natural_fitness = 14.0;
        skills.physical.jumping = 14.0;

        let player = PlayerBuilder::new()
            .id(player_id)
            .full_name(FullName::new(
                String::from("FC"),
                format!("Demo{player_id}"),
            ))
            .birth_date(birth_date)
            .country_id(1)
            .attributes(PersonAttributes::default())
            .skills(skills)
            .positions(PlayerPositions {
                positions: vec![PlayerPosition {
                    position,
                    level: 18,
                }],
            })
            .player_attributes(PlayerAttributes {
                condition: 9000,
                current_ability: 150,
                ..Default::default()
            })
            .build()
            .map_err(|error| format!("Could not build demo player {player_id}: {error}"))?;

        main_squad.push(MatchPlayer::from_player(
            team_id,
            &player,
            position,
            false,
            Some(date),
        ));
    }

    Ok(MatchSquad {
        team_id,
        team_name: format!("FC_Sim Demo {team_id}"),
        tactics: Tactics::new(MatchTacticType::T442),
        main_squad,
        substitutes: Vec::new(),
        captain_id: None,
        vice_captain_id: None,
        penalty_taker_id: None,
        free_kick_taker_id: None,
        selection_omissions: Vec::new(),
        overlooked: Vec::new(),
        selection: Default::default(),
        coach_snapshot: None,
        coach_card: None,
        familiarity: None,
    })
}

fn run_demo_match() -> Result<String, String> {
    let date = NaiveDate::from_ymd_opt(2026, 12, 13)
        .ok_or_else(|| String::from("Invalid demo fixture date"))?;
    let fixture = FixtureContext::new(
        "fc-sim-native-demo-001",
        date,
        CompetitionKind::Friendly,
        false,
    );

    let home = build_demo_squad(1, 100, date)?;
    let away = build_demo_squad(2, 200, date)?;
    let config = MatchEngineConfig::for_fixture(&fixture, false);
    let result = FootballEngine::<840, 545>::play_with_config(home, away, config);
    let score = result
        .score
        .as_ref()
        .ok_or_else(|| String::from("Open Football returned no match score"))?;

    Ok(format!(
        "MATCH_SIMULATION_OK\nHome {} - {} Away\nSimulated time: {} ms\nGoal events: {}\nPlayer stat records: {}",
        score.home_team.get(),
        score.away_team.get(),
        result.match_time_ms,
        result.goal_timeline().len(),
        result.player_stats.len(),
    ))
}

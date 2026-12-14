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
    MatchRuntime, PersonAttributes, PlayerAttributes, PlayerPositionType, PlayerSkills, Tactics,
};
use open_football_core::{forward_census::ForwardCensus, midfielder_census::MidfielderCensus};
use open_football_core::r#match::player::strategies::shared::players::ops::forward_shot_decision::helper_diag::{HelperDiag, CALLS, HOLD_HARDGATE, HOLD_FAR, HOLD_XG, HOLD_INSIDE_SIX_XG, HOLD_NO_CLEAR, PASS_DEFERRAL, REACHED_ROLL, ROLL_PASSED, SUM_XG_X1000, SUM_WILLINGNESS_X1000};
use std::sync::atomic::Ordering;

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
        // Open Football's PlayerSkills::default() is deliberately all-zero.
        // A demo squad built from that default has no usable technical or
        // mental attributes, so the engine's real ShotDecision gates reject
        // virtually every attempt. Start with a coherent level-120 player,
        // then shape the profile by the player's actual position.
        let mut skills = PlayerSkills::flat_for_ability(120);

        skills.physical.pace = 14.0;
        skills.physical.acceleration = 14.0;
        skills.physical.agility = 14.0;
        skills.physical.stamina = 14.0;
        skills.physical.natural_fitness = 14.0;
        skills.physical.jumping = 14.0;
        skills.physical.balance = 13.0;
        skills.physical.strength = 13.0;

        match position {
            PlayerPositionType::Goalkeeper => {
                skills.goalkeeping.reflexes = 14.0;
                skills.goalkeeping.handling = 14.0;
                skills.goalkeeping.one_on_ones = 13.0;
                skills.goalkeeping.aerial_reach = 13.0;
                skills.goalkeeping.command_of_area = 13.0;
                skills.goalkeeping.communication = 12.0;
                skills.goalkeeping.kicking = 12.0;
                skills.goalkeeping.passing = 11.0;
                skills.goalkeeping.throwing = 12.0;
                skills.goalkeeping.punching = 12.0;
                skills.goalkeeping.rushing_out = 12.0;
            }
            PlayerPositionType::ForwardLeft | PlayerPositionType::ForwardRight => {
                skills.technical.finishing = 15.0;
                skills.technical.dribbling = 14.0;
                skills.technical.first_touch = 14.0;
                skills.technical.technique = 14.0;
                skills.technical.heading = 13.0;
                skills.technical.long_shots = 12.0;
                skills.technical.passing = 12.0;
                skills.mental.off_the_ball = 15.0;
                skills.mental.anticipation = 14.0;
                skills.mental.composure = 14.0;
                skills.mental.decisions = 13.0;
                skills.mental.flair = 13.0;
            }
            PlayerPositionType::MidfielderLeft
            | PlayerPositionType::MidfielderCenterLeft
            | PlayerPositionType::MidfielderCenterRight
            | PlayerPositionType::MidfielderRight => {
                skills.technical.passing = 14.0;
                skills.technical.first_touch = 14.0;
                skills.technical.dribbling = 13.0;
                skills.technical.technique = 13.0;
                skills.technical.long_shots = 12.0;
                skills.technical.finishing = 12.0;
                skills.mental.vision = 14.0;
                skills.mental.decisions = 14.0;
                skills.mental.teamwork = 14.0;
                skills.mental.off_the_ball = 13.0;
                skills.mental.anticipation = 13.0;
            }
            _ => {
                skills.technical.tackling = 14.0;
                skills.technical.marking = 14.0;
                skills.technical.heading = 13.0;
                skills.technical.passing = 12.0;
                skills.mental.positioning = 14.0;
                skills.mental.concentration = 13.0;
                skills.mental.anticipation = 13.0;
            }
        }

        let current_ability = skills.calculate_ability_for_position(position);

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
                current_ability,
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


/// Runs the same native match with Open Football's built-in position recorder enabled.
/// Samples the recorded player and ball coordinates every 250 in-match milliseconds.
fn run_demo_match_data() -> Result<String, String> {
    let date = NaiveDate::from_ymd_opt(2026, 12, 13)
        .ok_or_else(|| String::from("Invalid demo fixture date"))?;
    let fixture = FixtureContext::new(
        "fc-sim-native-data-demo-001",
        date,
        CompetitionKind::Friendly,
        false,
    );

    ForwardCensus::reset();
    MidfielderCensus::reset();
    HelperDiag::reset();
    let home = build_demo_squad(1, 100, date)?;
    let away = build_demo_squad(2, 200, date)?;
    let mut config = MatchEngineConfig::for_fixture(&fixture, true);
    config.match_recordings = true;
    let previous_events_mode = MatchRuntime::events_mode();
    MatchRuntime::set_events_mode(true);
    let result = FootballEngine::<840, 545>::play_with_config(home, away, config);
    MatchRuntime::set_events_mode(previous_events_mode);
    let forward_census = ForwardCensus::snapshot();
    let midfielder_census = MidfielderCensus::snapshot();
    let helper_diag = [
        CALLS.load(Ordering::Relaxed),
        HOLD_HARDGATE.load(Ordering::Relaxed),
        HOLD_FAR.load(Ordering::Relaxed),
        HOLD_XG.load(Ordering::Relaxed),
        HOLD_INSIDE_SIX_XG.load(Ordering::Relaxed),
        HOLD_NO_CLEAR.load(Ordering::Relaxed),
        PASS_DEFERRAL.load(Ordering::Relaxed),
        REACHED_ROLL.load(Ordering::Relaxed),
        ROLL_PASSED.load(Ordering::Relaxed),
        SUM_XG_X1000.load(Ordering::Relaxed),
        SUM_WILLINGNESS_X1000.load(Ordering::Relaxed),
    ];
    godot_print!("[FC_Sim][AttackCensus] forward_jobs={:?} runs={:?} run_doors={:?} run_ends={:?}", forward_census.job_ticks, forward_census.runs, forward_census.run_doors, forward_census.run_ends);
    godot_print!("[FC_Sim][AttackCensus] forward_requests={:?} approved={:?} taken={:?} refused={:?}", forward_census.requests, forward_census.approved, forward_census.taken, forward_census.refused);
    godot_print!("[FC_Sim][AttackCensus] midfielder_attack_jobs={:?} ahead={:?} strikes={} strike_ahead={} strike_in_area={}", midfielder_census.attack_job, midfielder_census.attack_job_ahead, midfielder_census.strikes, midfielder_census.strike_ahead, midfielder_census.strike_in_area);
    let score = result
        .score
        .as_ref()
        .ok_or_else(|| String::from("Open Football returned no match score"))?;

    let player_ids: Vec<u32> = (100..111).chain(200..211).collect();
    // The engine's position lookup returns the nearest recorded sample. A 250 ms
    // export interval gives the Godot viewer enough points for smooth interpolation.
    let sample_interval_ms = 250_u64;
    let mut player_samples = 0_usize;
    let mut ball_samples = 0_usize;
    let mut frame_count = 0_usize;
    let mut frames = String::new();
    let mut timestamp = 0_u64;

    while timestamp <= result.match_time_ms {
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
                let team_id = if player_id < 200 { 1 } else { 2 };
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
        if (100..200).contains(player_id) {
            home_shots_total += u32::from(stats.shots_total);
            home_shots_on_target += u32::from(stats.shots_on_target);
            home_goals_from_stats += u32::from(stats.goals);
            home_xg += stats.xg;
            home_passes_into_box += u32::from(stats.passes_into_box);
        } else if (200..300).contains(player_id) {
            away_shots_total += u32::from(stats.shots_total);
            away_shots_on_target += u32::from(stats.shots_on_target);
            away_goals_from_stats += u32::from(stats.goals);
            away_xg += stats.xg;
            away_passes_into_box += u32::from(stats.passes_into_box);
        }
    }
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

    let helper_diag_json = format!("{:?}", helper_diag);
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

    Ok(format!(
        "{{\"status\":\"MATCH_DATA_OK\",\"schema_version\":6,\"field_width\":840,\"field_height\":545,\"home_score\":{},\"away_score\":{},\"goal_count\":{},\"goal_timeline_debug\":\"{}\",\"home_shots_total\":{},\"home_shots_on_target\":{},\"away_shots_total\":{},\"away_shots_on_target\":{},\"home_goals_from_stats\":{},\"away_goals_from_stats\":{},\"home_xg\":{:.3},\"away_xg\":{:.3},\"home_passes_into_box\":{},\"away_passes_into_box\":{},\"shot_event_count\":{},\"shot_events\":[{}],\"shot_helper_diag\":\"{}\",\"attack_census\":{{\"forward_job_ticks\":\"{}\",\"forward_runs\":\"{}\",\"forward_run_doors\":\"{}\",\"forward_run_ends\":\"{}\",\"forward_requests\":\"{}\",\"forward_approved\":\"{}\",\"forward_taken\":\"{}\",\"forward_refused\":\"{}\",\"midfielder_attack_jobs\":\"{}\",\"midfielder_attack_ahead\":\"{}\",\"midfielder_strikes\":\"{}\",\"midfielder_strikes_ahead\":\"{}\",\"midfielder_strikes_in_area\":\"{}\"}},\"duration_ms\":{},\"sample_interval_ms\":{},\"frame_count\":{},\"player_sample_count\":{},\"ball_sample_count\":{},\"event_count\":{},\"events\":[{}],\"frames\":[{}]}}",
        score.home_team.get(),
        score.away_team.get(),
        result.goal_timeline().len(),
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
        escape_json_string(&helper_diag_json),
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
        frames
    ))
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

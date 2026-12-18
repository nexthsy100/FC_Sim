use chrono::NaiveDate;
use fc_sim_native::build_kleague_squad;
use open_football_core::r#match::{CompetitionKind, FixtureContext, FootballEngine, MatchEngineConfig};
use open_football_core::{defender_census::DefenderCensus, forward_census::ForwardCensus, helper_diag, MatchRuntime};
use open_football_core::r#match::engine::player::diagnostics::keeper_census::{KeeperCensus, SaveSettlement};

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let home_id = args.get(1).map(String::as_str).unwrap_or("SUWON_BLUEWINGS");
    let away_id = args.get(2).map(String::as_str).unwrap_or("FC_SEOUL");
    let fixture_id = args.get(3).map(String::as_str).unwrap_or("fc-sim-kleague-2027-data");

    let date = NaiveDate::from_ymd_opt(2027, 3, 1)
        .ok_or_else(|| String::from("Invalid fixture date"))?;
    let home = build_kleague_squad(home_id, 1, date)?;
    let away = build_kleague_squad(away_id, 2, date)?;
    println!("[FC_Sim][StandaloneMatchTactics] home_team={} home_formation={} away_team={} away_formation={} source=runtime_teams.json",
        home_id, home.tactics.tactic_type.display_name(),
        away_id, away.tactics.tactic_type.display_name());
    let home_ids: std::collections::HashSet<u32> = home.main_squad.iter()
        .chain(home.substitutes.iter()).map(|player| player.id).collect();
    let away_ids: std::collections::HashSet<u32> = away.main_squad.iter()
        .chain(away.substitutes.iter()).map(|player| player.id).collect();

    let fixture = FixtureContext::new(fixture_id, date, CompetitionKind::Friendly, false);
    let mut config = MatchEngineConfig::for_fixture(&fixture, true);
    let seed_override = args.get(4).and_then(|value| value.parse::<u64>().ok());
    config.seed = Some(seed_override.unwrap_or(fixture.seed));
    config.match_recordings = true;

    // Mirror the pinned Open Football fixture/environment formula so every
    // standalone log records the home-advantage inputs actually requested.
    // OF_HOME_FLAT is presence-based in Open Football: even "0" disables it.
    let home_flat = std::env::var_os("OF_HOME_FLAT").is_some();
    let crowd_intensity = fixture.gate
        * (0.6 + (1.0 - 0.6) * fixture.importance);
    let home_advantage = 0.35 + 0.30 * fixture.gate;
    let home_edge = (crowd_intensity * home_advantage).clamp(0.0, 1.0);
    let applied_skill_edge = if home_flat { 0.0 } else { home_edge };
    let applied_tactics_edge = if home_flat || std::env::var_os("OF_HOME_TACTICS_FLAT").is_some() { 0.0 } else { home_edge };
    let applied_referee_edge = if home_flat || std::env::var_os("OF_HOME_REFEREE_FLAT").is_some() { 0.0 } else { home_edge };
    let (home_gain, away_gain) = std::env::var("OF_HOME_AROUSAL")
        .ok()
        .and_then(|raw| {
            let (home, away) = raw.split_once(',')?;
            Some((home.trim().parse::<f32>().ok()?, away.trim().parse::<f32>().ok()?))
        })
        .unwrap_or((0.050, 0.029));
    println!("[FC_Sim][StandaloneHomeAdvantageDiag] home_team={} away_team={} fixture_id={} fixture_competition={:?} importance={:.3} gate={:.3} crowd_intensity={:.3} home_advantage={:.3} home_edge={:.4} global_flat={} skill_override={} tactics_flat={} referee_flat={} home_arousal_override={} home_skill_multiplier={:.5} away_skill_multiplier={:.5} home_press_delta={:.5} home_risk_delta={:.5} home_tempo_delta={:.5} away_press_delta={:.5} away_risk_delta={:.5} referee_crowd_pressure={:.4}",
        home_id, away_id, fixture_id, fixture.competition, fixture.importance, fixture.gate, crowd_intensity,
        home_advantage, home_edge, home_flat,
        std::env::var("OF_HOME_AROUSAL").is_ok(),
        std::env::var_os("OF_HOME_TACTICS_FLAT").is_some(),
        std::env::var_os("OF_HOME_REFEREE_FLAT").is_some(),
        std::env::var("OF_HOME_AROUSAL").unwrap_or_else(|_| "default(0.050,0.029)".to_string()),
        1.0 + home_gain * applied_skill_edge,
        1.0 - away_gain * applied_skill_edge,
        0.14 * applied_tactics_edge,
        0.10 * applied_tactics_edge,
        0.06 * applied_tactics_edge,
        -0.05 * applied_tactics_edge,
        -0.06 * applied_tactics_edge,
        applied_referee_edge);

    ForwardCensus::reset();
    DefenderCensus::reset();
    KeeperCensus::reset();
    helper_diag::HelperDiag::reset();
    let previous_events_mode = MatchRuntime::events_mode();
    MatchRuntime::set_events_mode(true);
    let result = FootballEngine::<840, 545>::play_with_config(home, away, config.clone());
    MatchRuntime::set_events_mode(previous_events_mode);

    let score = result.score.as_ref()
        .ok_or_else(|| String::from("Open Football returned no match score"))?;
    let mut home_shots = 0_u32;
    let mut home_on_target = 0_u32;
    let mut home_player_goals = 0_u32;
    let mut home_own_goals = 0_u32;
    let mut home_xg = 0.0_f32;
    let mut away_shots = 0_u32;
    let mut away_on_target = 0_u32;
    let mut away_player_goals = 0_u32;
    let mut away_own_goals = 0_u32;
    let mut away_xg = 0.0_f32;

    for (player_id, stats) in result.player_stats.iter() {
        if home_ids.contains(player_id) {
            home_shots += u32::from(stats.shots_total);
            home_on_target += u32::from(stats.shots_on_target);
            home_player_goals += u32::from(stats.goals);
            home_own_goals += u32::from(stats.own_goals);
            home_xg += stats.xg;
        } else if away_ids.contains(player_id) {
            away_shots += u32::from(stats.shots_total);
            away_on_target += u32::from(stats.shots_on_target);
            away_player_goals += u32::from(stats.goals);
            away_own_goals += u32::from(stats.own_goals);
            away_xg += stats.xg;
        }
    }

    let mut player_shot_rows: Vec<(u32, &'static str, u32, u32, u32, u32, f32)> = result.player_stats.iter()
        .filter_map(|(player_id, stats)| {
            let team = if home_ids.contains(player_id) {
                "home"
            } else if away_ids.contains(player_id) {
                "away"
            } else {
                return None;
            };
            if stats.shots_total == 0 && stats.goals == 0 && stats.own_goals == 0 {
                return None;
            }
            Some((*player_id, team, u32::from(stats.shots_total), u32::from(stats.shots_on_target), u32::from(stats.goals), u32::from(stats.own_goals), stats.xg))
        })
        .collect();
    player_shot_rows.sort_by(|a, b| {
        b.2.cmp(&a.2)
            .then_with(|| b.6.partial_cmp(&a.6).unwrap_or(std::cmp::Ordering::Equal))
            .then_with(|| a.0.cmp(&b.0))
    });

    let forward = ForwardCensus::snapshot();
    let defender = DefenderCensus::snapshot();
    let keeper = KeeperCensus::snapshot();
    use std::sync::atomic::Ordering::Relaxed;
    println!("[FC_Sim][StandaloneKeeperSaveDiag] physics_labels={:?} physics={:?} beyond_reach={} keeper_state_machine_shot_resolutions={} physics_and_keeper_state_machine={} state_machine_scope=shot_resolution_only strike_shots_by_state={:?} strike_speed_cmps_by_state={:?} strike_off_line_cm_by_state={:?} rebounds={} rebound_ends={:?} dives={} dives_landed={} dives_up_airborne={} dives_never_airborne={} spells_cut={} redives={}",
        SaveSettlement::LABELS, keeper.physics, keeper.beyond_reach, keeper.machine, keeper.both,
        keeper.strike_shots, keeper.strike_speed_cmps, keeper.strike_off_line_cm,
        keeper.rebounds, keeper.rebound_ends, keeper.dives, keeper.dives_landed,
        keeper.dives_up_airborne, keeper.dives_never_airborne, keeper.spells_cut, keeper.redives);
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
    println!("[FC_Sim][StandaloneMatchSetup] fixture_id={} seed={:?} date={} competition=Friendly recording=true field=840x545 build_profile={} half_duration_ms={}",
        fixture_id, config.seed, date,
        if cfg!(debug_assertions) { "debug" } else { "release" },
        if cfg!(debug_assertions) { 300_000_u64 } else { 2_700_000_u64 });
    println!("[FC_Sim][StandaloneMatchSummary] home={} score={}-{} away={} duration_ms={} goals={} home_shots={} home_on_target={} home_goals={} home_player_goals={} home_own_goals={} home_xg={:.3} away_shots={} away_on_target={} away_goals={} away_player_goals={} away_own_goals={} away_xg={:.3}",
        home_id, score.home_team.get(), score.away_team.get(), away_id, result.match_time_ms,
        result.goal_timeline().len(), home_shots, home_on_target, score.home_team.get(), home_player_goals, home_own_goals, home_xg,
        away_shots, away_on_target, score.away_team.get(), away_player_goals, away_own_goals, away_xg);
    println!("[FC_Sim][StandalonePlayerShotStats] rows={} note=player_id_maps_to_PlayerSkillMap_lines", player_shot_rows.len());
    for (player_id, team, shots, on_target, goals, own_goals, xg) in &player_shot_rows {
        println!("[FC_Sim][StandalonePlayerShot] team={} player_id={} shots={} on_target={} goals={} own_goals={} xg={:.3}",
            team, player_id, shots, on_target, goals, own_goals, xg);
    }
    println!("[FC_Sim][ForwardShotDecisionDiag] calls={} hardgate={} beyond_range={} no_clear_lane_or_angle={} reached_appetite_roll={} roll_approved={} pass_deferral={} hold_after_roll={} mean_xg={:.3} mean_willingness={:.3}",
        calls, hardgate, beyond_range, no_clear, reached_roll, approved, pass_deferral, holds,
        mean_xg, mean_willingness);
    println!("[FC_Sim][ForwardShotBlindGateDiag] angle_below_8deg={} immediate_pressure_block={} other_blind={}",
        helper_diag::HOLD_BLIND_ANGLE.load(Relaxed),
        helper_diag::HOLD_BLIND_PRESSURE.load(Relaxed),
        helper_diag::HOLD_BLIND_OTHER.load(Relaxed));
    for row in helper_diag::HelperDiag::opportunity_band_summary() {
        println!("[FC_Sim][ForwardShotOpportunityBand] {}", row);
    }
    for trace in helper_diag::HelperDiag::opportunity_trace() {
        println!("[FC_Sim][ForwardShotOpportunityTrace] {}", trace);
    }
    const SHOT_FACTOR_NAMES: [&str; 31] = [
        "urge", "reach", "angle_quality", "lane", "poise", "boldness",
        "situational", "psychology", "final_appetite", "pressure_clarity",
        "corridor_clarity", "threshold", "population_quality", "match_standard",
        "keeper_standard", "defensive_quality", "target_size", "angle_term",
        "corridor", "clear_run", "pressure_lift", "discernment", "desire",
        "shot_history", "spread", "range_ease", "bar_shape", "bar_level",
        "bar_population", "bar_unfloored", "threshold_floor",
    ];
    const SHOT_DISTANCE_BANDS: [&str; 6] = [
        "under_48", "48_88", "88_132", "132_176", "176_240", "240_plus",
    ];
    let (factor_sums, factor_samples) = helper_diag::HelperDiag::factor_snapshot();
    for (factor_index, factor_name) in SHOT_FACTOR_NAMES.iter().enumerate() {
        for band in 0..SHOT_DISTANCE_BANDS.len() {
            let samples = factor_samples[band];
            let mean = if samples > 0 {
                factor_sums[factor_index][band] as f64 / 1_000_000.0 / samples as f64
            } else {
                0.0
            };
            println!("[FC_Sim][ForwardShotFactor] factor={} band={} samples={} mean={:.6}",
                factor_name, SHOT_DISTANCE_BANDS[band], samples, mean);
        }
    }
    println!("[FC_Sim][ForwardShotHoldSummary] final_hold={} team_gate={} player_gate={} beyond_range={} no_lane={} no_angle={} sampled_trace={}",
        helper_diag::FINAL_HOLD.load(Relaxed),
        helper_diag::HOLD_TEAM_GATE.load(Relaxed),
        helper_diag::HOLD_PLAYER_GATE.load(Relaxed),
        helper_diag::HOLD_FAR.load(Relaxed),
        helper_diag::HOLD_NO_LANE.load(Relaxed),
        helper_diag::HOLD_NO_ANGLE.load(Relaxed),
        helper_diag::HelperDiag::hold_trace_snapshot().len());
    for trace in helper_diag::HelperDiag::hold_trace_snapshot() {
        println!("[FC_Sim][ForwardShotHoldTrace] {}", trace);
    }
    println!("[FC_Sim][StandaloneForwardCensus] jobs={:?} runs={:?} requests={:?} approved={:?} taken={:?} refused={:?}",
        forward.job_ticks, forward.runs, forward.requests, forward.approved, forward.taken, forward.refused);
    println!("[FC_Sim][StandaloneDefenderChallengeDiag] observer_tackling_entries={} pressing_to_tackling={} jockeying_to_tackling={} tackling_process_entries={} block_attempts={} block_outcomes=[won,missed,foul]:{:?} recovery_attempts={} recovery_outcomes=[won,missed,foul]:{:?} challenge_goal_side={} challenge_speed_cmps_sum={}",
        defender.tackling_entries,
        defender.pressing_to_tackling,
        defender.jockeying_to_tackling,
        defender.tackling_process_entries,
        defender.challenges[0], defender.challenge_outcomes[0],
        defender.challenges[1], defender.challenge_outcomes[1],
        defender.challenge_goal_side, defender.challenge_speed_cmps);
    // Expanded Open Football defender census: expose the already-collected
    // position, assignment, movement and state data to standalone match logs.
    // Diagnostic-only: these counters do not participate in match decisions.
    println!("[FC_Sim][DefensiveAssignmentDiag] plan_ticks={} duty_rank=[press,cover,mark,hold_zone,no_plan]x[primary,cover,help,hold]={:?} assignment_state={:?} changes_out_of_possession={} changes_after_rank={} changes_after_duty={} changes_after_both={} press_hands={} cover_hands={} cover_to_press={}",
        defender.plan_ticks, defender.assignment, defender.assignment_state,
        defender.changes_out_of_possession, defender.changes_after_rank,
        defender.changes_after_duty, defender.changes_after_both,
        defender.press_hands, defender.cover_hands, defender.cover_to_press);
    println!("[FC_Sim][DefensiveLineMotionDiag] line_order=[centre_back,full_back,defensive_midfielder] live_dead_ticks={:?} path_mm={:?} speed_bands=[standing,to_2mps,to_4mps,to_5_5mps,above]={:?} sprints={:?}",
        defender.motion_ticks, defender.motion_path_mm, defender.motion_bands, defender.sprints);
    println!("[FC_Sim][DefenderStateOccupancyDiag] state_ticks={:?} state_ball_ticks={:?} state_speed_cmps={:?} phase_ticks=[relaxed,alert,on_job,in_duel,recovering,on_ball,other]={:?} dispatcher_forced_chases={} dispatcher_yielded_chases={} state_owned_chase_entries={:?} chase_yields_by_state={:?} door_situations=[licensed_carrier,loose_ball,high_ball,own_possession,carrier_in_area]={:?}",
        defender.state_ticks, defender.state_ball_ticks, defender.state_speed_cmps,
        defender.phase_ticks, defender.dispatcher_forced_chases, defender.dispatcher_yielded_chases,
        defender.chase_entries, defender.chase_reversed, defender.doors);
    println!("[FC_Sim][DefensiveShapeDiag] carrier_ticks=[outside_own_area,inside_own_area]={:?} crowded_ticks_2plus_engagers={:?} relaxed_alert_changes={} relaxed_alert_reversed={}",
        defender.carrier_ticks, defender.crowded_ticks,
        defender.relaxed_alert_changes, defender.relaxed_alert_reversed);
    println!("[FC_Sim][DefensiveTurnoverDiag] rule_order={:?} turnovers=[not_carried,carried]={:?} taker_role=[GK,DF,MF,FW]={:?} take_gap_mm={:?} take_credit=[tackle,interception,block,clearance,nothing]={:?}",
        open_football_core::defender_census::TakeRule::LABELS,
        defender.turnovers, defender.take_role, defender.take_gap_mm, defender.take_credit);
    println!("[FC_Sim][DefensiveDuelSpellDiag] spells={} pressing_ticks={} tackling_ticks={} spell_ends=[won,missed,foul,released,away,passed]={:?} challenge_kinds=[block,recovery]={:?} outcomes=[won,missed,foul]={:?}",
        defender.spells, defender.spell_pressing_ticks, defender.spell_tackling_ticks,
        defender.spell_ends, defender.challenges, defender.challenge_outcomes);
    println!("[FC_Sim][DefensiveAerialDiag] header_rules=[cross,aerial_duel,heading_shot,ownership_claim]={:?} header_state={:?} header_bookings=[clearance,shot,nothing,possession]={:?} flights_both={} heading_rolls={} heading_rerolls={}",
        defender.headers, defender.header_state, defender.header_booked,
        defender.flights_both, defender.heading_rolls, defender.heading_rerolls);
    Ok(())
}

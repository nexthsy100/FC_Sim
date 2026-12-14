use chrono::NaiveDate;
use fc_sim_native::build_kleague_squad;
use open_football_core::r#match::{CompetitionKind, FixtureContext, FootballEngine, MatchEngineConfig};
use open_football_core::{forward_census::ForwardCensus, helper_diag, MatchRuntime};

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let home_id = args.get(1).map(String::as_str).unwrap_or("SUWON_BLUEWINGS");
    let away_id = args.get(2).map(String::as_str).unwrap_or("FC_SEOUL");
    let fixture_id = args.get(3).map(String::as_str).unwrap_or("fc-sim-kleague-2027-data");

    let date = NaiveDate::from_ymd_opt(2027, 3, 1)
        .ok_or_else(|| String::from("Invalid fixture date"))?;
    let home = build_kleague_squad(home_id, 1, date)?;
    let away = build_kleague_squad(away_id, 2, date)?;
    let home_ids: std::collections::HashSet<u32> = home.main_squad.iter()
        .chain(home.substitutes.iter()).map(|player| player.id).collect();
    let away_ids: std::collections::HashSet<u32> = away.main_squad.iter()
        .chain(away.substitutes.iter()).map(|player| player.id).collect();

    let fixture = FixtureContext::new(fixture_id, date, CompetitionKind::Friendly, false);
    let mut config = MatchEngineConfig::for_fixture(&fixture, true);
    config.match_recordings = true;

    ForwardCensus::reset();
    helper_diag::HelperDiag::reset();
    let previous_events_mode = MatchRuntime::events_mode();
    MatchRuntime::set_events_mode(true);
    let result = FootballEngine::<840, 545>::play_with_config(home, away, config.clone());
    MatchRuntime::set_events_mode(previous_events_mode);

    let score = result.score.as_ref()
        .ok_or_else(|| String::from("Open Football returned no match score"))?;
    let mut home_shots = 0_u32;
    let mut home_on_target = 0_u32;
    let mut home_goals = 0_u32;
    let mut home_xg = 0.0_f32;
    let mut away_shots = 0_u32;
    let mut away_on_target = 0_u32;
    let mut away_goals = 0_u32;
    let mut away_xg = 0.0_f32;

    for (player_id, stats) in result.player_stats.iter() {
        if home_ids.contains(player_id) {
            home_shots += u32::from(stats.shots_total);
            home_on_target += u32::from(stats.shots_on_target);
            home_goals += u32::from(stats.goals);
            home_xg += stats.xg;
        } else if away_ids.contains(player_id) {
            away_shots += u32::from(stats.shots_total);
            away_on_target += u32::from(stats.shots_on_target);
            away_goals += u32::from(stats.goals);
            away_xg += stats.xg;
        }
    }

    let opportunity = helper_diag::HelperDiag::opportunity_summary();
    let forward = ForwardCensus::snapshot();
    println!("[FC_Sim][StandaloneMatchSetup] fixture_id={} seed={:?} date={} competition=Friendly recording=true field=840x545",
        fixture_id, config.seed, date);
    println!("[FC_Sim][StandaloneMatchSummary] home={} score={}-{} away={} duration_ms={} goals={} home_shots={} home_on_target={} home_goals={} home_xg={:.3} away_shots={} away_on_target={} away_goals={} away_xg={:.3}",
        home_id, score.home_team.get(), score.away_team.get(), away_id, result.match_time_ms,
        result.goal_timeline().len(), home_shots, home_on_target, home_goals, home_xg,
        away_shots, away_on_target, away_goals, away_xg);
    println!("[FC_Sim][StandaloneShotOpportunityDiag] unique_possessions={} better_placed_possessions={} shot_outcomes={} pass_outcomes={} tick_samples={}",
        opportunity[0], opportunity[1], opportunity[2], opportunity[3], opportunity[4]);
    println!("[FC_Sim][StandaloneForwardCensus] jobs={:?} runs={:?} requests={:?} approved={:?} taken={:?} refused={:?}",
        forward.job_ticks, forward.runs, forward.requests, forward.approved, forward.taken, forward.refused);
    Ok(())
}

//! The post-goal sequence, end to end: the ball crossing the line, the
//! netting taking it, the celebration playing out, and the restart putting
//! everything back exactly where the old instant reset put it.
//!
//! The bug these exist to pin down is a visual one — "the ball stops on the
//! goal line" — which means the assertions have to be about the ball's
//! POSITION over time rather than about the scoreline. A test that only
//! checked the score would have passed against the broken engine.
//!
//! The other half is calibration. The post-goal window is load-bearing (see
//! `MatchContext::dead_ball_until_ms`) and the celebration runs inside it, so
//! there are tests here for the two properties that keep it neutral: the
//! restart happens at the same instant and leaves the same state, and the
//! choreography draws nothing from the shared RNG stream.

#![cfg(test)]

use crate::Tactics;
use crate::club::player::builder::PlayerBuilder;
use crate::club::player::{PlayerPosition, PlayerPositions};
use crate::club::team::tactics::MatchTacticType;
use crate::r#match::MatchPlayer;
use crate::r#match::ball::events::GoalSide;
use crate::r#match::engine::ball::ball::net::GoalNet;
use crate::r#match::engine::goal::GoalSequence;
use crate::r#match::engine::result::Score;
use crate::r#match::engine::rng::MatchRng;
use crate::r#match::squad::squad::MatchSquad;
use crate::r#match::{
    MatchContext, MatchField, MatchPlayerCollection, PlayerSide, events::EventCollection,
};
use crate::shared::fullname::FullName;
use crate::{PersonAttributes, PlayerAttributes, PlayerPositionType, PlayerSkills};
use chrono::NaiveDate;
use nalgebra::Vector3;

const T442: [PlayerPositionType; 11] = [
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

/// Shared with `goal_clip_recording_tests`, which needs the same two sides to
/// play a whole match rather than a single goal.
pub(super) fn squad(team_id: u32, base_id: u32) -> MatchSquad {
    squad_in(team_id, base_id, MatchTacticType::T442, &T442)
}

pub(super) fn squad_in(
    team_id: u32,
    base_id: u32,
    tactic: MatchTacticType,
    positions: &[PlayerPositionType],
) -> MatchSquad {
    let birth = NaiveDate::from_ymd_opt(1998, 5, 1).unwrap();
    let main_squad = positions
        .iter()
        .enumerate()
        .map(|(index, position)| {
            let attributes = PlayerAttributes {
                condition: 9000,
                current_ability: 150,
                ..Default::default()
            };
            // A footballer, not a default-constructed struct: every
            // physical attribute the movement model reads is on the 1..20
            // scale it is specified on. `PlayerSkills::default()` leaves
            // them at 0.0, which is off the bottom of that scale — it made
            // the shared fixture the slowest, least explosive, least
            // durable body the engine can express, and coupled every test
            // that flies him to whatever weight the top-speed blend
            // happened to give `acceleration` and `agility`.
            let mut skills = PlayerSkills::default();
            skills.physical.pace = 14.0;
            skills.physical.acceleration = 14.0;
            skills.physical.agility = 14.0;
            skills.physical.stamina = 14.0;
            skills.physical.natural_fitness = 14.0;
            skills.physical.jumping = 14.0;
            let player = PlayerBuilder::new()
                .id(base_id + index as u32)
                .full_name(FullName::new(
                    "T".to_string(),
                    format!("P{}", base_id + index as u32),
                ))
                .birth_date(birth)
                .country_id(1)
                .attributes(PersonAttributes::default())
                .skills(skills)
                .positions(PlayerPositions {
                    positions: vec![PlayerPosition {
                        position: *position,
                        level: 18,
                    }],
                })
                .player_attributes(attributes)
                .build()
                .unwrap();
            MatchPlayer::from_player(team_id, &player, *position, false, None)
        })
        .collect();

    MatchSquad {
        team_id,
        team_name: format!("Team{team_id}"),
        tactics: Tactics::new(tactic),
        main_squad,
        substitutes: vec![],
        captain_id: None,
        vice_captain_id: None,
        penalty_taker_id: None,
        free_kick_taker_id: None,
        selection_omissions: vec![],
        overlooked: vec![],
        selection: Default::default(),
        coach_snapshot: None,
        coach_card: None,
        familiarity: None,
    }
}

/// Ten minutes in, which is where the tick counter has to be for the goal
/// to be given at all: `check_goal`'s shot-provenance test is a comparison
/// against `last_shot_struck_tick`, and at tick zero there is no way to say
/// "a shot was struck a moment ago".
const KICKOFF_MS: u64 = 10 * 60 * 1000;

fn kickoff() -> (MatchField, MatchContext) {
    let home = squad(1, 100);
    let away = squad(2, 200);
    let players = MatchPlayerCollection::from_squads(&home, &away);
    let field = MatchField::new(840, 545, home, away);
    let mut context = MatchContext::new(&field, players, Score::new(1, 2), false, false);
    context.total_match_time = KICKOFF_MS;
    // Match time and simulation time are separate clocks. A large match-time
    // value does not advance current_tick(); prime one real simulation tick so
    // last_shot_struck_tick is non-zero and the shot-provenance guard can see it.
    context.note_simulation_step();
    (field, context)
}

/// Drive the ball into the LEFT-hand goal as a shot from the Right side's
/// forward, and run the goal through the same path the engine does.
pub(super) fn score_at_the_home_end(field: &mut MatchField, context: &mut MatchContext) -> u32 {
    let shooter = field
        .players
        .iter()
        .find(|p| {
            p.side == Some(PlayerSide::Right)
                && !p.tactical_position.current_position.is_goalkeeper()
        })
        .map(|p| p.id)
        .expect("an away outfielder exists");

    // Put the scoring side where a side that has just scored actually is:
    // in the attacking half, having built an attack. Straight off the
    // kickoff formation they are all sixty metres from their own goal, which
    // is nobody's idea of the moment a goal goes in — and it is not the
    // layout the pile-on radius is written against.
    for player in field.players.iter_mut() {
        if player.side == Some(PlayerSide::Right)
            && !player.tactical_position.current_position.is_goalkeeper()
        {
            player.position.x *= 0.35;
        }
    }

    // `check_goal` refuses a ball that crosses the line with no shot behind
    // it (a stray pass is a goal kick, not a goal), so the shooter has to
    // have actually taken one.
    if let Some(player) = field.players.iter_mut().find(|p| p.id == shooter) {
        player.memory.shots_taken = 1;
        player.memory.last_shot_tick = context.current_tick();
    }
    field.ball.last_shot_struck_tick = context.current_tick();
    field.ball.previous_owner = Some(shooter);
    field.ball.current_owner = None;
    // A yard past the line, still travelling, low and central.
    field.ball.position = Vector3::new(-1.0, 545.0 / 2.0 + 6.0, 0.6);
    field.ball.velocity = Vector3::new(-2.2, 0.0, -0.01);

    let mut events = EventCollection::with_capacity(4);
    field.ball.check_goal(context, &mut events);
    assert!(field.ball.goal_scored, "the shot must be given as a goal");
    shooter
}

#[test]
fn a_goal_leaves_the_ball_in_the_net_not_on_the_line() {
    let (mut field, mut context) = kickoff();
    score_at_the_home_end(&mut field, &mut context);

    let state = field.ball.in_net.expect("the ball must be in the goal");
    assert_eq!(state.side, GoalSide::Home);
    assert!(!state.auto_goal, "an away forward scored at the home end");
    // The old behaviour: `check_goal` teleported the ball to the centre spot
    // on this very tick. Anything near the middle of the pitch is that bug.
    assert!(
        field.ball.position.x < 100.0,
        "the ball must still be at the goal, not back on the centre spot"
    );

    // Now let the netting have it.
    for _ in 0..400 {
        field.ball.tick_net(&context.goal_positions);
    }
    let depth = field
        .ball
        .net_depth(&context.goal_positions)
        .expect("still in the goal");
    assert!(
        depth > 0.0 && depth <= GoalNet::DEPTH + GoalNet::GIVE_BACK,
        "the ball must come to rest inside the goal, ended {depth:.2}u past the line"
    );
}

/// The ball crosses the goal line at `x` off `player`, who has had it long
/// enough to call it his: whether it is a goal, and an own goal.
fn in_off(field: &mut MatchField, context: &MatchContext, player: u32, x: f32) -> Option<bool> {
    field.ball.previous_owner = Some(player);
    field.ball.current_owner = None;
    field.ball.ownership_duration = 60;
    field.ball.position = Vector3::new(x, 545.0 / 2.0 + 6.0, 0.6);
    field.ball.velocity = Vector3::new(if x < 0.0 { -2.2 } else { 2.2 }, 0.0, -0.01);
    let mut events = EventCollection::with_capacity(4);
    field.ball.check_goal(context, &mut events);
    field.ball.in_net.map(|net| net.auto_goal)
}

fn home_player(field: &MatchField, position: PlayerPositionType) -> u32 {
    field
        .players
        .iter()
        .find(|p| p.team_id == 1 && p.tactical_position.current_position == position)
        .map(|p| p.id)
        .expect("the home side has the role")
}

#[test]
fn a_defender_who_turns_it_into_his_own_net_scores_an_own_goal() {
    let (mut field, context) = kickoff();
    let defender = home_player(&field, PlayerPositionType::DefenderCenterLeft);
    assert_eq!(in_off(&mut field, &context, defender, -1.0), Some(true));
}

#[test]
fn after_the_change_of_ends_an_own_goal_is_still_one_and_a_goal_still_a_goal() {
    let (mut field, mut context) = kickoff();
    field.swap_squads();
    context.players.change_ends();
    let defender = home_player(&field, PlayerPositionType::DefenderCenterLeft);
    assert_eq!(in_off(&mut field, &context, defender, 841.0), Some(true));

    let (mut field, mut context) = kickoff();
    field.swap_squads();
    context.players.change_ends();
    let forward = home_player(&field, PlayerPositionType::ForwardLeft);
    field.ball.last_shot_struck_tick = context.current_tick();
    assert_eq!(in_off(&mut field, &context, forward, -1.0), Some(false));
}

#[test]
fn a_goal_restarts_immediately_on_the_same_event() {
    let (mut field, mut context) = kickoff();
    score_at_the_home_end(&mut field, &mut context);
    GoalSequence::handle_reset(&mut field, &mut context);

    assert_eq!(context.dead_ball_until_ms, context.total_match_time);
    assert!(context.goal_celebration.is_none());
    assert!(field.ball.in_net.is_none());
    assert!(!field.ball.goal_scored);
    assert!(
        (field.ball.position.x - 420.0).abs() < 1.0
            && (field.ball.position.y - 272.5).abs() < 1.0,
        "the ball must be on the centre spot immediately: {:?}",
        field.ball.position
    );

    let kicker = field
        .ball
        .current_owner
        .and_then(|id| field.players.iter().find(|p| p.id == id))
        .expect("the conceding side has an immediate kickoff taker");
    assert_eq!(kicker.side, Some(PlayerSide::Left));
    assert_eq!(field.ball.kickoff_taker, Some(kicker.id));
    assert_eq!(field.ball.velocity, Vector3::zeros());
    for player in &field.players {
        assert_eq!(player.height, 0.0, "nobody restarts mid-leap");
    }
}

#[test]
fn immediate_goal_restart_preserves_the_match_rng_stream() {
    const SEED: u64 = 0xC0FFEE;
    let (mut field, mut context) = kickoff();
    context.rng = MatchRng::from_seed(SEED);
    score_at_the_home_end(&mut field, &mut context);

    GoalSequence::handle_reset(&mut field, &mut context);
    let after: Vec<u32> = (0..16).map(|_| context.rng.unit_f32().to_bits()).collect();

    // Keep the one historical draw so all later calibrated rolls remain
    // on the same deterministic RNG stream despite removing the delay.
    let reference = MatchRng::from_seed(SEED);
    reference.range_u64(45, 75);
    let expected: Vec<u32> = (0..16).map(|_| reference.unit_f32().to_bits()).collect();
    assert_eq!(after, expected);
}

#[test]
fn a_goal_at_the_whistle_restarts_cleanly_without_a_pending_cutscene() {
    let (mut field, mut context) = kickoff();
    score_at_the_home_end(&mut field, &mut context);
    GoalSequence::handle_reset(&mut field, &mut context);

    assert!(context.goal_celebration.is_none());
    assert!(field.ball.in_net.is_none());
    assert!((field.ball.position.x - 420.0).abs() < 1.0);

    GoalSequence::finish(&mut field, &mut context);
    assert!(context.goal_celebration.is_none());
    assert!(field.ball.in_net.is_none());
    assert!((field.ball.position.x - 420.0).abs() < 1.0);
}

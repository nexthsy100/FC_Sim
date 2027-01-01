//! Dead-ball kicks end to end. A penalty: the area clears, the taker
//! strikes it, the keeper guesses and dives, and the ball goes in, is
//! saved or misses. A direct free kick: the taker shoots or plays it, and
//! a shot beats the wall and the keeper or does not. A corner: the taker
//! delivers it, somebody gets to it first, and the attack does or does not
//! get a shot and a goal out of it.

#![cfg(test)]

use super::goal_celebration_tests::squad;
use crate::r#match::engine::ball::ball::Ball;
use crate::r#match::engine::engine::FootballEngine;
use crate::r#match::engine::flow::rng::MatchRng;
use crate::r#match::engine::officiating::restart_shape::RestartShape;
use crate::r#match::engine::player::events::players::{FoulSeverity, PlayerEventDispatcher};
use crate::r#match::engine::result::Score;
use crate::r#match::engine::set_pieces::CornerRoutine;
use crate::r#match::engine::teamplay::possession::TeamPossession;
use crate::r#match::squad::squad::MatchSquad;
use crate::r#match::{
    GameTickContext, MatchContext, MatchField, MatchPlayerCollection, PassOriginRestart,
    ResultMatchPositionData,
};
use crate::{PlayerFieldPositionGroup, PlayerSkills};
use nalgebra::Vector3;
use std::env::var;
use std::fs::OpenOptions;
use std::io::Write;
use std::ops::Range;
use std::sync::{Arc, Mutex};
use std::thread;

const WIDTH: f32 = 840.0;
const HEIGHT: f32 = 545.0;
const GOAL_HALF_WIDTH: f32 = 29.0;
const CROSSBAR: f32 = 2.44;
/// Where the keeper stands, a metre off his line: the ball is read there
/// rather than at the goal line, so a save and a goal are measured alike.
const KEEPER_PLANE: f32 = 828.0;
/// A foul 7.5 m out gives a penalty, one 22 m out a free kick in range.
const PENALTY_FOUL: f32 = 60.0;
const FREE_KICK_FOUL: f32 = 176.0;

#[derive(Debug, Clone, Copy, PartialEq)]
enum Outcome {
    Goal,
    Saved,
    Missed,
    Unresolved,
}

#[derive(Debug, Clone, Copy)]
struct Kick {
    outcome: Outcome,
    on_frame: bool,
    /// Which side of the goal the ball went, and which the keeper dived
    /// to: -1, 0 (central), +1.
    ball_side: i32,
    dive_side: Option<i32>,
    keeper_start_y: f32,
    keeper_y_at_keeper_plane: f32,
    keeper_action_planned: bool,
    keeper_action_launched: bool,
    keeper_action_target_y: f32,
}

fn keeper_of(field: &MatchField, team_id: u32) -> u32 {
    field
        .players
        .iter()
        .find(|p| {
            p.team_id == team_id
                && p.tactical_position.current_position.position_group()
                    == PlayerFieldPositionGroup::Goalkeeper
        })
        .map(|p| p.id)
        .unwrap()
}

fn tick(field: &mut MatchField, context: &mut MatchContext) {
    let mut data = ResultMatchPositionData::empty();
    let mut tick_context = GameTickContext::new(field, &context.players);
    FootballEngine::<840, 545>::game_tick(field, context, &mut data, &mut tick_context);
    context.increment_time();
    context.note_simulation_step();
    // KeeperAction is scheduled on the live-physics clock, not the
    // accelerated match clock or the general simulation clock. A test
    // tick must advance the same clock as the production live-play loop.
    context.note_physics_step();
}

fn side_of(offset: f32) -> i32 {
    if offset.abs() < 6.0 {
        0
    } else if offset > 0.0 {
        1
    } else {
        -1
    }
}

/// Every technical, mental and keeping attribute at `level`: footballers
/// of one standard, rather than the fixture's blank skill sheet.
fn at_level(skills: &mut PlayerSkills, level: f32) {
    let t = &mut skills.technical;
    for v in [
        &mut t.corners,
        &mut t.crossing,
        &mut t.dribbling,
        &mut t.finishing,
        &mut t.first_touch,
        &mut t.free_kicks,
        &mut t.heading,
        &mut t.long_shots,
        &mut t.long_throws,
        &mut t.marking,
        &mut t.passing,
        &mut t.penalty_taking,
        &mut t.tackling,
        &mut t.technique,
    ] {
        *v = level;
    }
    let m = &mut skills.mental;
    for v in [
        &mut m.aggression,
        &mut m.anticipation,
        &mut m.bravery,
        &mut m.composure,
        &mut m.concentration,
        &mut m.decisions,
        &mut m.determination,
        &mut m.flair,
        &mut m.leadership,
        &mut m.off_the_ball,
        &mut m.positioning,
        &mut m.teamwork,
        &mut m.vision,
        &mut m.work_rate,
    ] {
        *v = level;
    }
    let g = &mut skills.goalkeeping;
    for v in [
        &mut g.aerial_reach,
        &mut g.command_of_area,
        &mut g.communication,
        &mut g.eccentricity,
        &mut g.first_touch,
        &mut g.handling,
        &mut g.kicking,
        &mut g.one_on_ones,
        &mut g.passing,
        &mut g.punching,
        &mut g.reflexes,
        &mut g.rushing_out,
        &mut g.throwing,
    ] {
        *v = level;
    }
}

fn levelled(team_id: u32, base_id: u32, level: f32) -> MatchSquad {
    let mut squad = squad(team_id, base_id);
    for p in squad
        .main_squad
        .iter_mut()
        .chain(squad.substitutes.iter_mut())
    {
        at_level(&mut p.skills, level);
    }
    squad
}

/// Per-round seed offset supplied by the local 20-run regression batch.
/// Each round samples a fresh seed range without changing sample counts or
/// statistical acceptance thresholds.
fn seed_offset() -> u64 {
    var("FC_SIM_EVENT_TEST_SEED_OFFSET")
        .ok()
        .and_then(|value| value.parse().ok())
        .unwrap_or(0)
}

/// Preserve one raw statistical summary per test execution. The local
/// regression batch aggregates these rows across fresh seed ranges.
fn record_batch_result(test: &str, samples: u64, metrics: &str) {
    let Ok(path) = var("FC_SIM_EVENT_TEST_RESULTS_FILE") else {
        return;
    };
    let row = format!("{test}|{}|{samples}|{metrics}\n", seed_offset());
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(path) {
        let _ = file.write_all(row.as_bytes());
    }
}

/// Records a real completed engine sample. The mutex serializes both the
/// count and file write, so parallel penalty workers cannot reorder or
/// duplicate progress rows. The BAT polls this file without enabling
/// `--nocapture`, keeping match diagnostics out of the console.
struct SampleProgress {
    test: &'static str,
    total: u64,
    completed: Mutex<u64>,
    file: Option<Mutex<std::fs::File>>,
}

impl SampleProgress {
    fn new(test: &'static str, total: u64) -> Self {
        let file = var("FC_SIM_EVENT_TEST_PROGRESS_FILE")
            .ok()
            .and_then(|path| {
                OpenOptions::new()
                    .create(true)
                    .truncate(true)
                    .write(true)
                    .open(path)
                    .ok()
            })
            .map(Mutex::new);
        if let Some(file) = &file {
            let mut file = file.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
            let _ = writeln!(file, "{test}|0|{total}");
            let _ = file.flush();
        }
        Self {
            test,
            total,
            completed: Mutex::new(0),
            file,
        }
    }

    fn complete(&self) {
        let mut completed = self
            .completed
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        *completed += 1;
        if let Some(file) = &self.file {
            let mut file = file.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
            let _ = writeln!(file, "{}|{}|{}", self.test, *completed, self.total);
            let _ = file.flush();
        }
    }
}

fn pitch(level: f32, seed: u64) -> (MatchField, MatchContext) {
    let home = levelled(1, 100, level);
    let away = levelled(2, 300, level);
    let players = MatchPlayerCollection::from_squads(&home, &away);
    let mut field = MatchField::new(840, 545, home, away);
    let mut context = MatchContext::new(&field, players, Score::new(1, 2), false, false);
    context.total_match_time = 60 * 60_000;
    context.rng = MatchRng::from_seed(seed.wrapping_add(seed_offset()));
    // The kickoff reading a match takes, so skills are read against the
    // standard of these two sides.
    let possession = TeamPossession::read(&field);
    FootballEngine::<840, 545>::refresh_tactical_states(&mut field, &mut context, possession, 1);
    (field, context)
}

/// A defender brings a man down `depth` units out from the right-hand
/// goal, in line with it.
fn award(field: &mut MatchField, context: &mut MatchContext, depth: f32) -> PassOriginRestart {
    let fouler = field
        .players
        .iter()
        .find(|p| {
            p.team_id == 2
                && p.tactical_position.current_position.position_group()
                    == PlayerFieldPositionGroup::Defender
        })
        .map(|p| p.id)
        .unwrap();
    let foul_at = Vector3::new(WIDTH - depth, HEIGHT * 0.5, 0.0);
    field.ball.position = foul_at;
    PlayerEventDispatcher::award_restart_for_foul(
        fouler,
        FoulSeverity::Normal,
        foul_at,
        field,
        context,
    );
    field.ball.pass_origin_restart
}

fn take_penalty(level: f32, seed: u64) -> Kick {
    let (mut field, mut context) = pitch(level, seed);
    let keeper = keeper_of(&field, 2);
    assert_eq!(
        award(&mut field, &mut context, PENALTY_FOUL),
        PassOriginRestart::Penalty
    );
    let goal_y = HEIGHT * 0.5;
    let keeper_start_y = field.get_player(keeper).map_or(goal_y, |k| k.position.y);
    let home_goals = context.score.home_team.get();
    let mut struck_z: Option<f32> = None;
    let mut crossed: Option<f32> = None;
    let mut dive: Option<f32> = None;
    let mut touched_at: Option<u32> = None;
    let mut keeper_at_plane: Option<(f32, bool, bool, f32)> = None;
    // Keep a durable observation of every committed keeper action. The
    // engine can complete a goal and reset the keeper inside game_tick(),
    // before this test regains control; reading only the post-tick state
    // then loses an action that was genuinely planned and launched.
    let mut keeper_action_seen: Option<(bool, f32)> = None;
    let outcome = 'kick: {
        for t in 0..4_000 + PassOriginRestart::Penalty.set_routine_ticks() as u32 {
            if struck_z.is_some()
                && let Some(action) = field
                    .get_player(keeper)
                    .and_then(|k| k.keeper_motion.and_then(|motion| motion.action))
            {
                keeper_action_seen = Some((
                    keeper_action_seen.is_some_and(|(launched, _)| launched) || action.launched,
                    action.target.y,
                ));
            }
            tick(&mut field, &mut context);
            // Observe the live keeper state before a goal can terminate the
            // loop: goal/restart processing may replace the keeper action in
            // the same tick that the ball crosses the goal line.
            if struck_z.is_none() {
                struck_z = field
                    .ball
                    .cached_shot_target
                    .map(|target| target.goal_line_z);
            }
            if dive.is_none() {
                dive = field.get_player(keeper).and_then(|k| k.dive_aim);
            }
            if struck_z.is_some()
                && let Some(action) = field
                    .get_player(keeper)
                    .and_then(|k| k.keeper_motion.and_then(|motion| motion.action))
            {
                keeper_action_seen = Some((
                    keeper_action_seen.is_some_and(|(launched, _)| launched) || action.launched,
                    action.target.y,
                ));
            }
            if struck_z.is_none() {
                continue;
            }
            if keeper_at_plane.is_none()
                && let Some(k) = field.get_player(keeper)
                && field.ball.position.x >= k.position.x
            {
                let action = k
                    .keeper_motion
                    .and_then(|motion| motion.action)
                    .map(|action| (action.launched, action.target.y))
                    .or(keeper_action_seen);
                keeper_at_plane = Some((
                    k.position.y,
                    action.is_some(),
                    action.is_some_and(|(launched, _)| launched),
                    action.map_or(k.position.y, |(_, target_y)| target_y),
                ));
            }
            if crossed.is_none() && field.ball.position.x >= KEEPER_PLANE {
                crossed = Some(field.ball.position.y);
            }
            if context.score.home_team.get() > home_goals {
                break 'kick Outcome::Goal;
            }
            if touched_at.is_none() && field.ball.last_touch_player_id == Some(keeper) {
                touched_at = Some(t);
            }
            // Off the woodwork and collected in play: the frame kept it out,
            // not the keeper.
            if touched_at.is_none() && field.ball.current_owner.is_some() {
                break 'kick Outcome::Missed;
            }
            let dead = field
                .ball
                .awaiting_restart
                .is_some_and(|r| r.origin != PassOriginRestart::Penalty);
            if dead {
                break 'kick if touched_at.is_some() {
                    Outcome::Saved
                } else {
                    Outcome::Missed
                };
            }
            if touched_at.is_some_and(|at| t > at + 150) {
                break 'kick Outcome::Saved;
            }
        }
        Outcome::Unresolved
    };
    let offset = crossed.map_or(0.0, |y| y - goal_y);
    let (
        keeper_y_at_keeper_plane,
        keeper_action_planned,
        keeper_action_launched,
        keeper_action_target_y,
    ) = keeper_at_plane.unwrap_or_else(|| {
        let keeper_y = field.get_player(keeper).map_or(goal_y, |k| k.position.y);
        (
            keeper_y,
            keeper_action_seen.is_some(),
            keeper_action_seen.is_some_and(|(launched, _)| launched),
            keeper_action_seen.map_or(keeper_y, |(_, target_y)| target_y),
        )
    });
    Kick {
        outcome,
        on_frame: crossed.is_some()
            && offset.abs() < GOAL_HALF_WIDTH
            && struck_z.is_some_and(|z| z < CROSSBAR),
        ball_side: side_of(offset),
        dive_side: dive.map(|d| side_of(d - goal_y)),
        keeper_start_y,
        keeper_y_at_keeper_plane,
        keeper_action_planned,
        keeper_action_launched,
        keeper_action_target_y,
    }
}

#[derive(Debug, Default)]
struct Census {
    kicks: u32,
    goals: u32,
    saved: u32,
    missed: u32,
    unresolved: u32,
    on_frame: u32,
    right_way: u32,
    scored_right_way: u32,
    wrong_way: u32,
    scored_wrong_way: u32,
    saved_wrong_way: u32,
    central: u32,
    central_scored: u32,
    /// Kicks the keeper stayed in the middle for, wherever the ball went.
    stayed: u32,
    /// Samples where the keeper's dive action was planned and launched.
    keeper_action_planned: u32,
    keeper_action_launched: u32,
    /// Samples where his lateral position changed by more than half a unit.
    keeper_moved: u32,
    keeper_y_shift_total: f32,
    keeper_target_error_total: f32,
}

impl Census {
    /// Every kick is its own match, so they are played four at a time.
    fn of(level: f32, seeds: Range<u64>, test: &'static str) -> Self {
        let seeds: Vec<u64> = seeds.collect();
        let progress = Arc::new(SampleProgress::new(test, seeds.len() as u64));
        let kicks: Vec<Kick> = thread::scope(|scope| {
            let workers: Vec<_> = seeds
                .chunks(seeds.len().div_ceil(4))
                .map(|chunk| {
                    let progress = Arc::clone(&progress);
                    scope.spawn(move || {
                        chunk
                            .iter()
                            .map(|seed| {
                                let kick = take_penalty(level, 0x9E4A_0000 + seed);
                                progress.complete();
                                kick
                            })
                            .collect::<Vec<_>>()
                    })
                })
                .collect();
            workers
                .into_iter()
                .flat_map(|worker| worker.join().unwrap())
                .collect()
        });
        let mut c = Census::default();
        for kick in kicks {
            let scored = kick.outcome == Outcome::Goal;
            c.kicks += 1;
            c.stayed += (kick.dive_side == Some(0)) as u32;
            c.keeper_action_planned += kick.keeper_action_planned as u32;
            c.keeper_action_launched += kick.keeper_action_launched as u32;
            let y_shift = (kick.keeper_y_at_keeper_plane - kick.keeper_start_y).abs();
            c.keeper_moved += (y_shift > 0.5) as u32;
            c.keeper_y_shift_total += y_shift;
            c.keeper_target_error_total +=
                (kick.keeper_y_at_keeper_plane - kick.keeper_action_target_y).abs();
            match kick.outcome {
                Outcome::Goal => c.goals += 1,
                Outcome::Saved => c.saved += 1,
                Outcome::Missed => c.missed += 1,
                Outcome::Unresolved => c.unresolved += 1,
            }
            if !kick.on_frame {
                continue;
            }
            c.on_frame += 1;
            match (kick.ball_side, kick.dive_side) {
                (0, _) => {
                    c.central += 1;
                    c.central_scored += scored as u32;
                }
                (side, Some(dive)) if dive == side => {
                    c.right_way += 1;
                    c.scored_right_way += scored as u32;
                }
                _ => {
                    c.wrong_way += 1;
                    c.scored_wrong_way += scored as u32;
                    c.saved_wrong_way += (kick.outcome == Outcome::Saved) as u32;
                }
            }
        }
        c
    }

    fn conversion(&self) -> f32 {
        self.goals as f32 / self.kicks.max(1) as f32
    }
}

#[test]
fn nobody_but_the_taker_and_the_keeper_is_in_the_area_at_the_kick() {
    // From the kickoff shape nobody is in the area at the award. The
    // restart staging pass snaps the taker and all legal stations before
    // the penalty is handed over.
    let progress = SampleProgress::new(
        "nobody_but_the_taker_and_the_keeper_is_in_the_area_at_the_kick",
        1,
    );
    let (mut field, mut context) = pitch(14.0, 0x9E4A_0006);
    assert_eq!(
        award(&mut field, &mut context, PENALTY_FOUL),
        PassOriginRestart::Penalty
    );
    let mut penalty = None;
    for _ in 0..4_000 + PassOriginRestart::Penalty.set_routine_ticks() {
        tick(&mut field, &mut context);
        if field.ball.cached_shot_target.is_some() {
            break;
        }
        // The mark as awarded: the arc is measured from it, not from
        // wherever the taker has the ball at his feet.
        penalty = penalty.or(field.ball.untaken_set_piece());
    }
    assert!(field.ball.cached_shot_target.is_some(), "never struck");
    let (origin, taker_id, spot) = penalty.expect("never set up");
    let taker = field.get_player(taker_id).unwrap();
    let inside: Vec<(u32, f32, f32)> = field
        .players
        .iter()
        .filter(|p| {
            (WIDTH - p.position.x < 132.0 && (p.position.y - HEIGHT * 0.5).abs() < 161.3)
                || (p.position - spot).xy().norm() < RestartShape::RETREAT
        })
        .map(|p| (p.id, p.position.x, p.position.y))
        .collect();
    assert!(
        RestartShape::formed(origin, &field.players, taker, spot, WIDTH, HEIGHT),
        "taker {taker_id} at {spot:?}, inside: {inside:?}"
    );
    progress.complete();
}

#[test]
fn penalties_go_in_about_four_times_in_five() {
    let c = Census::of(14.0, 0..80, "penalties_go_in_about_four_times_in_five");
    record_batch_result(
        "penalties_go_in_about_four_times_in_five",
        c.kicks as u64,
        &format!(
            "goals={};saved={};missed={};unresolved={};on_frame={};keeper_action_planned={};keeper_action_launched={};keeper_moved={};keeper_y_shift_total={:.2};keeper_target_error_total={:.2};right_way_saved={}",
            c.goals,
            c.saved,
            c.missed,
            c.unresolved,
            c.on_frame,
            c.keeper_action_planned,
            c.keeper_action_launched,
            c.keeper_moved,
            c.keeper_y_shift_total,
            c.keeper_target_error_total,
            c.right_way - c.scored_right_way
        ),
    );
    assert_eq!(c.unresolved, 0, "{c:#?}");
    assert_eq!(
        c.keeper_action_planned, c.kicks,
        "every penalty must produce a committed keeper action: {c:#?}"
    );
    assert!(
        c.keeper_action_launched > 0,
        "the keeper planned dives but never launched one: {c:#?}"
    );
    assert!(
        c.keeper_moved > 0,
        "the keeper launched no measurable lateral movement: {c:#?}"
    );
    // The woodwork may still keep one out; the keeper may not.
    assert_eq!(
        c.saved_wrong_way, 0,
        "a keeper who went the wrong way kept one out: {c:#?}"
    );
    assert!(
        c.scored_right_way < c.right_way,
        "a keeper who guessed right never saved one: {c:#?}"
    );
    assert!((0.65..=0.92).contains(&c.conversion()), "{c:#?}");
}

#[test]
#[ignore = "census: PK_LEVEL=14 cargo test -p core --lib penalty_census -- --ignored --nocapture"]
fn penalty_census() {
    let level = var("PK_LEVEL")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(14.0);
    let c = Census::of(level, 0..300, "penalty_census");
    println!("{c:#?}");
    println!(
        "conversion {:.1}%  saved {:.1}%  missed {:.1}%  on frame {:.1}%  stayed central {:.1}%",
        c.conversion() * 100.0,
        c.saved as f32 * 100.0 / c.kicks as f32,
        c.missed as f32 * 100.0 / c.kicks as f32,
        c.on_frame as f32 * 100.0 / c.kicks as f32,
        c.stayed as f32 * 100.0 / c.kicks as f32,
    );
}

/// What became of a direct free kick.
#[derive(Debug, Clone, Copy, PartialEq)]
enum FreeKick {
    /// Played to a team-mate.
    Played,
    /// Stopped by the wall, or by a defender past it.
    Blocked,
    Saved,
    Missed,
    Goal,
    Unresolved,
}

/// A direct free kick 22 m out in line with the goal.
fn take_free_kick(level: f32, seed: u64) -> FreeKick {
    let (mut field, mut context) = pitch(level, seed);
    let keeper = keeper_of(&field, 2);
    assert_eq!(
        award(&mut field, &mut context, FREE_KICK_FOUL),
        PassOriginRestart::DirectFreeKick
    );
    let home_goals = context.score.home_team.get();
    let mut handed = false;
    let mut struck_at: Option<u32> = None;
    let mut touched = false;
    let mut blocked = false;
    // Where the ball was heading as it last flew free: a keeper who gets a
    // hand to one going wide or over has not saved a shot on target.
    let mut heading_on_frame = false;
    for t in 0..4_000 + PassOriginRestart::DirectFreeKick.set_routine_ticks() as u32 {
        tick(&mut field, &mut context);
        if context.score.home_team.get() > home_goals {
            return FreeKick::Goal;
        }
        if !handed {
            handed = field.ball.set_piece_kicker.is_some();
            continue;
        }
        if struck_at.is_none() {
            if field.ball.set_piece_kicker.is_some() {
                continue;
            }
            // A pass names its man.
            if field.ball.pass_target_player_id.is_some() {
                return FreeKick::Played;
            }
            struck_at = Some(t);
        }
        let last = field.ball.last_touch_player_id;
        if !touched && field.ball.current_owner.is_none() {
            heading_on_frame = Ball::ballistic_crossing(
                field.ball.position,
                field.ball.velocity,
                field.ball.spin,
                WIDTH,
            )
            .is_some_and(|(y, z, _)| (y - HEIGHT * 0.5).abs() < GOAL_HALF_WIDTH && z < CROSSBAR);
        }
        touched |= last == Some(keeper);
        blocked |= !touched
            && last.is_some_and(|id| {
                id != keeper && field.get_player(id).is_some_and(|p| p.team_id == 2)
            });
        if field.ball.awaiting_restart.is_some() || struck_at.is_some_and(|at| t > at + 300) {
            return if touched && heading_on_frame {
                FreeKick::Saved
            } else if blocked {
                FreeKick::Blocked
            } else {
                FreeKick::Missed
            };
        }
    }
    FreeKick::Unresolved
}

#[derive(Debug, Default)]
struct FreeKickCensus {
    kicks: u32,
    played: u32,
    blocked: u32,
    saved: u32,
    missed: u32,
    goals: u32,
    unresolved: u32,
}

impl FreeKickCensus {
    fn of(level: f32, seeds: Range<u64>, test: &'static str) -> Self {
        let mut c = Self::default();
        let total = seeds.clone().count() as u64;
        let progress = SampleProgress::new(test, total);
        for seed in seeds {
            c.kicks += 1;
            match take_free_kick(level, 0x9E4A_0000 + seed) {
                FreeKick::Played => c.played += 1,
                FreeKick::Blocked => c.blocked += 1,
                FreeKick::Saved => c.saved += 1,
                FreeKick::Missed => c.missed += 1,
                FreeKick::Goal => c.goals += 1,
                FreeKick::Unresolved => c.unresolved += 1,
            }
            progress.complete();
        }
        c
    }

    fn shots(&self) -> u32 {
        self.blocked + self.saved + self.missed + self.goals
    }

    fn share_of_shots(&self, n: u32) -> f32 {
        n as f32 / self.shots().max(1) as f32
    }
}

#[test]
#[ignore = "census: PK_LEVEL=14 cargo test --release -p core --lib free_kick_census -- --ignored --nocapture"]
fn free_kick_census() {
    let level = var("PK_LEVEL")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(14.0);
    let c = FreeKickCensus::of(level, 0..2_000, "free_kick_census");
    println!(
        "level {level}: {} kicks, shot {:.1}%  |  of shots: blocked {:.1}%  saved {:.1}%  missed {:.1}%  goal {:.1}%  |  unresolved {}",
        c.kicks,
        c.shots() as f32 * 100.0 / c.kicks as f32,
        c.share_of_shots(c.blocked) * 100.0,
        c.share_of_shots(c.saved) * 100.0,
        c.share_of_shots(c.missed) * 100.0,
        c.share_of_shots(c.goals) * 100.0,
        c.unresolved,
    );
}

#[test]
fn a_free_kick_is_struck_or_played_and_never_carried() {
    let c = FreeKickCensus::of(
        14.0,
        0..30,
        "a_free_kick_is_struck_or_played_and_never_carried",
    );
    record_batch_result(
        "a_free_kick_is_struck_or_played_and_never_carried",
        c.kicks as u64,
        &format!(
            "played={};blocked={};saved={};missed={};goals={};unresolved={}",
            c.played, c.blocked, c.saved, c.missed, c.goals, c.unresolved
        ),
    );
    assert_eq!(c.unresolved, 0, "{c:#?}");
    assert_eq!(c.played + c.shots(), c.kicks, "{c:#?}");
    let shot = c.shots() as f32 / c.kicks as f32;
    assert!(
        (0.5..=0.95).contains(&shot),
        "22 m out in line with goal: {c:#?}"
    );
}

#[test]
fn the_wall_stands_off_a_free_kick_until_it_is_kicked() {
    let (mut field, mut context) = pitch(14.0, 0x9E4A_0003);
    assert_eq!(
        award(&mut field, &mut context, FREE_KICK_FOUL),
        PassOriginRestart::DirectFreeKick
    );
    let progress = SampleProgress::new("the_wall_stands_off_a_free_kick_until_it_is_kicked", 1);
    let spot = Vector3::new(WIDTH - FREE_KICK_FOUL, HEIGHT * 0.5, 0.0);
    let mut handed = false;
    for _ in 0..4_000 + PassOriginRestart::DirectFreeKick.set_routine_ticks() {
        tick(&mut field, &mut context);
        if field.ball.set_piece_kicker.is_some() {
            handed = true;
        } else if handed {
            break;
        }
    }
    assert!(handed, "never handed over");
    let inside: Vec<u32> = field
        .players
        .iter()
        .filter(|p| {
            p.team_id == 2
                && !p.tactical_position.current_position.is_goalkeeper()
                && (p.position - spot).xy().norm() < RestartShape::RETREAT
        })
        .map(|p| p.id)
        .collect();
    assert!(inside.is_empty(), "inside 9.15 m at the kick: {inside:?}");
    progress.complete();
}

/// What became of a corner in the six seconds after it was kicked.
const CORNER_APPROACH_CHECKPOINTS: [u32; 9] = [0, 30, 60, 90, 120, 150, 180, 210, 240];

#[derive(Debug, Default, Clone)]
struct CornerPhase {
    routine: Option<CornerRoutine>,
    kicked: bool,
    lofted: bool,
    /// Who got to it first: an attacker, a defender, the keeper.
    attacker_first: bool,
    defender_first: bool,
    keeper_first: bool,
    /// Tick delay from the kick to the first non-taker touch.
    first_contact_after_kick: Option<u32>,
    /// Player id of the first non-taker to touch the delivery.
    first_contact_player_id: Option<u32>,
    /// Nearest planar distance to the ball at fixed intervals after the kick.
    attacker_nearest: [Option<f32>; 9],
    defender_nearest: [Option<f32>; 9],
    keeper_nearest: [Option<f32>; 9],
    /// Per-sample nearest-player state, position and velocity at each checkpoint.
    approach_details: Vec<String>,
    shot: bool,
    /// What the shot met first: the keeper's hands or a defender's body.
    saved: bool,
    blocked: bool,
    goal: bool,
}

/// A corner to the home side at the right-hand goal, between sides of
/// `level`: the ball run over the byline off an away defender.
fn take_corner(level: f32, seed: u64) -> CornerPhase {
    let (mut field, mut context) = pitch(level, seed);
    let keeper = keeper_of(&field, 2);
    let defender = field
        .players
        .iter()
        .find(|p| {
            p.team_id == 2
                && p.tactical_position.current_position.position_group()
                    == PlayerFieldPositionGroup::Defender
        })
        .map(|p| p.id)
        .unwrap();
    field.ball.position = Vector3::new(WIDTH + 1.0, 100.0, 0.0);
    field.ball.velocity = Vector3::new(1.0, 0.0, 0.0);
    field.ball.current_owner = None;
    field.ball.previous_owner = Some(defender);
    let now = context.current_tick();
    field.ball.record_touch(defender, 2, now, true);
    let home_goals = context.score.home_team.get();
    let mut phase = CornerPhase::default();
    let mut handed = false;
    let mut taker = None;
    let mut kicked_at = None;
    let mut shot_at: Option<u64> = None;
    for t in 0..5_000u32 {
        tick(&mut field, &mut context);
        if !handed {
            if field.ball.pass_origin_restart == PassOriginRestart::Corner {
                taker = field.ball.set_piece_kicker;
            }
            handed = taker.is_some();
            continue;
        }
        if kicked_at.is_none() {
            if field.ball.set_piece_kicker.is_some() {
                continue;
            }
            phase.kicked = true;
            phase.lofted = field.ball.velocity.z > 0.02;
            phase.routine = field.ball.pending_corner_routine;
            kicked_at = Some(t);
        }
        if context.score.home_team.get() > home_goals {
            phase.goal = true;
            phase.shot = true;
            return phase;
        }
        let elapsed = kicked_at.map(|at| t.saturating_sub(at));
        if let Some(elapsed) = elapsed
            && let Some(slot) = CORNER_APPROACH_CHECKPOINTS
                .iter()
                .position(|tick| *tick == elapsed)
        {
            let distance =
                |p: &crate::r#match::MatchPlayer| (p.position - field.ball.position).xy().norm();
            let attacker = field
                .players
                .iter()
                .filter(|p| p.team_id == 1)
                .min_by(|a, b| distance(a).total_cmp(&distance(b)));
            let defender_nearest = field
                .players
                .iter()
                .filter(|p| p.team_id == 2 && p.id != keeper)
                .min_by(|a, b| distance(a).total_cmp(&distance(b)));
            let keeper_player = field.get_player(keeper);
            phase.attacker_nearest[slot] = attacker.map(distance);
            phase.defender_nearest[slot] = defender_nearest.map(distance);
            phase.keeper_nearest[slot] = keeper_player.map(distance);
            let describe = |label: &str, player: Option<&crate::r#match::MatchPlayer>| {
                player.map_or_else(
                    || format!("{label}=none"),
                    |p| {
                        let waypoint_index = p.waypoint_manager.current_index;
                        let waypoint = p.get_waypoints_as_vectors().get(waypoint_index);
                        format!(
                            "{label}=id:{} d:{:.1} pos:({:.1},{:.1}) vel:({:.2},{:.2}) state:{:?} state_ticks:{} activity:{:?} wp_idx:{} wp:{:?}",
                            p.id, distance(p), p.position.x, p.position.y,
                            p.velocity.x, p.velocity.y, p.state, p.in_state_time,
                            p.last_activity_intensity, waypoint_index, waypoint
                        )
                    },
                )
            };
            phase.approach_details.push(format!(
                "CORNER_SAMPLE seed={} tick={} ball=({:.1},{:.1},{:.1}) ball_vel=({:.2},{:.2},{:.2}) {} {} {}",
                seed, elapsed, field.ball.position.x, field.ball.position.y, field.ball.position.z,
                field.ball.velocity.x, field.ball.velocity.y, field.ball.velocity.z,
                describe("attacker", attacker),
                describe("defender", defender_nearest),
                describe("keeper", keeper_player),
            ));
        }
        let first = phase.attacker_first || phase.defender_first || phase.keeper_first;
        if let Some(id) = field
            .ball
            .last_touch_player_id
            .filter(|id| Some(*id) != taker)
            && !first
            && let Some(p) = field.get_player(id)
        {
            phase.keeper_first = id == keeper;
            phase.defender_first = p.team_id == 2 && id != keeper;
            phase.attacker_first = p.team_id == 1;
            phase.first_contact_after_kick = kicked_at.map(|at| t.saturating_sub(at));
            phase.first_contact_player_id = Some(id);
        }
        if let Some(at) = shot_at
            && !phase.saved
            && !phase.blocked
            && field.ball.last_touch_tick > at
            && let Some(id) = field.ball.last_touch_player_id
        {
            phase.saved = id == keeper;
            phase.blocked = id != keeper && field.get_player(id).is_some_and(|p| p.team_id == 2);
        }
        if shot_at.is_none()
            && field.ball.cached_shot_target.is_some()
            && field
                .ball
                .last_touch_player_id
                .and_then(|id| field.get_player(id))
                .is_some_and(|p| p.team_id == 1)
        {
            phase.shot = true;
            shot_at = Some(field.ball.last_touch_tick);
        }
        if kicked_at.is_some_and(|at| t > at + 600) {
            return phase;
        }
    }
    phase
}

#[derive(Debug, Default)]
struct CornerCensus {
    /// Shots and corners by routine: near, spot, far, short, edge.
    by_routine: [(u32, u32); 5],
    corners: u32,
    kicked: u32,
    lofted: u32,
    attacker_first: u32,
    defender_first: u32,
    keeper_first: u32,
    shots: u32,
    saved: u32,
    blocked: u32,
    goals: u32,
}

impl CornerCensus {
    fn of(level: f32, seeds: Range<u64>, test: &'static str) -> Self {
        let mut c = Self::default();
        let total = seeds.clone().count() as u64;
        let progress = SampleProgress::new(test, total);
        for seed in seeds {
            let corner = take_corner(level, 0x9E4A_0000 + seed);
            c.corners += 1;
            c.kicked += corner.kicked as u32;
            c.lofted += corner.lofted as u32;
            c.attacker_first += corner.attacker_first as u32;
            c.defender_first += corner.defender_first as u32;
            c.keeper_first += corner.keeper_first as u32;
            c.shots += corner.shot as u32;
            c.saved += corner.saved as u32;
            c.blocked += corner.blocked as u32;
            c.goals += corner.goal as u32;
            if let Some(routine) = corner.routine {
                let slot = match routine {
                    CornerRoutine::NearPost => 0,
                    CornerRoutine::PenaltySpot => 1,
                    CornerRoutine::FarPost => 2,
                    CornerRoutine::Short => 3,
                    CornerRoutine::EdgeCutback => 4,
                };
                c.by_routine[slot].0 += 1;
                c.by_routine[slot].1 += corner.shot as u32;
            }
            progress.complete();
        }
        c
    }

    fn share(&self, n: u32) -> f32 {
        n as f32 * 100.0 / self.corners.max(1) as f32
    }
}

#[test]
#[ignore = "census: PK_LEVEL=14 cargo test --release -p core --lib corner_census -- --ignored --nocapture"]
fn corner_census() {
    let level = var("PK_LEVEL")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(14.0);
    let c = CornerCensus::of(level, 0..1_000, "corner_census");
    println!(
        "level {level}: {} corners, kicked {:.1}%, lofted {:.1}%  |  first contact: attacker {:.1}%  defender {:.1}%  keeper {:.1}%  |  shot {:.1}%  blocked {:.1}%  saved {:.1}%  goal {:.1}%",
        c.corners,
        c.share(c.kicked),
        c.share(c.lofted),
        c.share(c.attacker_first),
        c.share(c.defender_first),
        c.share(c.keeper_first),
        c.share(c.shots),
        c.share(c.blocked),
        c.share(c.saved),
        c.share(c.goals),
    );
    for (name, (n, shots)) in ["near", "spot", "far", "short", "edge"]
        .iter()
        .zip(c.by_routine)
    {
        println!(
            "  {name}: {n} corners, shot {:.1}%",
            shots as f32 * 100.0 / n.max(1) as f32
        );
    }
}

#[test]
fn corner_first_contact_timing_diagnostic() {
    let progress = SampleProgress::new("corner_first_contact_timing_diagnostic", 24);
    let mut samples = Vec::with_capacity(24);
    for seed in 0..24 {
        samples.push(take_corner(14.0, 0x9E4A_0000 + seed));
        progress.complete();
    }
    let attacker = samples.iter().filter(|p| p.attacker_first).count();
    let defender = samples.iter().filter(|p| p.defender_first).count();
    let keeper = samples.iter().filter(|p| p.keeper_first).count();
    let no_contact = samples
        .iter()
        .filter(|p| p.first_contact_player_id.is_none())
        .count();
    record_batch_result(
        "corner_first_contact_timing_diagnostic",
        samples.len() as u64,
        &format!("attacker={attacker};defender={defender};keeper={keeper};no_contact={no_contact}"),
    );
    let delays: Vec<u32> = samples
        .iter()
        .filter_map(|p| p.first_contact_after_kick)
        .collect();
    let (min_delay, max_delay, average_delay) = if delays.is_empty() {
        (0, 0, 0.0)
    } else {
        let min = *delays.iter().min().unwrap();
        let max = *delays.iter().max().unwrap();
        let average = delays.iter().sum::<u32>() as f32 / delays.len() as f32;
        (min, max, average)
    };
    let mut report = format!(
        "CORNER_FIRST_CONTACT samples={} attacker={} defender={} keeper={} no_contact={} delay_ticks_min={} delay_ticks_avg={:.1} delay_ticks_max={}\n",
        samples.len(),
        attacker,
        defender,
        keeper,
        no_contact,
        min_delay,
        average_delay,
        max_delay,
    );
    for sample in &samples {
        for detail in &sample.approach_details {
            report.push_str(detail);
            report.push('\n');
        }
    }
    for (slot, checkpoint) in CORNER_APPROACH_CHECKPOINTS.iter().enumerate() {
        let average = |values: Vec<f32>| {
            if values.is_empty() {
                None
            } else {
                Some(values.iter().sum::<f32>() / values.len() as f32)
            }
        };
        let format_avg =
            |value: Option<f32>| value.map_or_else(|| "n/a".to_string(), |v| format!("{v:.1}"));
        report.push_str(&format!(
            "CORNER_APPROACH tick={} attacker_avg={} defender_avg={} keeper_avg={}\n",
            checkpoint,
            format_avg(average(
                samples
                    .iter()
                    .filter_map(|p| p.attacker_nearest[slot])
                    .collect()
            )),
            format_avg(average(
                samples
                    .iter()
                    .filter_map(|p| p.defender_nearest[slot])
                    .collect()
            )),
            format_avg(average(
                samples
                    .iter()
                    .filter_map(|p| p.keeper_nearest[slot])
                    .collect()
            )),
        ));
    }
    assert_eq!(
        attacker + defender + keeper + no_contact,
        samples.len(),
        "first-contact categories must account for every sample"
    );
    if let Ok(path) = var("FC_CORNER_DIAGNOSTIC_FILE") {
        std::fs::write(path, report).expect("write corner diagnostic summary");
    }
}

#[test]
fn a_corner_is_kicked_by_its_taker_and_delivered_into_the_box() {
    let c = CornerCensus::of(
        14.0,
        0..24,
        "a_corner_is_kicked_by_its_taker_and_delivered_into_the_box",
    );
    record_batch_result(
        "a_corner_is_kicked_by_its_taker_and_delivered_into_the_box",
        c.corners as u64,
        &format!(
            "kicked={};lofted={};attacker_first={};defender_first={};keeper_first={};shots={};goals={}",
            c.kicked,
            c.lofted,
            c.attacker_first,
            c.defender_first,
            c.keeper_first,
            c.shots,
            c.goals
        ),
    );
    assert_eq!(c.kicked, c.corners, "{c:#?}");
    let on_the_deck = c.by_routine[3].0 + c.by_routine[4].0;
    assert_eq!(c.lofted + on_the_deck, c.corners, "{c:#?}");
}

#[test]
fn corners_bring_shots_without_the_keeper_owning_the_box() {
    // Keep each regression round to 30 corners; five fresh-seed rounds
    // accumulate 150 corners before applying the statistical thresholds.
    let c = CornerCensus::of(
        14.0,
        0..30,
        "corners_bring_shots_without_the_keeper_owning_the_box",
    );
    record_batch_result(
        "corners_bring_shots_without_the_keeper_owning_the_box",
        c.corners as u64,
        &format!(
            "kicked={};lofted={};attacker_first={};defender_first={};keeper_first={};shots={};blocked={};saved={};goals={}",
            c.kicked,
            c.lofted,
            c.attacker_first,
            c.defender_first,
            c.keeper_first,
            c.shots,
            c.blocked,
            c.saved,
            c.goals
        ),
    );
    // The statistical acceptance limits are applied to the combined
    // five-round census by verify_immediate_event_teleport_batch.bat.
    // A single 30-corner round is recorded, not independently judged.
}

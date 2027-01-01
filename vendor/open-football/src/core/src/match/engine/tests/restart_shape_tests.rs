//! The shapes a free kick, a penalty and a throw-in are set up in.

#![cfg(test)]

use super::goal_celebration_tests::squad;
use crate::r#match::engine::ball::ball::PassOriginRestart;
use crate::r#match::engine::engine::FootballEngine;
use crate::r#match::engine::events::EventCollection;
use crate::r#match::engine::officiating::restart_shape::{RestartShape, RestartStation};
use crate::r#match::engine::player::events::players::{FoulSeverity, PlayerEventDispatcher};
use crate::r#match::engine::result::Score;
use crate::r#match::{
    GameTickContext, MatchContext, MatchField, MatchPlayerCollection, PlayerSide,
    ResultMatchPositionData,
};
use nalgebra::Vector3;

const W: f32 = 840.0;
const H: f32 = 545.0;

fn pitch() -> (MatchField, MatchContext) {
    let home = squad(1, 100);
    let away = squad(2, 200);
    let players = MatchPlayerCollection::from_squads(&home, &away);
    let field = MatchField::new(840, 545, home, away);
    let context = MatchContext::new(&field, players, Score::new(1, 2), false, false);
    (field, context)
}

fn left_outfielder(field: &MatchField) -> u32 {
    field
        .players
        .iter()
        .find(|p| {
            p.side == Some(PlayerSide::Left)
                && !p.tactical_position.current_position.is_goalkeeper()
        })
        .map(|p| p.id)
        .unwrap()
}

/// Everybody on the Right side crowded round a spot.
fn crowd_round(field: &mut MatchField, spot: Vector3<f32>) {
    for (i, p) in field
        .players
        .iter_mut()
        .filter(|p| {
            p.side == Some(PlayerSide::Right)
                && !p.tactical_position.current_position.is_goalkeeper()
        })
        .enumerate()
    {
        p.position = spot + Vector3::new(10.0 + i as f32 * 3.0, (i as f32 - 5.0) * 4.0, 0.0);
    }
}

fn station_of(stations: &[RestartStation], id: u32) -> Option<Vector3<f32>> {
    stations
        .iter()
        .find(|s| s.player_id == id)
        .map(|s| s.position)
}

#[test]
fn a_free_kick_in_range_gets_a_wall_and_everyone_else_steps_back() {
    let (mut field, _) = pitch();
    let taker = left_outfielder(&field);
    // 22 m out, central, attacking the right-hand goal.
    let spot = Vector3::new(W - 176.0, H * 0.5, 0.0);
    crowd_round(&mut field, spot);

    let stations = RestartShape::plan(
        PassOriginRestart::DirectFreeKick,
        &field.players,
        taker,
        spot,
        W,
        H,
    );

    let goal = Vector3::new(W, H * 0.5, 0.0);
    let dir = (goal - spot).normalize();
    let on_the_line = stations
        .iter()
        .filter(|s| {
            let rel = s.position - spot;
            let along = rel.dot(&dir);
            let across = (rel - dir * along).norm();
            (70.0..=90.0).contains(&along) && across <= 20.0
        })
        .count();
    assert!(on_the_line >= 3, "a wall of {on_the_line}");

    for p in field
        .players
        .iter()
        .filter(|p| p.side == Some(PlayerSide::Right))
    {
        let at = station_of(&stations, p.id).unwrap_or(p.position);
        assert!(
            (at - spot).norm() >= RestartShape::RETREAT,
            "{} is {:.1}u from the ball",
            p.id,
            (at - spot).norm()
        );
    }
}

#[test]
fn a_penalty_empties_the_area_and_the_arc() {
    let (mut field, _) = pitch();
    let taker = left_outfielder(&field);
    let spot = Vector3::new(W - 88.0, H * 0.5, 0.0);
    crowd_round(&mut field, Vector3::new(W - 60.0, H * 0.5, 0.0));
    for p in field
        .players
        .iter_mut()
        .filter(|p| p.side == Some(PlayerSide::Left))
    {
        if p.id != taker && !p.tactical_position.current_position.is_goalkeeper() {
            p.position = Vector3::new(W - 100.0, H * 0.5 + 30.0, 0.0);
        }
    }

    let stations = RestartShape::plan(
        PassOriginRestart::Penalty,
        &field.players,
        taker,
        spot,
        W,
        H,
    );

    for p in field.players.iter() {
        let defending_keeper = p.side == Some(PlayerSide::Right)
            && p.tactical_position.current_position.is_goalkeeper();
        if p.id == taker || defending_keeper {
            continue;
        }
        let at = station_of(&stations, p.id).unwrap_or(p.position);
        let in_area = at.x > W - 132.0 && (at.y - H * 0.5).abs() < 161.3;
        assert!(!in_area, "{} still in the area at {at:?}", p.id);
        assert!(
            (at - spot).norm() >= RestartShape::RETREAT,
            "{} inside the arc",
            p.id
        );
    }
}

#[test]
fn penalty_stations_stay_snapped_through_light_tick_movement() {
    let (mut field, mut context) = pitch();
    let fouler = field
        .players
        .iter()
        .find(|p| {
            p.side == Some(PlayerSide::Right)
                && !p.tactical_position.current_position.is_goalkeeper()
        })
        .map(|p| p.id)
        .unwrap();
    // The right-hand defending penalty area; the foul awards a penalty
    // to the Left side. Crowd the defending outfielders around the spot so
    // the restart planner has players who genuinely need to retreat.
    let foul_spot = Vector3::new(W - 60.0, H * 0.5, 0.0);
    crowd_round(&mut field, foul_spot);
    PlayerEventDispatcher::award_restart_for_foul(
        fouler,
        FoulSeverity::Normal,
        foul_spot,
        &mut field,
        &mut context,
    );
    let awarded = field.ball.awaiting_restart.expect("penalty is armed");
    assert_eq!(awarded.origin, PassOriginRestart::Penalty);
    let taker_id = awarded.taker_id;
    let target = awarded.spot;
    FootballEngine::<840, 545>::apply_pending_set_piece_teleport(&mut field);
    let taker = field
        .get_player(taker_id)
        .expect("penalty taker is on pitch");
    assert!((taker.position - target).norm() < 0.01);
    assert_eq!(taker.velocity, Vector3::zeros());
    assert_eq!(field.ball.position, target);

    let mut match_data = ResultMatchPositionData::empty();
    let mut tick_context = GameTickContext::new(&field, &context.players);
    FootballEngine::<840, 545>::game_tick(
        &mut field,
        &mut context,
        &mut match_data,
        &mut tick_context,
    );

    assert!(field.ball.awaiting_restart.is_none());
    assert_eq!(field.ball.current_owner, Some(taker_id));

    let stations: Vec<(u32, Vector3<f32>)> = field
        .players
        .iter()
        .filter_map(|player| player.set_piece_station.map(|station| (player.id, station)))
        .collect();
    assert!(!stations.is_empty(), "penalty stations were not assigned");

    // The light tick is the path that previously let the already-snapped
    // players resume their open-play velocity between full AI ticks.
    for (player_id, _) in &stations {
        field.get_player_mut(*player_id).unwrap().velocity = Vector3::new(0.8, 0.3, 0.0);
    }
    let mut events = EventCollection::new();
    FootballEngine::<840, 545>::game_tick_light(
        &mut field,
        &mut context,
        &mut match_data,
        &mut tick_context,
        &mut events,
    );

    for (player_id, station) in stations {
        let player = field.get_player(player_id).unwrap();
        assert_eq!(
            player.position, station,
            "player {player_id} drifted from penalty station"
        );
        assert_eq!(
            player.velocity,
            Vector3::zeros(),
            "player {player_id} retained velocity at penalty station"
        );
    }
}

#[test]
fn a_goal_kick_stations_opponents_outside_the_penalty_area() {
    let (mut field, _) = pitch();
    let taker = field
        .players
        .iter()
        .find(|p| {
            p.side == Some(PlayerSide::Left) && p.tactical_position.current_position.is_goalkeeper()
        })
        .map(|p| p.id)
        .unwrap();
    let spot = Vector3::new(2.0, H * 0.5, 0.0);

    // Put every opposing outfielder deep in the left penalty area, but not
    // necessarily within the 9.15 m circle around the goal-kick spot.
    for player in field.players.iter_mut().filter(|p| {
        p.side == Some(PlayerSide::Right) && !p.tactical_position.current_position.is_goalkeeper()
    }) {
        player.position = Vector3::new(40.0, H * 0.5, 0.0);
    }

    assert!(
        !RestartShape::formed(
            PassOriginRestart::GoalKick,
            &field.players,
            field.get_player(taker).unwrap(),
            spot,
            0.0,
            H,
        ),
        "the goal kick is not ready while opponents remain in the area"
    );

    let stations = RestartShape::restraint(
        PassOriginRestart::GoalKick,
        &field.players,
        taker,
        spot,
        W,
        H,
    );
    assert!(
        !stations.is_empty(),
        "opponents inside the area need stations"
    );
    for station in stations {
        field.get_player_mut(station.player_id).unwrap().position = station.position;
    }

    assert!(
        RestartShape::formed(
            PassOriginRestart::GoalKick,
            &field.players,
            field.get_player(taker).unwrap(),
            spot,
            0.0,
            H,
        ),
        "the goal kick becomes ready once opponents are moved outside the area"
    );
    assert!(
        PassOriginRestart::GoalKick.keeps_opponents_off(),
        "goal kicks must enter the opponent-restriction lifecycle"
    );
    assert!(
        RestartShape::is_shaped(PassOriginRestart::GoalKick),
        "goal-kick retreat stations must remain held while the restart waits"
    );
}

#[test]
fn a_throw_in_gets_two_short_options() {
    let (field, _) = pitch();
    let taker = left_outfielder(&field);
    let spot = Vector3::new(500.0, 0.0, 0.0);

    let stations = RestartShape::plan(
        PassOriginRestart::ThrowIn,
        &field.players,
        taker,
        spot,
        W,
        H,
    );

    assert_eq!(stations.len(), 2);
    for s in &stations {
        assert!(
            (s.position - spot).norm() < 160.0,
            "{:?} is no short option",
            s.position
        );
        assert!(s.position.y > 0.0, "an option inside the pitch");
    }
}

#[test]
fn free_kick_stations_are_snapped_before_immediate_handover() {
    let (mut field, mut context) = pitch();
    let fouler = field
        .players
        .iter()
        .find(|p| {
            p.side == Some(PlayerSide::Right)
                && !p.tactical_position.current_position.is_goalkeeper()
        })
        .map(|p| p.id)
        .unwrap();
    let spot = Vector3::new(W - 176.0, H * 0.5, 0.0);
    crowd_round(&mut field, spot);
    field.ball.position = spot;

    PlayerEventDispatcher::award_restart_for_foul(
        fouler,
        FoulSeverity::Normal,
        spot,
        &mut field,
        &mut context,
    );
    let mut match_data = ResultMatchPositionData::empty();
    let mut tick_context = GameTickContext::new(&field, &context.players);
    FootballEngine::<840, 545>::game_tick(
        &mut field,
        &mut context,
        &mut match_data,
        &mut tick_context,
    );

    let held = field
        .players
        .iter()
        .filter(|p| p.set_piece_station.is_some())
        .count();
    assert!(held >= 3, "{held} players have a station");
    assert!(
        field.ball.awaiting_restart.is_none(),
        "the free kick must be handed over immediately after the award"
    );
    let taker = field
        .ball
        .current_owner
        .and_then(|id| field.get_player(id))
        .expect("the free-kick taker owns the ball");
    assert!(
        (taker.position - field.ball.position).norm() < 0.01,
        "the taker and ball must be colocated on handover"
    );
    assert_eq!(taker.velocity, Vector3::zeros());
}

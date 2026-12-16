//! Regression coverage for crowd-adjusted jumping at the shared aerial-reach gate.
//!
//! These tests deliberately exercise the same PlayerReach entry points used by
//! live ball and heading-state paths. They do not duplicate the skill-band math.

#![cfg(test)]

use super::goal_celebration_tests::squad;
use crate::r#match::engine::ball::ball::{AerialReach, PlayerReach};
use crate::r#match::engine::result::Score;
use crate::r#match::{
    MatchContext, MatchField, MatchPlayerCollection, PlayerSide,
};
use nalgebra::Vector3;

const TEST_MINUTE_MS: u64 = 10 * 60 * 1000;

fn aerial_fixture() -> (MatchField, MatchContext, u32) {
    let home = squad(1, 100);
    let away = squad(2, 200);
    let players = MatchPlayerCollection::from_squads(&home, &away);
    let mut field = MatchField::new(840, 545, home, away);
    let mut context = MatchContext::new(&field, players, Score::new(0, 0), false, false);
    context.total_match_time = TEST_MINUTE_MS;

    let player_id = field
        .players
        .iter()
        .find(|player| {
            player.side == Some(PlayerSide::Left)
                && !player.tactical_position.current_position.is_goalkeeper()
        })
        .map(|player| player.id)
        .expect("home outfield player");

    let player = field.players.iter_mut().find(|player| player.id == player_id).unwrap();
    player.position = Vector3::new(100.0, 100.0, 0.0);
    player.velocity = Vector3::zeros();
    player.crowd_arousal = 1.015;

    let tick = context.current_tick();
    field.ball.current_tick_cached = tick;
    field.ball.position = Vector3::new(100.0, 100.0, 0.0);
    field.ball.current_owner = None;

    (field, context, player_id)
}

#[test]
fn crowd_adjusted_jumping_raises_the_shared_aerial_ceiling() {
    let (field, _context, player_id) = aerial_fixture();
    let player = field.players.iter().find(|player| player.id == player_id).unwrap();
    let raw = player.skills.physical.jumping;
    let mut player = player.clone();
    player.crowd_arousal = 1.0;
    let flat = PlayerReach::effective_jumping(&player, 10);
    player.crowd_arousal = 1.015;
    let effective = PlayerReach::effective_jumping(&player, 10);

    assert!(
        effective > flat,
        "crowd-aroused jumping should exceed the same player's flat-crowd value: flat={flat}, effective={effective}"
    );
    assert!(
        PlayerReach::ceiling(&player, 10) > AerialReach::ceiling(flat),
        "the shared reach ceiling must use the crowd-adjusted jumping value"
    );
}

#[test]
fn heading_snapshot_gate_uses_the_crowd_adjusted_ceiling() {
    let (mut field, _context, player_id) = aerial_fixture();
    let player = field.players.iter_mut().find(|player| player.id == player_id).unwrap();
    player.crowd_arousal = 1.0;
    let flat_ceiling = PlayerReach::ceiling(player, 10);
    player.crowd_arousal = 1.015;
    let adjusted_ceiling = PlayerReach::ceiling(player, 10);
    assert!(adjusted_ceiling > flat_ceiling);

    let between_ceilings = (flat_ceiling + adjusted_ceiling) * 0.5;
    let position = Vector3::new(100.0, 100.0, between_ceilings);

    assert!(
        PlayerReach::can_head_at(position, player, 10),
        "the adjusted ceiling should admit a ball between raw and adjusted reach"
    );

    player.crowd_arousal = 1.0;
    assert!(
        !PlayerReach::can_head_at(position, player, 10),
        "the same ball should be above reach when the crowd multiplier is flat"
    );
}

#[test]
fn ball_and_heading_snapshot_header_gates_agree_at_the_same_minute() {
    let (mut field, context, player_id) = aerial_fixture();
    let minute = 10;
    let player = field.players.iter().find(|player| player.id == player_id).unwrap();
    let adjusted_ceiling = PlayerReach::ceiling(player, minute);
    let position = Vector3::new(103.0, 100.0, (AerialReach::VOLLEY + adjusted_ceiling) * 0.5);

    field.ball.position = position;
    field.ball.current_tick_cached = context.current_tick();

    let from_ball = PlayerReach::can_head(&field.ball, player);
    let from_snapshot = PlayerReach::can_head_at(position, player, minute);
    assert_eq!(from_ball, from_snapshot);
    assert!(from_ball, "both paths should accept a reachable header");
}

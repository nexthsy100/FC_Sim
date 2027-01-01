//! Defenders must react to the carrier while maintaining coordinated marks.

use super::goal_celebration_tests::squad;
use crate::r#match::defenders::states::DefenderState;
use crate::r#match::defenders::states::covering::DefenderCoveringState;
use crate::r#match::defenders::states::marking::DefenderMarkingState;
use crate::r#match::defenders::states::pressing::DefenderPressingState;
use crate::r#match::defenders::states::shared::DefensiveRecovery;
use crate::r#match::engine::result::Score;
use crate::r#match::player::state::PlayerState;
use crate::r#match::shared_states::{ClosingPoint, TackleEngagement};
use crate::r#match::{
    DefenceRefreshInputs, DefensiveDuty, DefensivePlan, GameTickContext, MatchContext, MatchField,
    MatchPlayerCollection, PlayerSide, StateProcessingContext, StateProcessingHandler,
};
use nalgebra::Vector3;

fn setup(side: PlayerSide) -> (MatchField, MatchContext) {
    let home = squad(1, 100);
    let away = squad(2, 200);
    let players = MatchPlayerCollection::from_squads(&home, &away);
    let mut field = MatchField::new(840, 545, home, away);
    for p in field.players.iter_mut() {
        p.position = Vector3::new(600.0, 500.0, 0.0);
        p.velocity = Vector3::zeros();
        p.side = Some(if p.team_id == 1 {
            side
        } else {
            side.opposite()
        });
    }
    for (id, x, y) in [
        (101, 210.0, 272.0),
        (102, 180.0, 292.0),
        (103, 170.0, 242.0),
        (104, 150.0, 302.0),
        (209, 220.0, 272.0),
        (210, 210.0, 230.0),
    ] {
        field.get_player_mut(id).unwrap().position = Vector3::new(x, y, 0.0);
    }
    if side == PlayerSide::Right {
        for p in field.players.iter_mut() {
            p.position.x = 840.0 - p.position.x;
        }
    }
    field.ball.position = field.get_player(209).unwrap().position;
    field.ball.velocity = Vector3::zeros();
    field.ball.current_owner = Some(209);
    let mut context = MatchContext::new(&field, players, Score::new(1, 2), false, false);
    context.total_match_time = 600_000;
    DefensivePlan::refresh(
        &mut context.defence_home,
        &mut context.defence_away,
        &DefenceRefreshInputs {
            field: &field,
            possession_holder: Some(2),
            home_team_id: 1,
            away_team_id: 2,
            home_keeper_voice: 0.5,
            away_keeper_voice: 0.5,
        },
    );
    assert_eq!(context.defence_home.presser(), Some(101));
    assert_eq!(context.defence_home.duty_of(102), DefensiveDuty::Cover);
    assert_eq!(context.defence_home.mark_of(103), Some(210));
    (field, context)
}

fn ctx<'a>(
    field: &'a MatchField,
    context: &'a MatchContext,
    tick: &'a GameTickContext,
    id: u32,
) -> StateProcessingContext<'a> {
    StateProcessingContext {
        in_state_time: 10,
        player: field.players.iter().find(|p| p.id == id).unwrap(),
        context,
        tick_context: tick,
    }
}

#[test]
fn defender_marking_hands_new_press_and_cover_duties_to_the_right_states() {
    for side in [PlayerSide::Left, PlayerSide::Right] {
        let (mut field, context) = setup(side);
        field.get_player_mut(101).unwrap().position.x -= 90.0 * side.forward_dir_x();
        let tick = GameTickContext::new(&field, &context.players);
        for (id, expected) in [
            (101, DefenderState::Pressing),
            (102, DefenderState::Covering),
        ] {
            let result = DefenderMarkingState::default().process(&ctx(&field, &context, &tick, id));
            assert_eq!(
                result.and_then(|r| r.state),
                Some(PlayerState::Defender(expected))
            );
        }
    }
}

#[test]
fn defender_marking_challenges_a_carrier_running_past_his_off_ball_mark() {
    for side in [PlayerSide::Left, PlayerSide::Right] {
        let (mut field, context) = setup(side);
        field.get_player_mut(101).unwrap().position.x -= 60.0 * side.forward_dir_x();
        let carrier = field.ball.position;
        field.get_player_mut(103).unwrap().position =
            carrier - Vector3::new(8.0 * side.forward_dir_x(), 0.0, 0.0);
        let tick = GameTickContext::new(&field, &context.players);
        let situation = ctx(&field, &context, &tick, 103);
        assert!(TackleEngagement::should_commit(&situation, 8.0));
        assert_eq!(
            DefenderMarkingState::default()
                .process(&situation)
                .and_then(|r| r.state),
            Some(PlayerState::Defender(DefenderState::Jockeying)),
            "goal-side inside the commit band he contains; the challenge is the duel's"
        );
        assert!(DefensiveRecovery::depth_override(&situation).is_none());

        // Permission survives the entry band, so the next tick doesn't
        // abandon an ongoing challenge before its normal release distance.
        field.get_player_mut(103).unwrap().position.x -= 10.0 * side.forward_dir_x();
        let tick = GameTickContext::new(&field, &context.players);
        assert!(TackleEngagement::may_engage_carrier(&ctx(
            &field, &context, &tick, 103
        )));
    }
}

#[test]
fn defender_local_challenge_respects_the_active_presser_and_tackle_cooldown() {
    let (mut field, context) = setup(PlayerSide::Left);
    field.get_player_mut(103).unwrap().position = field.ball.position - Vector3::new(8.0, 0.0, 0.0);
    let tick = GameTickContext::new(&field, &context.players);
    assert!(!TackleEngagement::should_commit(
        &ctx(&field, &context, &tick, 103),
        8.0
    ));

    field.get_player_mut(101).unwrap().position.x -= 60.0;
    field.get_player_mut(103).unwrap().tackle_cooldown = 100;
    let tick = GameTickContext::new(&field, &context.players);
    assert!(!TackleEngagement::should_commit(
        &ctx(&field, &context, &tick, 103),
        8.0
    ));
    assert_eq!(
        DefenderMarkingState::default()
            .process(&ctx(&field, &context, &tick, 103))
            .and_then(|r| r.state),
        Some(PlayerState::Defender(DefenderState::Jockeying)),
        "a recovering tackler should contain the carrier while his cooldown expires"
    );
}

#[test]
fn defender_assigned_cover_does_not_bounce_back_into_marking() {
    let (mut field, context) = setup(PlayerSide::Left);
    // Make the cover third closest without refreshing the team plan.
    field.get_player_mut(103).unwrap().position = Vector3::new(205.0, 280.0, 0.0);
    let tick = GameTickContext::new(&field, &context.players);
    let mut situation = ctx(&field, &context, &tick, 102);
    situation.in_state_time = 50;
    assert!(
        DefenderCoveringState::default()
            .process(&situation)
            .is_none()
    );
}

#[test]
fn defender_local_challenge_elects_only_one_of_two_equally_close_markers() {
    let (mut field, context) = setup(PlayerSide::Left);
    field.get_player_mut(101).unwrap().position.x -= 60.0;
    for id in [103, 104] {
        field.get_player_mut(id).unwrap().position =
            field.ball.position - Vector3::new(8.0, 0.0, 0.0);
    }
    let tick = GameTickContext::new(&field, &context.players);
    assert!(TackleEngagement::should_commit(
        &ctx(&field, &context, &tick, 103),
        8.0
    ));
    assert!(!TackleEngagement::should_commit(
        &ctx(&field, &context, &tick, 104),
        8.0
    ));
}

#[test]
fn defender_marking_a_stationary_receiver_on_the_ball_has_finite_velocity() {
    let (mut field, context) = setup(PlayerSide::Left);
    field.ball.position = field.get_player(210).unwrap().position;
    field.ball.current_owner = Some(210);
    let tick = GameTickContext::new(&field, &context.players);
    let velocity = DefenderMarkingState::default()
        .velocity(&ctx(&field, &context, &tick, 103))
        .unwrap();
    assert!(velocity.iter().all(|v| v.is_finite()), "{velocity:?}");
}

#[test]
fn defender_with_better_field_reading_leads_a_crossing_run_further() {
    let (mut field, context) = setup(PlayerSide::Left);
    field.get_player_mut(101).unwrap().position = Vector3::new(120.0, 272.0, 0.0);
    field.get_player_mut(209).unwrap().velocity = Vector3::new(0.0, 0.3, 0.0);
    for attribute in [
        "vision",
        "anticipation",
        "positioning",
        "concentration",
        "decisions",
    ] {
        let mut angles = Vec::new();
        for skill in [5.0, 18.0] {
            let mental = &mut field.get_player_mut(101).unwrap().skills.mental;
            mental.vision = 12.0;
            mental.anticipation = 12.0;
            mental.positioning = 12.0;
            mental.concentration = 12.0;
            mental.decisions = 12.0;
            match attribute {
                "vision" => mental.vision = skill,
                "anticipation" => mental.anticipation = skill,
                "positioning" => mental.positioning = skill,
                "concentration" => mental.concentration = skill,
                "decisions" => mental.decisions = skill,
                _ => unreachable!(),
            }
            let tick = GameTickContext::new(&field, &context.players);
            let velocity = DefenderPressingState::default()
                .velocity(&ctx(&field, &context, &tick, 101))
                .unwrap();
            assert!(velocity.x > 0.0);
            angles.push(velocity.y.atan2(velocity.x));
        }
        assert!(
            angles[1] > angles[0],
            "better {attribute} should help cut across the run: {angles:?}"
        );
    }
}

/// A winger running at the home side's goal line, a stride from it, with
/// two team-mates in the box and the home right-back stood between him
/// and the byline.
fn winger_at_the_byline() -> (MatchField, MatchContext) {
    let (mut field, context) = setup(PlayerSide::Left);
    let carrier = Vector3::new(24.0, 460.0, 0.0);
    let winger = field.get_player_mut(209).unwrap();
    winger.position = carrier;
    winger.velocity = Vector3::new(-0.5, 0.0, 0.0);
    field.get_player_mut(210).unwrap().position = Vector3::new(60.0, 262.0, 0.0);
    field.get_player_mut(208).unwrap().position = Vector3::new(40.0, 290.0, 0.0);
    field.get_player_mut(104).unwrap().position = Vector3::new(6.0, 462.0, 0.0);
    field.ball.position = carrier;
    field.ball.velocity = Vector3::new(-0.5, 0.0, 0.0);
    (field, context)
}

#[test]
fn a_pressing_defender_closes_a_byline_winger_from_the_inside() {
    let (field, context) = winger_at_the_byline();
    let tick = GameTickContext::new(&field, &context.players);
    let situation = ctx(&field, &context, &tick, 104);
    let carrier = situation.players().opponents().with_ball().next().unwrap();
    let point = ClosingPoint::for_carrier(&situation, &carrier);
    assert!(
        point.y < carrier.position.y - ClosingPoint::STAND_OFF * 0.5,
        "the closing point is not inside the winger: {point:?} vs {:?}",
        carrier.position
    );
    let velocity = DefenderPressingState::default()
        .velocity(&situation)
        .unwrap();
    let to_point = point - situation.player.position;
    let cosine = velocity.dot(&to_point) / (velocity.norm() * to_point.norm());
    assert!(
        cosine > 0.9,
        "the presser does not steer for the inside of the winger: {velocity:?} toward {to_point:?}"
    );
}

#[test]
fn closers_of_the_same_pace_take_the_same_point_whatever_their_role() {
    let (field, context) = winger_at_the_byline();
    let tick = GameTickContext::new(&field, &context.players);
    let points: Vec<_> = [104, 108, 110]
        .into_iter()
        .map(|id| {
            let situation = ctx(&field, &context, &tick, id);
            let carrier = situation.players().opponents().with_ball().next().unwrap();
            ClosingPoint::for_carrier(&situation, &carrier)
        })
        .collect();
    for point in &points[1..] {
        assert!((point - points[0]).norm() < 1.0e-4, "{points:?}");
    }
}

#[test]
fn dismissed_defender_is_not_selected_as_the_team_presser() {
    let (mut field, mut context) = setup(PlayerSide::Left);
    field.get_player_mut(101).unwrap().off_pitch = true;

    DefensivePlan::refresh(
        &mut context.defence_home,
        &mut context.defence_away,
        &DefenceRefreshInputs {
            field: &field,
            possession_holder: Some(2),
            home_team_id: 1,
            away_team_id: 2,
            home_keeper_voice: 0.5,
            away_keeper_voice: 0.5,
        },
    );

    let presser = context.defence_home.presser();
    assert_ne!(
        presser,
        Some(101),
        "a dismissed player must not receive the pressing duty"
    );
    assert!(
        presser.is_some(),
        "the remaining unit should still nominate a presser"
    );
}

#[test]
fn dismissed_defender_is_not_selected_as_cover() {
    let (mut field, mut context) = setup(PlayerSide::Left);
    field.get_player_mut(102).unwrap().off_pitch = true;

    DefensivePlan::refresh(
        &mut context.defence_home,
        &mut context.defence_away,
        &DefenceRefreshInputs {
            field: &field,
            possession_holder: Some(2),
            home_team_id: 1,
            away_team_id: 2,
            home_keeper_voice: 0.5,
            away_keeper_voice: 0.5,
        },
    );

    assert_ne!(
        context.defence_home.cover(),
        Some(102),
        "a dismissed player must not receive the cover duty"
    );
}

#[test]
fn dismissed_opponent_is_not_a_marking_or_keeper_call_target() {
    let (mut field, mut context) = setup(PlayerSide::Left);
    field.get_player_mut(210).unwrap().position = Vector3::new(100.0, 272.0, 0.0);
    field.get_player_mut(210).unwrap().off_pitch = true;
    for id in [101, 102, 103, 104] {
        field.get_player_mut(id).unwrap().position = Vector3::new(400.0, 400.0, 0.0);
    }
    field.get_player_mut(103).unwrap().position = Vector3::new(180.0, 272.0, 0.0);

    DefensivePlan::refresh(
        &mut context.defence_home,
        &mut context.defence_away,
        &DefenceRefreshInputs {
            field: &field,
            possession_holder: Some(2),
            home_team_id: 1,
            away_team_id: 2,
            home_keeper_voice: 0.5,
            away_keeper_voice: 0.5,
        },
    );

    assert!(
        !context.defence_home.is_marked(210),
        "a dismissed opponent must not consume a defensive marking assignment"
    );
    assert_ne!(
        context.defence_home.keeper_call,
        Some(210),
        "the goalkeeper must not call out a dismissed opponent"
    );
}

#[test]
fn dismissed_defender_does_not_count_as_cover_for_keeper_voice() {
    let (mut field, mut context) = setup(PlayerSide::Left);
    field.get_player_mut(210).unwrap().position = Vector3::new(100.0, 272.0, 0.0);
    for id in [101, 102, 103, 104] {
        field.get_player_mut(id).unwrap().position = Vector3::new(400.0, 400.0, 0.0);
    }
    field.get_player_mut(103).unwrap().position = Vector3::new(140.0, 272.0, 0.0);
    field.get_player_mut(103).unwrap().off_pitch = true;

    DefensivePlan::refresh(
        &mut context.defence_home,
        &mut context.defence_away,
        &DefenceRefreshInputs {
            field: &field,
            possession_holder: Some(2),
            home_team_id: 1,
            away_team_id: 2,
            home_keeper_voice: 0.5,
            away_keeper_voice: 0.5,
        },
    );

    assert_eq!(
        context.defence_home.keeper_call,
        Some(210),
        "a dismissed defender must not make an opponent appear covered"
    );
}

#[test]
fn dismissed_defender_is_not_assigned_a_marking_target() {
    let (mut field, mut context) = setup(PlayerSide::Left);
    field.get_player_mut(103).unwrap().off_pitch = true;

    DefensivePlan::refresh(
        &mut context.defence_home,
        &mut context.defence_away,
        &DefenceRefreshInputs {
            field: &field,
            possession_holder: Some(2),
            home_team_id: 1,
            away_team_id: 2,
            home_keeper_voice: 0.5,
            away_keeper_voice: 0.5,
        },
    );

    assert_eq!(
        context.defence_home.mark_of(103),
        None,
        "a dismissed player must not receive an individual marking target"
    );
    assert_eq!(
        context.defence_home.duty_of(103),
        DefensiveDuty::HoldZone,
        "a dismissed player must not remain in the active defensive unit"
    );
}

#[test]
fn dismissed_players_are_excluded_from_roster_join_and_spatial_grid() {
    let (mut field, context) = setup(PlayerSide::Left);
    for id in [103, 210] {
        let player = field.get_player_mut(id).unwrap();
        player.off_pitch = true;
        player.position = Vector3::new(-500.0, -500.0, 0.0);
        player.velocity = Vector3::zeros();
    }

    let tick = GameTickContext::new(&field, &context.players);

    assert!(
        !field.get_player(103).unwrap().can_play_ball(),
        "dismissed player must not be eligible to play the ball"
    );
    assert!(
        field.get_player(102).unwrap().can_play_ball(),
        "active player must remain eligible to play the ball"
    );
    assert!(
        tick.roster.iter_team(1).all(|player| player.id != 103),
        "dismissed teammate must not remain in tactical roster joins"
    );
    assert!(
        tick.roster
            .iter_other_team(1)
            .all(|player| player.id != 210),
        "dismissed opponent must not remain in tactical roster joins"
    );
    assert!(
        tick.grid.player_at(103).is_none(),
        "dismissed teammate must not be addressable in the proximity grid"
    );
    assert!(
        tick.grid.player_at(210).is_none(),
        "dismissed opponent must not be addressable in the proximity grid"
    );
    assert!(
        tick.grid.player_at(102).is_some(),
        "active players must remain in the proximity grid"
    );
}

#[test]
fn dismissed_players_are_removed_from_existing_roster_join_and_spatial_grid() {
    let (mut field, context) = setup(PlayerSide::Left);
    let mut tick = GameTickContext::new(&field, &context.players);

    // Both players are visible in the cached tick snapshot before the
    // dismissal event changes the live field state.
    assert!(tick.roster.iter_team(1).any(|player| player.id == 103));
    assert!(
        tick.roster
            .iter_other_team(1)
            .any(|player| player.id == 210)
    );
    assert!(tick.grid.player_at(103).is_some());
    assert!(tick.grid.player_at(210).is_some());

    // A red card happens after this tick context was built. The next
    // refresh must propagate off_pitch into PlayerFieldData, RosterJoin
    // and SpatialGrid rather than leaving stale candidates for one tick.
    for id in [103, 210] {
        let player = field.get_player_mut(id).unwrap();
        player.off_pitch = true;
        player.position = Vector3::new(-500.0, -500.0, 0.0);
        player.velocity = Vector3::zeros();
    }
    tick.update(&field, &context.players);

    assert!(!tick.roster.iter_team(1).any(|player| player.id == 103));
    assert!(
        !tick
            .roster
            .iter_other_team(1)
            .any(|player| player.id == 210)
    );
    assert!(tick.grid.player_at(103).is_none());
    assert!(tick.grid.player_at(210).is_none());
    assert!(tick.grid.player_at(102).is_some());
}

//! Substitutions are immediate event transitions: the incoming player
//! inherits the vacated tactical slot, the outgoing player leaves the active
//! XI, and neither a presentation window nor dead-time pause is opened.
//! A penalty substitution must preserve the outgoing player's already-formed
//! live station rather than reverting to the ordinary formation origin.

#![cfg(test)]

use crate::Tactics;
use crate::club::player::builder::PlayerBuilder;
use crate::club::player::{PlayerPosition, PlayerPositions};
use crate::club::team::tactics::MatchTacticType;
use crate::r#match::engine::ball::ball::{AwaitedRestart, PassOriginRestart, RestartQuiet};
use crate::r#match::engine::result::Score;
use crate::r#match::engine::substitutions::Substitutions;
use crate::r#match::squad::squad::MatchSquad;
use crate::r#match::{MatchContext, MatchField, MatchPlayer, MatchPlayerCollection, MatchRng};
use crate::shared::fullname::FullName;
use crate::{PersonAttributes, PlayerAttributes, PlayerPositionType, PlayerSkills};
use chrono::NaiveDate;
use nalgebra::Vector3;

const XI: [PlayerPositionType; 11] = [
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

const BENCH: [PlayerPositionType; 7] = [
    PlayerPositionType::Goalkeeper,
    PlayerPositionType::DefenderCenterLeft,
    PlayerPositionType::DefenderRight,
    PlayerPositionType::MidfielderCenterLeft,
    PlayerPositionType::MidfielderRight,
    PlayerPositionType::ForwardLeft,
    PlayerPositionType::ForwardRight,
];

fn player(team_id: u32, id: u32, position: PlayerPositionType) -> MatchPlayer {
    let attributes = PlayerAttributes {
        condition: 9000,
        current_ability: 150,
        ..Default::default()
    };
    let built = PlayerBuilder::new()
        .id(id)
        .full_name(FullName::new("T".to_string(), format!("P{id}")))
        .birth_date(NaiveDate::from_ymd_opt(1998, 5, 1).unwrap())
        .country_id(1)
        .attributes(PersonAttributes::default())
        .skills(PlayerSkills::default())
        .positions(PlayerPositions {
            positions: vec![PlayerPosition {
                position,
                level: 18,
            }],
        })
        .player_attributes(attributes)
        .build()
        .unwrap();
    MatchPlayer::from_player(team_id, &built, position, false, None)
}

fn squad(team_id: u32, base_id: u32) -> MatchSquad {
    MatchSquad {
        team_id,
        team_name: format!("Team{team_id}"),
        tactics: Tactics::new(MatchTacticType::T442),
        main_squad: XI
            .iter()
            .enumerate()
            .map(|(index, position)| player(team_id, base_id + index as u32, *position))
            .collect(),
        substitutes: BENCH
            .iter()
            .enumerate()
            .map(|(index, position)| player(team_id, base_id + 50 + index as u32, *position))
            .collect(),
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

/// Two sides with a bench each, an hour into the match.
pub(super) fn kickoff() -> (MatchField, MatchContext) {
    let home = squad(1, 100);
    let away = squad(2, 300);
    let players = MatchPlayerCollection::from_squads(&home, &away);
    let field = MatchField::new(840, 545, home, away);
    let mut context = MatchContext::new(&field, players, Score::new(1, 2), false, false);
    context.total_match_time = 60 * 60_000;
    // Pin the seed: the substitution timing model draws each side's manager
    // from it (see `SubstitutionUrgency::temperament`), and an entropy seed
    // would decide from run to run whether a discretionary change joins the
    // forced one on the same stoppage.
    context.rng = MatchRng::from_seed(0x5EED_0F17);
    (field, context)
}

/// Put one home outfielder on the floor so the forced-injury branch has to
/// take him off, and stand him on the touchline OPPOSITE the dugouts — the
/// longest walk the engine can ask anybody for.
///
/// Returns his id.
fn injure_the_furthest_man(field: &mut MatchField) -> u32 {
    injure(field, PlayerPositionType::MidfielderLeft, 120.0)
}

/// The same, for a named position and a place along the far touchline — two
/// of them is a double change, which is what the beats have to stagger.
fn injure(field: &mut MatchField, position: PlayerPositionType, along: f32) -> u32 {
    let victim = field
        .players
        .iter_mut()
        .find(|p| p.team_id == 1 && p.tactical_position.current_position == position)
        .expect("the home side fields this position");
    victim.player_attributes.condition = 1200;
    victim.position = Vector3::new(along, 541.0, 0.0);
    victim.id
}

#[test]
fn a_substitute_who_is_not_coming_on_is_not_drawn_at_all() {
    let (field, _context) = kickoff();
    assert_eq!(field.substitutes.len(), BENCH.len() * 2);
    for sub in &field.substitutes {
        assert!(sub.touchline.is_none());
        assert_eq!(sub.position, Vector3::new(-500.0, -500.0, 0.0));
    }
}

#[test]
fn a_substitution_replaces_both_positions_immediately_without_a_break() {
    let (mut field, mut context) = kickoff();
    let out_id = injure_the_furthest_man(&mut field);
    let slot = field.get_player(out_id).unwrap().start_position;
    let opened_at = context.total_match_time;
    let before: std::collections::HashMap<u32, Vector3<f32>> = field
        .players
        .iter()
        .filter(|p| p.id != out_id)
        .map(|p| (p.id, p.position))
        .collect();

    let today = context.today;
    Substitutions::process(&mut field, &mut context, 3, today);

    assert!(field.players.iter().all(|p| p.id != out_id));
    assert!(context.substitution_break.is_none());
    assert!(
        context.dead_ball_until_ms <= opened_at,
        "substitution must not extend dead time"
    );
    let record = context
        .substitutions
        .iter()
        .find(|r| r.player_out_id == out_id)
        .expect("the substitution is recorded immediately");
    let incoming = field
        .players
        .iter()
        .find(|p| p.id == record.player_in_id)
        .expect("the replacement is on the pitch");
    assert_eq!(incoming.position, slot);
    assert_eq!(incoming.velocity, Vector3::zeros());
    assert_eq!(incoming.entry_match_time_ms, opened_at);

    for player in field.players.iter().filter(|p| p.id != incoming.id) {
        if let Some(position) = before.get(&player.id) {
            assert_eq!(
                player.position, *position,
                "unrelated player {} moved",
                player.id
            );
        }
    }
    let departed = field.departed.iter().find(|p| p.id == out_id).unwrap();
    assert!(departed.touchline.is_none());
    assert_eq!(departed.position, Vector3::new(-500.0, -500.0, 0.0));
}

#[test]
fn a_penalty_substitute_inherits_the_live_station_immediately() {
    let (mut field, mut context) = kickoff();
    let out_id = injure(&mut field, PlayerPositionType::MidfielderLeft, 120.0);
    let live_station = Vector3::new(420.0, 250.0, 0.0);

    for (index, player) in field.players.iter_mut().enumerate() {
        player.position = Vector3::new(55.0 + index as f32 * 23.0, 85.0 + index as f32 * 11.0, 0.0);
    }
    field.get_player_mut(out_id).unwrap().position = live_station;
    let before: std::collections::HashMap<u32, Vector3<f32>> = field
        .players
        .iter()
        .filter(|p| p.id != out_id)
        .map(|p| (p.id, p.position))
        .collect();
    field.ball.position = live_station;
    field.ball.awaiting_restart = Some(AwaitedRestart {
        taker_id: field.players[0].id,
        spot: live_station,
        take_from: None,
        settled: true,
        carrying: false,
        origin: PassOriginRestart::Penalty,
        awarded_tick: context.current_tick(),
        patience_ticks: AwaitedRestart::PATIENCE_TICKS,
        settled_tick: Some(context.current_tick()),
        hold: None,
        quiet: RestartQuiet::default(),
    });

    let today = context.today;
    Substitutions::process(&mut field, &mut context, 3, today);

    assert!(context.substitution_break.is_none());
    let record = context
        .substitutions
        .iter()
        .find(|r| r.player_out_id == out_id)
        .expect("the penalty substitution is recorded");
    let incoming = field
        .players
        .iter()
        .find(|p| p.id == record.player_in_id)
        .unwrap();
    assert_eq!(incoming.position, live_station);
    assert_eq!(incoming.velocity, Vector3::zeros());
    assert_eq!(incoming.set_piece_station, Some(live_station));
    for player in field.players.iter().filter(|p| p.id != incoming.id) {
        if let Some(position) = before.get(&player.id) {
            assert_eq!(
                player.position, *position,
                "penalty shape player {} moved",
                player.id
            );
        }
    }
    assert_eq!(
        field.ball.awaiting_restart.unwrap().origin,
        PassOriginRestart::Penalty
    );
}

#[test]
fn a_change_waits_for_the_ball_to_be_dead() {
    let (mut field, _context) = kickoff();
    assert!(!Substitutions::play_is_stopped(&field));

    field.ball.awaiting_restart = Some(AwaitedRestart {
        taker_id: field.players[3].id,
        spot: Vector3::new(400.0, 550.0, 0.0),
        take_from: None,
        settled: false,
        carrying: false,
        origin: PassOriginRestart::ThrowIn,
        awarded_tick: 0,
        patience_ticks: 500,
        settled_tick: None,
        hold: None,
        quiet: RestartQuiet::default(),
    });
    assert!(!Substitutions::play_is_stopped(&field));
    field.ball.awaiting_restart.as_mut().unwrap().settled = true;
    assert!(Substitutions::play_is_stopped(&field));
}

#[test]
fn an_interval_substitution_is_immediate_and_costs_no_window() {
    let (mut field, mut context) = kickoff();
    context.total_match_time = 46 * 60_000;
    context.substitution_windows.open_interval();
    let out_id = injure_the_furthest_man(&mut field);

    let today = context.today;
    Substitutions::process(&mut field, &mut context, 3, today);

    assert!(field.players.iter().all(|p| p.id != out_id));
    assert!(context.substitution_break.is_none());
    assert_eq!(context.substitution_windows.spent(true), 0);
    assert!(!context.substitution_windows.at_interval());
}

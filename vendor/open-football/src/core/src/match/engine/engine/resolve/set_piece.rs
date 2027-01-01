//! **Set pieces the engine has to place** — the pending teleport the ball
//! layer stages when a restart rewrites ownership, and the corner shape's
//! station lifecycle: arming it, probing the box under `match-logs`, and
//! sweeping it once the corner is over.
//!
//! The ball cannot move other players, so it records the intent. The tick
//! driver drains it immediately after ball resolution or event dispatch,
//! when `&mut field.players` is in hand; the taker and the complete restart
//! shape are therefore placed in the same event tick.

use crate::r#match::PassOriginRestart;
use crate::r#match::defenders::states::DefenderState;
#[cfg(feature = "match-logs")]
use crate::r#match::engine::ball::ball::teleport as tc;
#[cfg(feature = "match-logs")]
use crate::r#match::engine::corner_shape::CornerShape;
use crate::r#match::engine::corner_shape::{CornerDeadline, CornerRole};
use crate::r#match::engine::engine::*;
use crate::r#match::engine::officiating::restart_shape::{RestartShape, RestartStation};
use crate::r#match::player::state::PlayerState;
use crate::r#match::player::transition::TransitionSource;
#[cfg(feature = "match-logs")]
use crate::mid_run_diag::SetPieceDiag;
use nalgebra::Vector3;
#[cfg(feature = "match-logs")]
use std::env::var;
use std::mem::take;

impl<const W: usize, const H: usize> FootballEngine<W, H> {
    /// Move a player directly onto a restart station without advancing the match.
    /// Only dead-ball setup calls this; live-play movement is unchanged.
    fn snap_to_station(
        position: &mut Vector3<f32>,
        velocity: &mut Vector3<f32>,
        station: Vector3<f32>,
    ) {
        *position = station;
        *velocity = Vector3::zeros();
    }

    /// Corner kicks and goal kicks rewrite ball ownership inside `ball.update`,
    /// but ball.rs only has `&[MatchPlayer]` — it can't teleport the designated
    /// taker to the ball. Instead it stashes the teleport intent on the Ball;
    /// we drain it here, now that we have `&mut field.players`. Without this,
    /// the ball sits at the corner flag / goal area with ownership assigned
    /// to a player 30-200 units away, and `move_to`'s 15-unit distance check
    /// nulls ownership on the very next tick — ball stalls for seconds.
    pub(crate) fn apply_pending_set_piece_teleport(field: &mut MatchField) {
        if let Some((player_id, ball_pos)) = field.ball.pending_set_piece_teleport.take()
            && let Some(idx) = field.player_index(player_id)
        {
            let p = &mut field.players[idx];
            #[cfg(feature = "match-logs")]
            {
                tc::PlayerTeleportCensus::note_firing(tc::PSITE_SET_PIECE);
                tc::PlayerTeleportCensus::note(tc::PSITE_SET_PIECE, p.position, ball_pos);
            }
            p.position = ball_pos;
            p.velocity = Vector3::zeros();
            p.in_state_time = 0;
        }

        // A high ball has been given to the man who won it: tell him, and he
        // goes up for it in his own read.
        //
        // Drained here, with `&mut field.players` in hand, because the
        // ball decides the arrival and `Ball::update` holds the players
        // immutably — the same reason as the set-piece teleport above.
        // See `AerialDelivery::force_heading` for why this happens on
        // arrival rather than at the strike.
        if let Some(player_id) = field.ball.pending_aerial_strike.take()
            && let Some(idx) = field.player_index(player_id)
        {
            let p = &mut field.players[idx];
            if p.plays_his_own_header() {
                p.on_aerial_award();
            }
        }

        // The carrier station is intentionally not snapped: while a taker is
        // bringing the ball from the run-off, the ball must travel with him.
        if let Some((player_id, station)) = field.ball.pending_restart_station.take()
            && let Some(idx) = field.player_index(player_id)
        {
            field.players[idx].set_piece_station = Some(station);
        }

        // Queued restart stations are a dead-ball presentation layout. Snap
        // them immediately without consuming live-play movement or stamina.
        for station in take(&mut field.ball.pending_restart_stations) {
            if let Some(idx) = field.player_index(station.player_id) {
                let p = &mut field.players[idx];
                let from = p.position;
                Self::snap_to_station(&mut p.position, &mut p.velocity, station.position);
                p.set_piece_station = Some(station.position);
                #[cfg(feature = "match-logs")]
                println!(
                    "[FC_Sim][RESTART_POSITION] event=SNAPPED origin={:?} player_id={} from_x={:.2} from_y={:.2} to_x={:.2} to_y={:.2}",
                    field
                        .ball
                        .awaiting_restart
                        .map(|restart| restart.origin)
                        .unwrap_or_default(),
                    p.id,
                    from.x,
                    from.y,
                    station.position.x,
                    station.position.y,
                );
                #[cfg(not(feature = "match-logs"))]
                let _ = from;
            }
        }

        // Corner stations are a dead-ball presentation layout. Snap the full
        // shape immediately; the BoxAttacker state still owns his later run
        // toward the delivery and is deliberately not pinned by a station.
        if !field.ball.pending_corner_teleports.is_empty() {
            #[cfg(feature = "match-logs")]
            tc::PlayerTeleportCensus::note_firing(tc::PSITE_CORNER_STATION);
            let stations = take(&mut field.ball.pending_corner_teleports);
            for station in stations {
                if let Some(idx) = field.player_index(station.player_id) {
                    let p = &mut field.players[idx];
                    let from = p.position;
                    Self::snap_to_station(&mut p.position, &mut p.velocity, station.position);
                    #[cfg(feature = "match-logs")]
                    {
                        tc::PlayerTeleportCensus::note(
                            tc::PSITE_CORNER_STATION,
                            from,
                            station.position,
                        );
                        println!(
                            "[FC_Sim][RESTART_POSITION] event=SNAPPED origin=Corner player_id={} from_x={:.2} from_y={:.2} to_x={:.2} to_y={:.2} role={:?}",
                            p.id,
                            from.x,
                            from.y,
                            station.position.x,
                            station.position.y,
                            station.role,
                        );
                    }
                    #[cfg(not(feature = "match-logs"))]
                    let _ = from;
                    if station.role == CornerRole::BoxAttacker {
                        p.transition_to(
                            PlayerState::Defender(DefenderState::AttackingCorner),
                            TransitionSource::SetPiece,
                        );
                    } else {
                        p.set_piece_station = Some(station.position);
                    }
                }
            }
        }

        Self::keep_opponents_off(field);

        // Every awarded restart is an atomic placement, not a player chase.
        // Corner kicks may have a distinct legal take_from (the arc); all
        // other restarts use their awarded spot. Apply this after the shape
        // planner so the taker is the final authority at the ball.
        if let Some(mut restart) = field.ball.awaiting_restart {
            let awarded_spot = restart.spot;
            let legal_take_from = restart.take_from.take();
            let target = legal_take_from.unwrap_or(awarded_spot);
            #[cfg(feature = "match-logs")]
            println!(
                "[FC_Sim][RESTART_POSITION] event=BALL_SNAPPED origin={:?} taker_id={} ball_from=({:.2},{:.2},{:.2}) awarded_spot=({:.2},{:.2},{:.2}) legal_take_from={:?} target=({:.2},{:.2},0.00)",
                restart.origin,
                restart.taker_id,
                field.ball.position.x,
                field.ball.position.y,
                field.ball.position.z,
                awarded_spot.x,
                awarded_spot.y,
                awarded_spot.z,
                legal_take_from.map(|spot| (spot.x, spot.y, spot.z)),
                target.x,
                target.y,
            );
            restart.spot = target;
            restart.settled = true;
            restart.carrying = false;
            restart.settled_tick = Some(restart.awarded_tick);
            field.ball.awaiting_restart = Some(restart);
            field.ball.position = Vector3::new(target.x, target.y, 0.0);
            field.ball.velocity = Vector3::zeros();
            field.ball.spin = Vector3::zeros();
            field.ball.current_owner = None;

            if let Some(idx) = field.player_index(restart.taker_id)
                && !field.players[idx].off_pitch
            {
                let player = &mut field.players[idx];
                let from = player.position;
                let moved = (from - target).norm_squared() > 0.01
                    || player.velocity.norm_squared() > 0.0001;
                if moved {
                    #[cfg(feature = "match-logs")]
                    {
                        tc::PlayerTeleportCensus::note_firing(tc::PSITE_SET_PIECE);
                        tc::PlayerTeleportCensus::note(tc::PSITE_SET_PIECE, from, target);
                        println!(
                            "[FC_Sim][RESTART_POSITION] event=IMMEDIATE origin={:?} player_id={} from_x={:.2} from_y={:.2} to_x={:.2} to_y={:.2}",
                            restart.origin, player.id, from.x, from.y, target.x, target.y,
                        );
                    }
                }
                player.position = target;
                player.velocity = Vector3::zeros();
                player.in_state_time = 0;
                if player.set_piece_station.is_some() {
                    player.set_piece_station = Some(target);
                }
            }
        }

        Self::clear_expired_corner_stations(field);
    }

    /// Anyone who walks where the laws do not let him while a free kick or
    /// a penalty waits is sent back out. See [`RestartShape::restraint`].
    fn keep_opponents_off(field: &mut MatchField) {
        let Some((origin, taker_id, spot)) = field.ball.untaken_set_piece() else {
            return;
        };
        // Stage the complete dead-ball picture once, not just the
        // opponents who violate a retreat rule. The shape planner chooses
        // specialist stations (wall, penalty-area runners, throw options,
        // goal-kick clearance); everyone without a special job holds the
        // position they occupied when the whistle stopped play.
        //
        // Corners have their own role-aware planner above: its BoxAttacker
        // stations intentionally transition into a run and must not be
        // converted into static holds here.
        if origin != PassOriginRestart::Corner {
            let mut layout = RestartShape::plan(
                origin,
                &field.players,
                taker_id,
                spot,
                field.size.width as f32,
                field.size.height as f32,
            );
            for player in field.players.iter().filter(|player| {
                player.id != taker_id && !player.off_pitch && player.set_piece_station.is_none()
            }) {
                if !layout.iter().any(|station| station.player_id == player.id) {
                    layout.push(RestartStation {
                        player_id: player.id,
                        position: player.position,
                    });
                }
            }
            for station in layout {
                if let Some(idx) = field.player_index(station.player_id) {
                    let player = &mut field.players[idx];
                    if player.set_piece_station.is_some() {
                        continue;
                    }
                    let from = player.position;
                    Self::snap_to_station(
                        &mut player.position,
                        &mut player.velocity,
                        station.position,
                    );
                    player.set_piece_station = Some(station.position);
                    #[cfg(feature = "match-logs")]
                    println!(
                        "[FC_Sim][RESTART_POSITION] event=SNAPPED origin={:?} player_id={} from_x={:.2} from_y={:.2} to_x={:.2} to_y={:.2}",
                        origin, player.id, from.x, from.y, station.position.x, station.position.y,
                    );
                    #[cfg(not(feature = "match-logs"))]
                    let _ = from;
                }
            }
        }

        let mut stations = RestartShape::restraint(
            origin,
            &field.players,
            taker_id,
            spot,
            field.size.width as f32,
            field.size.height as f32,
        );

        // A penalty station remains authoritative for the whole dead-ball
        // setup. Once a player has been snapped outside the area/arc, the
        // live restraint planner no longer returns him; without reusing the
        // stored station, the next light tick lets his open-play velocity
        // carry him back toward the penalty area.
        if origin == PassOriginRestart::Penalty {
            for player in field
                .players
                .iter()
                .filter(|player| player.id != taker_id && !player.off_pitch)
            {
                let Some(position) = player.set_piece_station else {
                    continue;
                };
                if let Some(existing) = stations
                    .iter_mut()
                    .find(|station| station.player_id == player.id)
                {
                    existing.position = position;
                } else {
                    stations.push(RestartStation {
                        player_id: player.id,
                        position,
                    });
                }
            }
        }

        for station in stations {
            if let Some(idx) = field.player_index(station.player_id) {
                let player = &mut field.players[idx];
                let from = player.position;
                let needs_snap = (from - station.position).norm_squared() > 0.01
                    || player.velocity.norm_squared() > 0.0001;
                player.set_piece_station = Some(station.position);
                if !needs_snap {
                    continue;
                }
                Self::snap_to_station(&mut player.position, &mut player.velocity, station.position);
                #[cfg(feature = "match-logs")]
                println!(
                    "[FC_Sim][RESTART_POSITION] event=SNAPPED origin={:?} player_id={} from_x={:.2} from_y={:.2} to_x={:.2} to_y={:.2}",
                    origin, player.id, from.x, from.y, station.position.x, station.position.y,
                );
                #[cfg(not(feature = "match-logs"))]
                let _ = from;
            }
        }
    }

    /// Box census at the instant the shape goes up — one sample per
    /// corner, at a moment that cannot be anything but a corner.
    ///
    /// Its sibling in `resolve_corner_contest` samples the same thing when
    /// the delivery is airborne, which also proves the shape SURVIVED to
    /// the cross — but that resolver fires on the first airborne,
    /// ownerless tick with a live `Corner` origin, and the origin outlives
    /// the set piece. A ball hooked up two seconds later, by then at the
    /// other end, is sampled as if it were the delivery. That is what puts
    /// the occasional 1-defender reading in the delivery census, and it is
    /// a measurement artefact rather than a deserted goalmouth. Reading
    /// both is what tells the two apart.
    /// The box census, on the tick the kick becomes takeable and only
    /// then.
    ///
    /// ⚠ **Called from the tick loop, not from the drain.** The drain runs
    /// twice per full tick — once after `play_ball` and once after
    /// dispatch — so a census inside it counted every corner twice; and it
    /// has to be reached from the LIGHT tick as well, where the ball is
    /// updated but the players only move, or half the sample is lost.
    ///
    /// It also has to fire at the KICK, not at the award. Those used to be
    /// the same tick. They are now several seconds apart with the walk-in
    /// in between, and read at the award it would report the open-play
    /// shape the corner was won from — which is the very thing
    /// `CornerShape` exists to replace — and report it as a success.
    #[cfg(feature = "match-logs")]
    pub(crate) fn note_corner_setup_box_if_taken(field: &MatchField) {
        if field
            .ball
            .corner_shape
            .is_some_and(|s| s.live_tick == Some(field.ball.current_tick_cached))
        {
            Self::note_corner_setup_box(field);
        }
    }

    #[cfg(feature = "match-logs")]
    fn note_corner_setup_box(field: &MatchField) {
        let Some(shape) = field.ball.corner_shape else {
            return;
        };
        let Some(taker) = field.players.iter().find(|p| p.id == shape.taker_id) else {
            return;
        };
        let attacking_side = taker.side;
        let field_height = field.size.height as f32;
        // The corner is taken at a flag, so the defended goal is the near one.
        let goal_x = if field.ball.position.x < field.size.width as f32 * 0.5 {
            0.0
        } else {
            field.size.width as f32
        };
        let (mut defenders, mut attackers) = (0u32, 0u32);
        for p in field.players.iter() {
            if p.off_pitch
                || p.tactical_position.current_position.is_goalkeeper()
                || !CornerShape::is_in_penalty_area(p.position, goal_x, field_height)
            {
                continue;
            }
            if p.side == attacking_side {
                attackers += 1;
            } else {
                defenders += 1;
            }
        }
        SetPieceDiag::note_corner_setup_box(defenders, attackers);
        // ⚠ **Per-player probe, `OF_CORNER_PROBE=1`.** The aggregate says
        // how many are in the box; only this says WHY the ones that are
        // not are not — and the two answers need opposite fixes. It is
        // what solved the walked corner: every stationed man read
        // `st 3u him=IN station=IN` (standing on his station, arrived),
        // while the two pushed-up centre-backs read `NO-STATION
        // Defender(Covering)`. Nobody was slow; two men had left.
        //
        // Kept because the corner shape has three independent ways to
        // fail — a station outside the box, a man who never arrives, and
        // a man whose state walked him out of it — and the box count
        // cannot tell them apart.
        if var("OF_CORNER_PROBE").is_ok() {
            let mut line = String::new();
            for p in field.players.iter() {
                if p.side != attacking_side || p.tactical_position.current_position.is_goalkeeper()
                {
                    continue;
                }
                let inbox = CornerShape::is_in_penalty_area(p.position, goal_x, field_height);
                let where_he_is = if inbox { "IN" } else { "out" };
                match p.set_piece_station {
                    Some(s) => line.push_str(&format!(
                        " [{} st {:.0}u him={where_he_is} station={}]",
                        p.id,
                        (p.position - s).xy().magnitude(),
                        if CornerShape::is_in_penalty_area(s, goal_x, field_height) {
                            "IN"
                        } else {
                            "out"
                        }
                    )),
                    None => line.push_str(&format!(
                        " [{} NO-STATION {:?} {where_he_is}]",
                        p.id, p.state
                    )),
                }
            }
            println!("CORNERPROBE att_in_box={attackers}{line}");
        }
    }

    /// Release the corner shape once the corner is over.
    ///
    /// Three ways out, and each covers a case the others miss.
    ///
    /// **First contact** is the honest end of a set piece: the moment
    /// anybody heads, blocks, claims or clears the delivery, the corner is
    /// over and what follows is open play. The taker's own touch is
    /// stamped at the award, on the same tick the stations are armed, so
    /// any strictly later touch is somebody else on the ball.
    ///
    /// **The restart origin leaving `Corner`** is what a clean reception
    /// clears, and what every other corner-aware read in the engine keys
    /// off. Kept because it is the condition the rest of the corner code
    /// agrees on.
    ///
    /// **The deadline** is what stops the other two deadlocking. Both are
    /// events that require somebody to reach the ball, and the pin is what
    /// keeps everybody standing still — so a delivery cleared out of the
    /// box, or one that sails over everyone, satisfies neither and the pin
    /// never lifts. Measured before the deadline landed: a mean **held
    /// shape of about seven seconds per corner**, against a corner that is
    /// over in one or two.
    fn clear_expired_corner_stations(field: &mut MatchField) {
        let Some(shape) = field.ball.corner_shape else {
            // A free kick, a penalty or a throw-in keeps its shape while it
            // waits, a throw while the ball is still in the thrower's hands
            // and a free kick or a penalty until it is kicked.
            let waiting = field
                .ball
                .awaiting_restart
                .is_some_and(|restart| RestartShape::is_shaped(restart.origin));
            if waiting
                || field.ball.throw_in_taker.is_some()
                || field.ball.set_piece_kicker.is_some()
            {
                return;
            }
            // ⚠ **NO CORNER, SO NOBODY MAY HOLD A STATION — and this used
            // to be a bare `return`.**
            //
            // It was safe for exactly as long as the corner was the only
            // restart with a `take_from`: the carry leg writes
            // `pending_restart_station`, that is the sole producer of
            // `MatchPlayer::set_piece_station`, and this function was the
            // sole consumer. Every restart has a carry leg now
            // ([`RunOff`](crate::r#match::engine::ball::ball::RunOff)), so
            // a throw-in or a goal kick stamps a station and nothing on
            // the pitch ever takes it off again — not the half-time reset,
            // not the goal reset.
            //
            // It then lies dormant until the next CORNER, because
            // `SetPieceHold::apply` bails on `pass_origin_restart != Corner`
            // — a guard exactly the wrong way round for this. Measured:
            // the keeper carries a goal kick in from `(6, 199.8)`, keeps
            // that station, and on the next corner `hold_weight` returns
            // 1.0 for a man 270 u from the flag, replacing his velocity
            // outright and walking him 12 m off his line onto an hour-old
            // goal-kick spot while the cross comes in.
            //
            // Sweeping is the whole fix: a station exists only while a
            // corner shape is live, or for the one man carrying a dead
            // ball back to its spot right now.
            let carrier = field
                .ball
                .awaiting_restart
                .filter(|restart| restart.carrying)
                .map(|restart| restart.taker_id);
            for player in field.players.iter_mut() {
                if Some(player.id) != carrier {
                    player.set_piece_station = None;
                }
            }
            return;
        };
        // **Still being set up.** The taker is fetching the ball or
        // carrying it to the arc, so the kick has not been taken — and
        // neither of the two release conditions can be reached from here:
        // first contact needs somebody to touch a ball nobody may touch,
        // and the ball's last toucher is still whoever put it out, which
        // reads as "first contact" the moment the test is applied. The
        // shape holds for the whole walk-in, which is the only time the
        // players are actually walking into it. `AwaitedRestart` carries
        // its own timeout, so this cannot deadlock behind a taker who
        // never arrives.
        if field
            .ball
            .awaiting_restart
            .is_some_and(|r| r.origin == PassOriginRestart::Corner)
        {
            return;
        }
        // **He is still standing over it.** The kick has not been taken,
        // so the delivery's clock has not started: keep re-stamping the
        // deadline's origin onto now, exactly as the go-live re-stamp in
        // `AwaitedRestart::take_from` does for the walk-in.
        //
        // The deadline is sized off what a corner PHYSICALLY takes once
        // the ball is in the air — the flight and the moment somebody
        // attacks it — and the seconds a taker spends set over a dead ball
        // are a stoppage, which is precisely when the other twenty-one are
        // meant to be walking into the shape. Measured before this: the
        // shape was released by the deadline on 81% of corners in the
        // fourth tier and 56% in the first, i.e. the box emptied before
        // the cross was met in most corners at every level of the pyramid.
        //
        // Bounded, because "he never strikes it" has to terminate. Past
        // the set-up ceiling the corner is not a corner any more and falls
        // through to the release below.
        //
        // ⚠ It has to be the ORIGINAL dead ball he is still standing over,
        // not a ball that came back to him. A short corner played to a
        // team-mate and returned would otherwise re-pin the whole shape
        // for another set-up window, in the middle of open play.
        let now = field.ball.current_tick_cached;
        // The taker is the only man who may touch the ball without ending
        // the set piece: the award stamps him as last toucher, and so does
        // his own delivery (a cross is a deliberate kick). Anybody else on
        // it is first contact.
        let only_the_taker_has_touched_it = field.ball.last_touch_player_id == Some(shape.taker_id);
        let corner_still_live = field.ball.pass_origin_restart == PassOriginRestart::Corner
            && only_the_taker_has_touched_it;
        if CornerDeadline::armed()
            && corner_still_live
            && field.ball.current_owner == Some(shape.taker_id)
        {
            let since_live = now.saturating_sub(shape.live_tick.unwrap_or(shape.armed_tick));
            if since_live < CornerDeadline::SETUP_MAX_TICKS {
                if let Some(s) = field.ball.corner_shape.as_mut() {
                    s.armed_tick = now;
                }
                return;
            }
        }
        let held = now.saturating_sub(shape.armed_tick);
        if corner_still_live && held < CornerDeadline::TICKS {
            return;
        }
        // `corner_still_live` here means nothing ended it — the deadline
        // did. The harness prints that share so the ceiling stays visible
        // as a backstop rather than quietly becoming the rule.
        #[cfg(feature = "match-logs")]
        SetPieceDiag::note_corner_shape_held(held, corner_still_live);
        for p in field.players.iter_mut() {
            p.set_piece_station = None;
        }
        field.ball.corner_shape = None;
    }
}

#[cfg(test)]
mod restart_station_snap_tests {
    use super::FootballEngine;
    use nalgebra::Vector3;

    #[test]
    fn dead_ball_station_snap_sets_exact_position_and_clears_velocity() {
        let mut position = Vector3::new(12.0, 18.0, 0.0);
        let mut velocity = Vector3::new(0.7, -0.2, 0.0);
        let station = Vector3::new(420.0, 250.0, 0.0);

        FootballEngine::<0, 0>::snap_to_station(&mut position, &mut velocity, station);

        assert_eq!(position, station);
        assert_eq!(velocity, Vector3::zeros());
    }
}

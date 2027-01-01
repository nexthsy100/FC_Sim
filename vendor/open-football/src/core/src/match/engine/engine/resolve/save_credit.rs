//! **Crediting a save the physics already made.** `try_save_shot` in the
//! ball layer changes the ball's state mid-flight but cannot reach the
//! two players involved, so it leaves the pair on `Ball` and this drains
//! it — firing the keeper's save stat and the shooter's on-target stat,
//! exactly the events the GK state machine would have emitted had the
//! physics save not pre-empted it.

use crate::r#match::SaveOutcome;
use crate::r#match::engine::engine::*;
use crate::r#match::engine::psychology::PositiveEvent;
use std::mem::take;
#[cfg(feature = "match-logs")]
use std::sync::atomic::Ordering;

impl<const W: usize, const H: usize> FootballEngine<W, H> {
    /// Consume `Ball::pending_save_credit` left behind by the physics
    /// save (`try_save_shot`). When the keeper actually changed ball
    /// state mid-flight (catch, safe parry, dangerous parry), this fires
    /// the save stat for the keeper and the on-target stat for the
    /// shooter — matching the events the GK state machine would have
    /// emitted if the physics save hadn't pre-empted it.
    /// A save of a chance at least this likely to beat an ordinary keeper
    /// is a big save — one a keeper feels.
    const BIG_SAVE_XGOT: f32 = 0.35;

    pub(crate) fn apply_pending_save_credit(field: &mut MatchField, context: &mut MatchContext) {
        let Some((keeper_id, shooter_id)) = field.ball.pending_save_credit.take() else {
            return;
        };
        let on_frame = take(&mut field.ball.pending_save_on_frame);
        // One pass over the 22-player list resolves both ids. The team-
        // mismatch guard is defence in depth against any accidental
        // same-team shooter — deflections through the save handler
        // should already have been filtered upstream.
        #[cfg(feature = "match-logs")]
        let observation_shot_id = field.ball.pending_save_observation_shot_id.take();
        #[cfg(feature = "match-logs")]
        let resolved_observation_shot_id = observation_shot_id
            .filter(|(shooter, tick)| *shooter > 0 && *tick > 0)
            .or_else(|| {
                let shooter = field.ball.last_shot_shooter_id.unwrap_or(shooter_id);
                let tick = field.ball.last_shot_struck_tick;
                (shooter > 0 && tick > 0).then_some((shooter, tick))
            });
        #[cfg(feature = "match-logs")]
        {
            let save_model_snapshot = field.ball.pending_save_observation_log.take();
            let body_save_snapshot = field.ball.pending_save_body_log.take();
            let save_model_snapshot_observed = save_model_snapshot.is_some();
            let body_save_snapshot_observed = body_save_snapshot.is_some();
            let physics_contact_save = save_model_snapshot.as_deref().is_some_and(|snapshot| {
                snapshot
                    .split_whitespace()
                    .any(|field| field == "result=CONTACT_SAVE")
            });
            let physics_beaten = save_model_snapshot.as_deref().is_some_and(|snapshot| {
                snapshot
                    .split_whitespace()
                    .any(|field| field == "result=BEATEN")
            });
            if let Some(snapshot) = save_model_snapshot {
                // Re-emit the exact SaveModel roll at credit delivery.
                match_log_info!("{}", snapshot);
            } else if body_save_snapshot.is_none() {
                if let Some((missing_shooter, missing_tick)) = resolved_observation_shot_id {
                    match_log_info!(
                        "SHOT_OUTCOME_SAVE_SNAPSHOT_MISSING shot_id={}:{} shooter={} goalkeeper={} reason=NO_PENDING_PHYSICS_SNAPSHOT",
                        missing_shooter,
                        missing_tick,
                        shooter_id,
                        keeper_id,
                    );
                } else {
                    // Do not invent a shot key from reset dead-ball metadata.
                    match_log_info!(
                        "SHOT_OUTCOME_SAVE_SNAPSHOT_MISSING shooter={} goalkeeper={} reason=NO_PENDING_PHYSICS_SNAPSHOT shot_key=UNAVAILABLE",
                        shooter_id,
                        keeper_id,
                    );
                }
            }
            let handling_snapshot = field.ball.pending_save_handling_log.take();
            let handling_snapshot_observed = handling_snapshot.is_some();
            if let Some(handling) = handling_snapshot {
                match_log_info!("{}", handling);
            } else if physics_contact_save {
                if let Some((missing_shooter, missing_tick)) = resolved_observation_shot_id {
                    match_log_info!(
                        "SHOT_OUTCOME_HANDLING_SNAPSHOT_MISSING shot_id={}:{} shooter={} goalkeeper={} reason=NO_PENDING_HANDLING_OBSERVATION",
                        missing_shooter,
                        missing_tick,
                        shooter_id,
                        keeper_id,
                    );
                }
            }
            let deflection_snapshot = field.ball.pending_save_deflection_log.take();
            let deflection_snapshot_observed = deflection_snapshot.is_some();
            if let Some(deflection) = deflection_snapshot {
                match_log_info!("{}", deflection);
            } else if physics_beaten {
                if let Some((missing_shooter, missing_tick)) = resolved_observation_shot_id {
                    match_log_info!(
                        "SHOT_OUTCOME_DEFLECTION_SNAPSHOT_MISSING shot_id={}:{} shooter={} goalkeeper={} reason=NO_PENDING_DEFLECTION_OBSERVATION",
                        missing_shooter,
                        missing_tick,
                        shooter_id,
                        keeper_id,
                    );
                }
            }
            if let Some(body) = body_save_snapshot {
                match_log_info!("{}", body);
            }
            let contact_snapshot = field.ball.pending_save_contact_log.take();
            let contact_snapshot_observed = contact_snapshot.is_some();
            let save_path = match (save_model_snapshot_observed, body_save_snapshot_observed) {
                (true, true) => "SAVE_MODEL_PLUS_KEEPER_BODY",
                (true, false) => "SAVE_MODEL",
                (false, true) => "KEEPER_BODY",
                (false, false) => "UNCLASSIFIED",
            };
            if let Some((shot_shooter_id, shot_tick)) = resolved_observation_shot_id {
                match_log_info!(
                    "SHOT_OUTCOME_SAVE_PATH shot_id={}:{} shooter={} goalkeeper={} path={} save_model_snapshot={} body_save_snapshot={} handling_snapshot={} deflection_snapshot={} contact_snapshot={} pending_credit=true on_frame={}",
                    shot_shooter_id,
                    shot_tick,
                    shooter_id,
                    keeper_id,
                    save_path,
                    save_model_snapshot_observed,
                    body_save_snapshot_observed,
                    handling_snapshot_observed,
                    deflection_snapshot_observed,
                    contact_snapshot_observed,
                    on_frame,
                );
            } else {
                match_log_info!(
                    "SHOT_OUTCOME_SAVE_PATH_UNKEYED shooter={} goalkeeper={} path={} save_model_snapshot={} body_save_snapshot={} handling_snapshot={} deflection_snapshot={} contact_snapshot={} pending_credit=true on_frame={}",
                    shooter_id,
                    keeper_id,
                    save_path,
                    save_model_snapshot_observed,
                    body_save_snapshot_observed,
                    handling_snapshot_observed,
                    deflection_snapshot_observed,
                    contact_snapshot_observed,
                    on_frame,
                );
            }
            if let Some(contact) = contact_snapshot {
                match_log_info!("{}", contact);
            } else if let Some((missing_shooter, missing_tick)) = resolved_observation_shot_id {
                match_log_info!(
                    "SHOT_OUTCOME_SAVE_CONTACT_SNAPSHOT_MISSING shot_id={}:{} shooter={} goalkeeper={} reason=NO_PENDING_KEEPER_CONTACT",
                    missing_shooter,
                    missing_tick,
                    shooter_id,
                    keeper_id,
                );
            } else {
                match_log_info!(
                    "SHOT_OUTCOME_SAVE_CONTACT_SNAPSHOT_MISSING shooter={} goalkeeper={} reason=NO_PENDING_KEEPER_CONTACT shot_key=UNAVAILABLE",
                    shooter_id,
                    keeper_id,
                );
            }
        }
        let Some((keeper_idx, shooter_idx)) = field.two_player_indices(keeper_id, shooter_id)
        else {
            #[cfg(feature = "match-logs")]
            save_accounting_stats::PENDING_LOST_NO_PLAYER.fetch_add(1, Ordering::Relaxed);
            return;
        };
        let keeper_team = field.players[keeper_idx].team_id;
        let shooter_team = field.players[shooter_idx].team_id;
        if keeper_team == shooter_team {
            #[cfg(feature = "match-logs")]
            save_accounting_stats::PENDING_LOST_SAME_TEAM.fetch_add(1, Ordering::Relaxed);
            return;
        }
        let shot_xg = field.ball.last_shot_xgot;
        // The keeper carries the save out himself: diving, it lands him
        // with the ball or without it; on his feet, his next decision takes
        // a held ball into his body. See `MatchPlayer::on_save_outcome`.
        let held = field.ball.current_owner == Some(keeper_id);
        field.players[keeper_idx].on_save_outcome(if held {
            SaveOutcome::Held
        } else {
            SaveOutcome::Loose
        });
        // Read the outcome BEFORE resetting it — the accounting block at the
        // bottom of this function needs it, and resetting here first is why
        // the table kept reporting `parry 0` while the parry branch was
        // demonstrably firing 3662 times per 200 matches.
        let save_site = field.ball.pending_save_site;
        field.ball.pending_save_site = 1;
        let _ = save_site; // only read by the `match-logs` accounting below
        let spot_kick = take(&mut field.ball.pending_save_spot_kick);
        // Going wide or over: he still touched it, but it kept nothing out.
        if !on_frame {
            #[cfg(feature = "match-logs")]
            save_accounting_stats::PENDING_OFF_FRAME.fetch_add(1, Ordering::Relaxed);
            field.ball.clear_shot_metadata();
            return;
        }
        {
            let gk = &mut field.players[keeper_idx];
            // The GK denied a shot worth `shot_xg` xG — books the save,
            // the shot faced, and both xG ledgers in one call so they
            // cannot drift apart (see `note_shot_faced`).
            gk.statistics.note_shot_faced(shot_xg, true);
        }
        field.players[shooter_idx].memory.credit_shot_on_target();
        #[cfg(feature = "match-logs")]
        {
            if let Some((shot_shooter_id, shot_tick)) = resolved_observation_shot_id {
                match_log_info!(
                    "SHOT_OUTCOME_CREDIT shot_id={}:{} shooter={} goalkeeper={} outcome=SAVE source=PHYSICS_SAVE_CREDIT",
                    shot_shooter_id,
                    shot_tick,
                    shooter_id,
                    keeper_id,
                );
            } else {
                // The stat credit still happened, but without the original
                // strike key it must not be joined to a guessed shot.
                match_log_info!(
                    "SHOT_OUTCOME_CREDIT_KEY_MISSING shooter={} goalkeeper={} outcome=SAVE source=PHYSICS_SAVE_CREDIT",
                    shooter_id,
                    keeper_id,
                );
            }
        }
        if shot_xg >= Self::BIG_SAVE_XGOT {
            context.psychology.record_positive(
                keeper_id,
                PositiveEvent::BigSave,
                context.current_tick(),
            );
        }
        if spot_kick {
            context.penalty_saves.push(keeper_id);
        }
        // Shot has resolved (saved). Drop the metadata so any
        // subsequent goal / save event can't double-credit. The giveaway
        // ledger stays open: a rebound goal is still the giver's error.
        field.ball.clear_shot_metadata();
        #[cfg(feature = "match-logs")]
        {
            use std::sync::atomic::Ordering;
            // Book it under the outcome the physics actually produced —
            // catch, or either flavour of parry. This used to hard-code the
            // "catch" bucket because the outcome wasn't carried across, so
            // the table read `parry 0` and looked like parried shots were
            // never credited at all. See `Ball::pending_save_site`.
            let site = (save_site as usize).min(save_accounting_stats::SITE_LABELS.len() - 1);
            save_accounting_stats::SAVES_CREDITED[site].fetch_add(1, Ordering::Relaxed);
            save_accounting_stats::ON_TARGET_PAIRED[site].fetch_add(1, Ordering::Relaxed);
            // `note_shot_faced` was called above, so this column has to move
            // with it — the physics path used to leave it behind, which is
            // why `shots_faced` matched `saves` only by accident.
            save_accounting_stats::SHOTS_FACED_INC[site].fetch_add(1, Ordering::Relaxed);
            save_accounting_stats::PENDING_DELIVERED.fetch_add(1, Ordering::Relaxed);
        }
    }
}

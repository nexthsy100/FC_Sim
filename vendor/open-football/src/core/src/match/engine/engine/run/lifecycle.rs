//! **The match lifecycle** — the `play()` entry points and the config
//! they build, plus the resumable per-state loop that advances one `MatchState`.

use crate::FormationFamiliarity;
use crate::r#match::BallZone;
use crate::r#match::CompetitionKind;
#[cfg(feature = "match-logs")]
use crate::r#match::TransitionGraph;
use crate::r#match::engine::context::MatchEngineConfig;
use crate::r#match::engine::engine::phase_prof::PhaseProf;
use crate::r#match::engine::engine::run::shootout::Shootout;
#[cfg(feature = "match-stub")]
use crate::r#match::engine::engine::run::stub::StubMatch;
use crate::r#match::engine::engine::*;
use crate::r#match::engine::goal::GoalSequence;
use crate::r#match::engine::result::{DeadTime, PeriodKind, PlayingTime};
use crate::r#match::engine::substitution::substitutions::Substitutions;
use crate::r#match::engine::teamplay::standard::MatchStandard;
use crate::r#match::engine::touchline::SubstitutionBreak;
use crate::r#match::events::EventCollection;

/// Stable-play interval between team tactical refreshes.
const BASE_TACTICAL_INTERVAL_TICKS: u32 = 25;
/// Faster interval used inside a transition window.
const TRANSITION_TACTICAL_INTERVAL_TICKS: u32 = 10;
/// How long a possession / score / zone swing keeps the fast cadence.
const TRANSITION_WINDOW_TICKS: u32 = 40;
/// A shot released before the final whistle is allowed to reach a terminal state.
/// The ball's own fate census times out after 400 physics ticks.
const PERIOD_END_SHOT_DRAIN_MAX_TICKS: usize = 401;

impl<const W: usize, const H: usize> FootballEngine<W, H> {
    pub fn new() -> Self {
        FootballEngine {}
    }

    #[allow(unreachable_code)]
    pub fn play(
        left_squad: MatchSquad,
        right_squad: MatchSquad,
        match_recordings: bool,
        is_friendly: bool,
        is_knockout: bool,
    ) -> MatchResultRaw {
        let config = MatchEngineConfig {
            match_recordings,
            competition: Self::competition_of(is_friendly),
            is_knockout,
            ..Default::default()
        };
        Self::play_with_config(left_squad, right_squad, config)
    }

    /// Seeded entry point. Compatibility wrapper around
    /// `play_with_config`. `seed = Some(_)` pins the engine's owned
    /// RNG (substitution timing, penalty shootout, foul card rolls,
    /// corner aerial contest, every converted player decision).
    /// `None` falls back to OS entropy, matching legacy behaviour.
    #[allow(unreachable_code)]
    pub fn play_seeded(
        left_squad: MatchSquad,
        right_squad: MatchSquad,
        match_recordings: bool,
        is_friendly: bool,
        is_knockout: bool,
        seed: Option<u64>,
    ) -> MatchResultRaw {
        let config = MatchEngineConfig {
            seed,
            match_recordings,
            competition: Self::competition_of(is_friendly),
            is_knockout,
            ..Default::default()
        };
        Self::play_with_config(left_squad, right_squad, config)
    }

    /// The competition the flag-only entry points stand for: a friendly,
    /// or an ordinary league match.
    fn competition_of(is_friendly: bool) -> CompetitionKind {
        if is_friendly {
            CompetitionKind::Friendly
        } else {
            CompetitionKind::League
        }
    }

    /// Full-config entry point. Lets the caller inject seed, fixture
    /// date, environment (weather/pitch/crowd/importance/derby),
    /// referee profile, friendly/knockout flags, and the
    /// match_recordings switch in one place — instead of patching the
    /// context after construction. Required by the calibration harness
    /// to run a real rainy match or a strict-referee fixture, and by
    /// any replay test that needs exact-seed control over today's
    /// date.
    #[allow(unreachable_code)]
    pub fn play_with_config(
        left_squad: MatchSquad,
        right_squad: MatchSquad,
        config: MatchEngineConfig,
    ) -> MatchResultRaw {
        // Skip the simulation and draw the result from the squads — see
        // the `match-stub` feature in `core/Cargo.toml`.
        #[cfg(feature = "match-stub")]
        {
            return Self::play_stub(left_squad, right_squad, &config);
        }

        let mut session = LiveMatchSession::<W, H>::new(left_squad, right_squad, config);
        while !session.advance(usize::MAX) {}
        session.into_result()
    }

    /// Build the field and context from the two squads: kickoff snapshots,
    /// coach cards, familiarity, standard of football and the chemistry
    /// map, before the first whistle.
    fn prepare_match(
        mut left_squad: MatchSquad,
        mut right_squad: MatchSquad,
        config: &MatchEngineConfig,
    ) -> (MatchField, MatchContext, ResultMatchPositionData) {
        let score = Score::new(left_squad.team_id, right_squad.team_id);

        // Snapshot starting tactics by team-id BEFORE the squads move
        // into `MatchField::new`. The first half always has the home
        // team on the left side, so left == home / right == away here.
        let starting_home_tactic = Some(left_squad.tactics.tactic_type);
        let starting_away_tactic = Some(right_squad.tactics.tactic_type);
        let squad_cards = [left_squad.coach_card, right_squad.coach_card];
        let familiarity = [&left_squad, &right_squad].map(|squad| {
            squad
                .familiarity
                .unwrap_or_else(|| FormationFamiliarity::settled(squad.tactics.tactic_type))
        });

        let standard = MatchStandard::measure(&mut left_squad, &mut right_squad);
        let strengths = [&left_squad, &right_squad].map(|squad| {
            MatchStandard::of_side(&TeamSkillAggregates::at_kickoff(squad.main_squad.iter()))
        });
        let fits = [
            SquadFit::of_squads(&left_squad, &right_squad),
            SquadFit::of_squads(&right_squad, &left_squad),
        ];
        let players = MatchPlayerCollection::from_squads(&left_squad, &right_squad);

        let match_position_data = if !config.match_recordings {
            ResultMatchPositionData::empty()
        } else if MatchRuntime::events_mode() {
            ResultMatchPositionData::new_with_tracking().with_scope(MatchRuntime::recording_scope())
        } else {
            ResultMatchPositionData::new().with_scope(MatchRuntime::recording_scope())
        };

        let mut field = MatchField::new(W, H, left_squad, right_squad);

        let mut context = MatchContext::new_with_config(&field, players, score, config);
        // Stash the starting tactics inside the context's match plan so
        // `build_result` can read them — no extra parameters threaded
        // through the state machine.
        context.starting_home_tactic = starting_home_tactic;
        context.starting_away_tactic = starting_away_tactic;
        [context.familiarity_home, context.familiarity_away] = familiarity;
        let seed = context.rng.seed();
        Self::seed_coaches(
            &mut field,
            &mut context,
            squad_cards,
            seed,
            strengths,
            &fits,
        );
        context.standard = Some(standard);
        for p in &field.players {
            context.seed_psychology(p);
        }

        // Seed the chemistry map from the kickoff XI of each side.
        // Pair scores stay constant for the match — live events could
        // adjust them, but the initial baseline is what feeds the pass
        // evaluator's one-touch bonus from the first whistle.
        let kickoff_eleven: Vec<&MatchPlayer> = field.players.iter().collect();
        context
            .chemistry
            .seed(&kickoff_eleven, field.size.height as f32);

        // Home-crowd arousal — the play-quality half of home advantage.
        // Stamped once on every match player (starters AND bench, so
        // substitutes carry it on) and consumed inside `effective_skill`.
        Self::apply_home_advantage(&mut field, &mut context);

        if MatchRuntime::events_mode() {
            context.enable_logging();
        }

        (field, context, match_position_data)
    }

    /// Hand each head coach the card, plan and opening outlook for his
    /// side, in the order the match expects.
    fn seed_coaches(
        field: &mut MatchField,
        context: &mut MatchContext,
        squad_cards: [Option<CoachCard>; 2],
        seed: u64,
        strengths: [f32; 2],
        fits: &[SquadFit; 2],
    ) {
        let pins = TeamPins::current();
        let [home_outlook, away_outlook] = Outlook::for_fixture(
            strengths,
            &context.environment,
            context.is_knockout,
            context.is_friendly,
        );
        context.coach_home.on_kickoff(
            CoachCard::in_charge(pins.coach(true), squad_cards[0], seed, field.home_team_id),
            home_outlook,
            &fits[0],
            pins.plan,
        );
        context.coach_away.on_kickoff(
            CoachCard::in_charge(
                pins.coach(false),
                squad_cards[1],
                seed,
                context.field_away_team_id,
            ),
            away_outlook,
            &fits[1],
            pins.plan,
        );
    }

    /// Stamp the crowd-arousal multiplier onto every player, starters and
    /// bench, so substitutes carry the same home edge on.
    fn apply_home_advantage(field: &mut MatchField, context: &mut MatchContext) {
        let (home_arousal, away_arousal) = Self::crowd_arousal(context);
        let home_team_id = field.home_team_id;
        for p in field.players.iter_mut().chain(field.substitutes.iter_mut()) {
            p.crowd_arousal = if p.team_id == home_team_id {
                home_arousal
            } else {
                away_arousal
            };
            // MatchContext owns a separate MatchPlayerCollection cloned
            // before MatchField is built. Skill decisions price that copy,
            // so keep the two match snapshots in sync at kickoff.
            context.players.update_player(p.id, p.clone());
            let synced_crowd = context
                .players
                .by_id(p.id)
                .map(|stored| stored.crowd_arousal)
                .unwrap_or(f32::NAN);
            println!(
                "[FC_Sim][HomeAdvantageSkillSync] player_id={} field_crowd={:.5} context_crowd={:.5} match={}",
                p.id,
                p.crowd_arousal,
                synced_crowd,
                (p.crowd_arousal - synced_crowd).abs() < 0.000001
            );
        }
    }

    /// The play-quality half of home advantage: the crowd edge and the
    /// amplitude each side's arousal is allowed to move by.
    fn crowd_arousal(context: &MatchContext) -> (f32, f32) {
        // Scaled by the environment so an empty-stadium friendly confers
        // ~nothing (matching the COVID ghost-game finding that home
        // advantage largely vanishes without crowds) and a packed derby
        // confers the full edge. At the default environment (crowd 0.55
        // × home_advantage 0.50 → edge 0.275) this is home ≈ +3.3% /
        // away ≈ −2.75% effective skill. Magnitude was titrated against
        // the engine's measured response: ±(+1.7/−1.4)% produced a
        // +5.5pp home-win gap at equal strength; the documented real
        // split (~45/25/30, +0.35 home goals) needs roughly double
        // that, landing here. The officiating half (referee marginal
        // calls) stacks on top via `RefereeProfile::home_bias`.
        let home_edge = (context.environment.crowd_intensity * context.environment.home_advantage)
            .clamp(0.0, 1.0);
        // Re-titrated 2026-08-08 (0.12 / 0.07 → 0.26 / 0.15). The
        // comment above records a titration against the engine's
        // measured response, and that response moved: with defenders
        // finally getting goal-side of the ball (`DefensiveRecovery`) a
        // small effective-skill edge converts into far fewer goals than
        // it did when every shot was a one-on-one with the keeper.
        // Re-measured over 3000 matches at the old values the home edge
        // had decayed to **+0.097 goals/match against a real +0.35**,
        // with results at 35.6 / 36.3 / 28.1 against this module's own
        // documented target of 42-48 / 23-30 / 27-34 — home wins 7pp
        // short and draws 6pp long.
        // Re-titrated again 2026-08-11 (0.26 / 0.15 → 0.13 / 0.075). The
        // engine's response to an effective-skill edge moved a SECOND
        // time, and in the opposite direction: with man-marking assigned
        // per-opponent and defenders actually engaging carriers, a small
        // skill edge now compounds through every duel in a possession
        // instead of washing out. Measured at the old values: **70.0 /
        // 25.0 / 5.0** with home 1.77 goals against away 0.43, against
        // this module's documented target of 42-48 / 23-30 / 27-34 and a
        // real home-goal edge of ~+0.35.
        //
        // Re-titrated a THIRD time, 2026-09-06 (0.13 / 0.075 → 0.05 /
        // 0.029), and this one was DECOMPOSED first rather than tuned
        // blind — see `MatchContext::home_flat`, which takes all three
        // declared channels (this one, the tactical press/risk/tempo
        // lift, and `RefereeProfile::home_bias`) to neutral at once.
        //
        // That arm was the thing worth knowing. With every channel off,
        // 400 equal-strength fixtures came out **34.0 / 29.0 / 37.0 with
        // home 1.38 goals against away 1.51** — symmetric to inside the
        // noise, and if anything leaning AWAY. So there is no hidden
        // side-swap bug handing the home team an edge; the whole of the
        // measured **60.5 / 24.0 / 15.5** was these constants, and a
        // 5.8% effective-skill gap was being amplified into +0.87
        // goals a match against a real +0.35.
        //
        // Titrated on the override (400 fixtures an arm, home/away/goal
        // gap): flat −0.13 · 0.050 **+0.37** · 0.070 +0.50 · 0.095 +0.77
        // · 0.130 +0.87. Monotone, and 0.050 lands 47.8 / 25.2 / 27.0
        // against a real 45 / 25 / 30.
        //
        // ⚠ Note what else it lands. Draws came out at 25.2% against a
        // real 25%, from 24.0% here and 29.0% flat. The draw surplus
        // recorded in the titration memo as "the remaining
        // distributional defect" was, at this setting, not a separate
        // mechanism at all: the excess home wins were eating the AWAY
        // wins, and away is the column that was 15pp short.
        //
        // Re-read 2026-10-08 after the dead-ball ledger and the split extra
        // time, 400 seeded fixtures an arm (home goal edge): flat −0.07 ·
        // 0.050 +0.34 · 0.070 +0.26 · 0.095 +0.43. Left at 0.050; the draw
        // surplus that remains (36%) tracks the engine's 2.3 goals a match,
        // not the home edge.
        //
        // Re-read 2026-11-07 after the foul clock became a rate and decisions
        // resolved within their tick, 400 seeded fixtures an arm (home goal
        // edge): 0.050 +0.32 · 0.070 +0.38 · 0.095 +0.61. Left at 0.050, which
        // lands 44.5 / 27.0 / 28.5.
        //
        // The lesson the three re-titrations share: this constant is not
        // a property of home advantage, it is a property of how strongly
        // THIS engine converts skill into goals, so it has to be re-read
        // after any change to the duel model.
        // A/B + titration controls — see `MatchContext::home_flat` and
        // `MatchContext::home_arousal_override`.
        let home_edge = if MatchContext::home_flat() {
            0.0
        } else {
            home_edge
        };
        let (home_gain, away_gain) =
            MatchContext::home_arousal_override().unwrap_or((0.050, 0.029));
        (1.0 + home_gain * home_edge, 1.0 - away_gain * home_edge)
    }

    /// Stub match: the full-time result drawn from the two squads with no
    /// simulation behind it. See [`StubMatch`].
    #[cfg(feature = "match-stub")]
    pub(crate) fn play_stub(
        left_squad: MatchSquad,
        right_squad: MatchSquad,
        config: &MatchEngineConfig,
    ) -> MatchResultRaw {
        StubMatch::new(&left_squad, &right_squad, config).play()
    }

    // ───────────────────────────────────────────────────────────────────────
    // Match state loop
    // ───────────────────────────────────────────────────────────────────────

    /// Celebrate a goal or walk a substitution until its window closes.
    /// Returns `true` when the tick body must be skipped.
    fn run_dead_time(
        field: &mut MatchField,
        context: &mut MatchContext,
        match_data: &mut ResultMatchPositionData,
        state: &mut MatchLoopState,
    ) -> bool {
        if context.total_match_time >= context.dead_ball_until_ms {
            return false;
        }
        // Two cutscenes share the window and never overlap — a
        // substitution cannot be staged inside a celebration (the
        // pass that stages one sits below this `continue`) and a goal
        // cannot be scored inside a substitution (there is no ball
        // physics in either). See `SubstitutionBreak`.
        context.note_tick(PlayingTime::Dead(if context.goal_celebration.is_some() {
            DeadTime::Celebration
        } else {
            DeadTime::Substitution
        }));
        let playing_out = GoalSequence::advance(field, context)
            | SubstitutionBreak::advance_window(field, context);
        if playing_out
            && state.track_positions
            && context.total_match_time >= state.next_position_record_ms
        {
            Self::write_match_positions(field, context.total_match_time, match_data);
            state.next_position_record_ms += Self::POSITION_RECORD_INTERVAL_MS;
        }
        true
    }

    /// Coach evaluation every 500 ticks (~5 seconds of match time), then
    /// the plan changes it makes possible.
    fn run_coach_evaluation(
        field: &mut MatchField,
        context: &mut MatchContext,
        state: &mut MatchLoopState,
        prof_on: bool,
    ) {
        if state.coach_eval_counter < 500 {
            return;
        }
        state.coach_eval_counter = 0;
        let prof_t = prof_on.then(Instant::now);
        Self::evaluate_coaches(field, context);
        Self::decide_plans(field, context);
        if let Some(t) = prof_t {
            PhaseProf::add(PhaseProf::P_COACH, t.elapsed().as_nanos() as u64);
        }
        // Condition-trajectory sampling for the dev harness —
        // average condition per position group per 15-min band.
        // Rides the coach cadence so it costs one 22-player walk
        // every 5 sim-seconds, match-logs builds only.
        #[cfg(feature = "match-logs")]
        {
            #[cfg(feature = "match-logs")]
            use crate::r#match::player::strategies::players::ops::forward_shot_decision::time_band_diag::{self, TimeBandDiag};
            use std::sync::atomic::Ordering;
            let band = TimeBandDiag::band_for_minute((context.total_match_time / 60_000) as u32);
            for p in field.players.iter().filter(|p| !p.off_pitch) {
                let group = match p.tactical_position.current_position.position_group() {
                    crate::PlayerFieldPositionGroup::Goalkeeper => 0,
                    crate::PlayerFieldPositionGroup::Defender => 1,
                    crate::PlayerFieldPositionGroup::Midfielder => 2,
                    crate::PlayerFieldPositionGroup::Forward => 3,
                };
                time_band_diag::COND_SUM_BY_BAND_GROUP[band][group].fetch_add(
                    p.player_attributes.condition.max(0) as u64,
                    Ordering::Relaxed,
                );
                time_band_diag::COND_N_BY_BAND_GROUP[band][group].fetch_add(1, Ordering::Relaxed);
            }
        }
    }

    /// Adaptive tactical cadence: detect a possession / score / attacking-third
    /// transition, then refresh the team tactical state on the faster interval
    /// while the window stays open.
    fn run_tactical_refresh(
        field: &mut MatchField,
        context: &mut MatchContext,
        state: &mut MatchLoopState,
        prof_on: bool,
    ) {
        // Team-level tactical state (phase, possession timers, line
        // height) used a fixed 10-tick cadence. Adaptive cadence:
        // stable possession uses BASE (25 ticks), while a 40-tick
        // window after any transition trigger drops to TRANSITION
        // (10 ticks) so phase/line-height/transition windows still
        // resolve crisply when the game state actually shifts.
        //
        // Triggers (each cheap, no per-tick player walks):
        //   • possession owner team changed
        //   • score changed (goal scored — handled via reset path)
        //   • ball zone moved into / out of attacking third for
        //     either side
        //
        // Set-piece restarts are covered indirectly: kickoff /
        // corner / goal kick all reassign the ball owner, which
        // flips `last_possession_team` and re-opens the window.
        //
        // Cheap fast path: most ticks have the same `current_owner`
        // as the previous tick (passes/dribbles span many ticks).
        // Only re-resolve `team_id` via a 22-element scan when the
        // raw id actually changed since the last evaluation.
        let raw_owner = field.ball.current_owner;
        let current_owner_team = if raw_owner == state.last_owner_id {
            state.last_possession_team
        } else {
            state.last_owner_id = raw_owner;
            raw_owner.and_then(|id| field.players.iter().find(|p| p.id == id).map(|p| p.team_id))
        };
        let possession_changed =
            current_owner_team != state.last_possession_team && current_owner_team.is_some();
        let home_score_now = context.score.home_team.get();
        let away_score_now = context.score.away_team.get();
        let score_changed =
            home_score_now != state.last_home_score || away_score_now != state.last_away_score;
        let home_zone_now = context.tactical_home.ball_zone;
        let away_zone_now = context.tactical_away.ball_zone;
        // Attacking-third entry/exit on either side.
        let zone_changed = matches!(home_zone_now, BallZone::AttackingThird)
            != matches!(state.last_home_zone, BallZone::AttackingThird)
            || matches!(away_zone_now, BallZone::AttackingThird)
                != matches!(state.last_away_zone, BallZone::AttackingThird);
        if possession_changed || score_changed || zone_changed {
            state.transition_window_remaining = TRANSITION_WINDOW_TICKS;
            if possession_changed {
                state.last_possession_team = current_owner_team;
            }
            if score_changed {
                state.last_home_score = home_score_now;
                state.last_away_score = away_score_now;
            }
            if zone_changed {
                state.last_home_zone = home_zone_now;
                state.last_away_zone = away_zone_now;
            }
        }

        let tactical_interval = if state.transition_window_remaining > 0 {
            TRANSITION_TACTICAL_INTERVAL_TICKS
        } else {
            BASE_TACTICAL_INTERVAL_TICKS
        };
        if state.tactical_eval_counter >= tactical_interval {
            let interval = state.tactical_eval_counter;
            state.tactical_eval_counter = 0;
            let prof_t = prof_on.then(Instant::now);
            Self::refresh_tactical_states(field, context, state.tick_ctx.possession, interval);
            if let Some(t) = prof_t {
                PhaseProf::add(PhaseProf::P_TACTICAL, t.elapsed().as_nanos() as u64);
            }
            // refresh_tactical_states may have repointed
            // ball_zone — re-snapshot to avoid spuriously
            // re-triggering the window on the next tick.
            state.last_home_zone = context.tactical_home.ball_zone;
            state.last_away_zone = context.tactical_away.ball_zone;
        }
    }

    /// One live tick: clock note, census, restart wait, ball + player AI,
    /// then the replay-position cursor.
    fn run_live_tick(
        field: &mut MatchField,
        context: &mut MatchContext,
        match_data: &mut ResultMatchPositionData,
        state: &mut MatchLoopState,
    ) {
        // The match clock advances on every period iteration, but this
        // counter advances only when the live ball/player simulation runs.
        context.note_physics_step();
        context.note_tick(field.ball.playing_time(context.current_tick()));
        #[cfg(feature = "match-logs")]
        {
            let tick = context.current_tick();
            context.team_census.sample(&TeamCensusInputs {
                field,
                holder: state.tick_ctx.possession.holder(),
                home_team_id: context.field_home_team_id,
                away_team_id: context.field_away_team_id,
                home_goals: context.score.home_team.get(),
                away_goals: context.score.away_team.get(),
                tick,
                period: context.state.match_state,
                playing_time: field.ball.playing_time(tick),
            });
        }
        if let Some((origin, _)) = field.ball.restart_in_progress() {
            context.note_restart_wait(origin);
        }

        // Full tick: ball + player AI + events
        // Light tick: ball + player movement only (no AI re-evaluation)
        if state.tick_parity & 1 == 0 {
            Self::game_tick_light(
                field,
                context,
                match_data,
                &mut state.tick_ctx,
                &mut state.events,
            );
        } else {
            Self::game_tick_inner(
                field,
                context,
                match_data,
                &mut state.tick_ctx,
                &mut state.events,
            );
        }

        // Replay-position recording, gated by a cursor instead of
        // a per-tick modulo. Same 30 ms cadence as before; just one
        // u64 comparison + add per tick when nothing is being
        // tracked (the dominant production case).
        if state.track_positions && context.total_match_time >= state.next_position_record_ms {
            Self::write_match_positions(field, context.total_match_time, match_data);
            state.next_position_record_ms += Self::POSITION_RECORD_INTERVAL_MS;
        }
    }

    /// Forced medical substitutions run in ANY playing period — real
    /// football replaces an injured player whenever it happens, first half
    /// included. The pass owns the in-match injury roll; first check lands
    /// 3-8 minutes into each period, then every 6-14 minutes.
    fn run_medical_pass(
        field: &mut MatchField,
        context: &mut MatchContext,
        match_data: &mut ResultMatchPositionData,
        state: &mut MatchLoopState,
    ) {
        let medical_enabled = context.state.match_state.is_timed();
        if !medical_enabled {
            return;
        }
        if state.medical_period != Some(context.state.match_state) {
            state.medical_period = Some(context.state.match_state);
            state.next_medical_time_ms =
                context.time.time + context.rng.range_u64(3, 8) * 60 * 1000;
            state.next_medical_check_ms = 0;
        }
        // The ROLL keeps its own clock: it draws from the match RNG,
        // and the stream is shared with every calibrated decision
        // downstream, so moving when it fires moves the whole match.
        if context.time.time >= state.next_medical_time_ms {
            Substitutions::process_injuries(field, context);
            if !state.walk_on {
                Substitutions::process_medical(field, context);
            }
            state.next_medical_time_ms =
                context.time.time + context.rng.range_u64(6, 14) * 60 * 1000;
        }
        // The REPLACEMENTS wait for the ball to be dead, like every
        // other substitution — a physio does not come on while the
        // game is going. Checked once a second of match clock rather
        // than every dead-ball tick: the scan is four walks of the
        // roster and the answer cannot change faster than a player's
        // condition does.
        if state.walk_on
            && context.time.time >= state.next_medical_check_ms
            && Substitutions::play_is_stopped(field)
        {
            let before = context.substitutions.len();
            Substitutions::process_medical(field, context);
            if context.substitutions.len() > before {
                match_data.mark_substitution(context.total_match_time);
            }
            state.next_medical_check_ms = context.time.time + 1_000;
        }
    }

    /// The manager's ROUTINE review of his bench runs from the second
    /// half on, plus extra time when a knockout tie reaches it. Its
    /// clock is deliberately confined to those periods: it is the only
    /// substitution site that draws from `MatchContext::rng`, and a
    /// benchless fixture must keep consuming exactly the stream it
    /// consumed before the pressure model existed.
    fn run_substitution_review(context: &mut MatchContext, state: &mut MatchLoopState) {
        let subs_enabled = context.state.match_state.is_timed()
            && context.state.match_state != MatchState::FirstHalf;
        if !subs_enabled {
            return;
        }
        if !state.sub_times_initialized {
            state.next_sub_time_ms = context.rng.range_u64(10, 20) * 60 * 1000;
            state.sub_times_initialized = true;
        }

        let period_time = context.time.time;
        // **The manager reviews his bench on his own clock, and acts
        // between reviews when the match makes him.**
        //
        // The timer is the routine review: every manager has a plan
        // — "something around the hour" — and this is it, drawn once
        // per period and re-armed each time it fires. What it is
        // NOT, any more, is the thing that decides the minute: that
        // is [`BenchPressure`], read per side inside the pass, and
        // the second condition below is what lets it act without
        // waiting for the next review.
        //
        // Deciding and acting stay two steps, and the split is not
        // stylistic: a change stops the match for its own
        // [`SubstitutionBreak`] window, which must not be the
        // thing that stops it — see
        // [`Substitutions::play_is_stopped`]. Whichever of the two
        // conditions below fires, the change still waits for the
        // ball to be dead.
        //
        // The RE-ARM has to stay on the tick the timer fired: it is
        // an [`MatchContext::rng`] draw, the stream is shared with
        // every calibrated decision in the match, and moving it to
        // the next throw-in would reshuffle every roll downstream of
        // it in matches that never make a substitution at all —
        // every one the calibration harness plays, whose squads have
        // no bench.
        if period_time >= state.next_sub_time_ms {
            state.sub_due = true;
            state.next_sub_time_ms = period_time + context.rng.range_u64(5, 15) * 60 * 1000;
        }
    }

    /// **The look.** Either the review came due, or enough match has
    /// passed since the last look that the pressure could have moved.
    fn run_substitution_look(
        field: &mut MatchField,
        context: &mut MatchContext,
        match_data: &mut ResultMatchPositionData,
        state: &mut MatchLoopState,
    ) {
        // The pass is cheap for a side with nothing to do — it walks its
        // own roster and returns — and returns before touching anything
        // at all for a side with no bench, which is every fixture the
        // calibration harness plays. Rate-limited to a second of match
        // clock so a spell of throw-ins does not re-walk both rosters on
        // every tick: nothing the read depends on moves faster than a
        // player's condition does.
        let look_enabled = context.state.match_state.is_timed();
        let urgent_look = look_enabled && context.time.time >= state.next_sub_look_ms;
        if (state.sub_due || urgent_look)
            && (!state.walk_on || Substitutions::play_is_stopped(field))
        {
            state.sub_due = false;
            state.next_sub_look_ms = context.time.time + 1_000;
            // Deterministic "today" — captured at context
            // construction. Used only for the youth-protection
            // sub branch, where the comparison is age <= 17.
            let today = context.today;
            let per_pass_cap = context.max_substitutions_per_pass;
            // A clipped recording keeps what somebody wants to watch,
            // and a change is one of those — see `mark_substitution`.
            // One mark per stoppage, however many men crossed the
            // line on it: overlapping clips are merged at full time
            // anyway, and a double change is one moment.
            let before = context.substitutions.len();
            Substitutions::process(field, context, per_pass_cap, today);
            if state.walk_on && context.substitutions.len() > before {
                match_data.mark_substitution(context.total_match_time);
            }
        }
    }

    /// Close the period: record stoppage time, then settle a goal that was
    /// still in the net or a substitute still walking.
    fn finish_play_period(
        field: &mut MatchField,
        context: &mut MatchContext,
        match_data: &mut ResultMatchPositionData,
        tick_ctx: &mut GameTickContext,
    ) {
        let (period, length) = match context.state.match_state {
            MatchState::FirstHalf => (PeriodKind::FirstHalf, MATCH_HALF_TIME_MS),
            MatchState::SecondHalf => (PeriodKind::SecondHalf, MATCH_HALF_TIME_MS),
            _ => (PeriodKind::ExtraTime, MATCH_EXTRA_TIME_MS),
        };
        context
            .tally
            .note_added_time(period, context.time.time.saturating_sub(length));

        // Finish a shot that was released before the whistle instead of
        // dropping it at the period boundary. Only the committed ball flight
        // and the keeper's normal light-tick response continue; no new player
        // decisions or match-clock time are advanced.
        if field.ball.cached_shot_target.is_some() {
            let mut events = EventCollection::with_capacity(10);
            let mut drained = 0usize;
            while field.ball.cached_shot_target.is_some()
                && field.ball.awaiting_restart.is_none()
                && field.ball.current_owner.is_none()
                && field.ball.in_net.is_none()
                && drained < PERIOD_END_SHOT_DRAIN_MAX_TICKS
            {
                context.note_simulation_step();
                context.note_physics_step();
                Self::game_tick_light(field, context, match_data, tick_ctx, &mut events);
                drained += 1;
            }
            #[cfg(feature = "match-logs")]
            if drained > 0 {
                let still_in_flight = field.ball.cached_shot_target.is_some()
                    && field.ball.awaiting_restart.is_none()
                    && field.ball.current_owner.is_none()
                    && field.ball.in_net.is_none();
                match_log_info!(
                    "SHOT_OUTCOME_PERIOD_END_DRAIN tick={} drained_ticks={} terminal={} match_time_ms={}",
                    context.current_tick(),
                    drained,
                    !still_in_flight,
                    context.total_match_time,
                );
            }
        }

        GoalSequence::finish(field, context);
        SubstitutionBreak::finish_window(field, context);
    }
}

/// A resumable driver for one playing period. The state that used to be
/// local to play_inner now lives as long as the period, so bounded calls
/// continue the same tick cadence, event queue, timers, and position cursor.
pub(crate) struct PeriodRunner<const W: usize, const H: usize> {
    state: Option<MatchLoopState>,
}

impl<const W: usize, const H: usize> PeriodRunner<W, H> {
    pub fn new(
        field: &mut MatchField,
        context: &mut MatchContext,
        match_data: &ResultMatchPositionData,
    ) -> Self {
        // Half-time is a zero-tick state, but its interval hooks still run
        // exactly once before the state manager advances to the next period.
        if context.state.match_state.is_interval() {
            context.substitution_windows.open_interval();
            context.give_half_time_talks(field);
            FootballEngine::<W, H>::decide_plans(field, context);
            return Self { state: None };
        }

        let initial_t = context.total_match_time;
        let next_position_record_ms =
            (initial_t / FootballEngine::<W, H>::POSITION_RECORD_INTERVAL_MS + 1)
                * FootballEngine::<W, H>::POSITION_RECORD_INTERVAL_MS;
        let track_positions = match_data.is_tracking_positions();
        Self {
            state: Some(MatchLoopState::new(
                field,
                context,
                next_position_record_ms,
                track_positions,
            )),
        }
    }

    /// Advance no more than tick_budget period-clock iterations. Dead-time
    /// celebration/substitution iterations count toward the budget as well:
    /// they advance the authoritative match clock even though no live AI tick
    /// is run. Returns true only once the period has been closed.
    pub(crate) fn advance(
        &mut self,
        field: &mut MatchField,
        context: &mut MatchContext,
        match_data: &mut ResultMatchPositionData,
        tick_budget: usize,
    ) -> bool {
        let state = match self.state.as_mut() {
            Some(state) => state,
            None => return true,
        };
        let prof_on = PhaseProf::enabled();
        let mut processed = 0usize;

        while processed < tick_budget {
            let clock_continues = context.increment_time();
            let penalty_continues =
                !clock_continues && field.ball.penalty_in_progress(context.current_tick() + 1);
            if !clock_continues && !penalty_continues {
                break;
            }

            context.note_simulation_step();
            processed += 1;
            let trace_tick = (800..=820).contains(&context.current_tick());
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=TICK_ENTER tick={} total_ms={} processed={}",
                    context.current_tick(),
                    context.total_match_time,
                    processed
                );
            }

            // Post-goal/substitution dead time advances the clock and
            // presentation state, but intentionally skips all live AI hooks.
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=DEAD_TIME_BEGIN tick={}",
                    context.current_tick()
                );
            }
            let in_dead_time =
                FootballEngine::<W, H>::run_dead_time(field, context, match_data, state);
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=DEAD_TIME_RETURN tick={} skipped={}",
                    context.current_tick(),
                    in_dead_time
                );
            }
            if in_dead_time {
                continue;
            }

            if context.goal_celebration.is_some() {
                if trace_tick {
                    println!(
                        "[FC_Sim][TickTrace] stage=GOAL_CELEBRATION_BEGIN tick={}",
                        context.current_tick()
                    );
                }
                GoalSequence::advance(field, context);
                if trace_tick {
                    println!(
                        "[FC_Sim][TickTrace] stage=GOAL_CELEBRATION_RETURN tick={}",
                        context.current_tick()
                    );
                }
            }
            if context.substitution_break.is_some() {
                if trace_tick {
                    println!(
                        "[FC_Sim][TickTrace] stage=SUBSTITUTION_BREAK_BEGIN tick={}",
                        context.current_tick()
                    );
                }
                SubstitutionBreak::advance_window(field, context);
                if trace_tick {
                    println!(
                        "[FC_Sim][TickTrace] stage=SUBSTITUTION_BREAK_RETURN tick={}",
                        context.current_tick()
                    );
                }
            }

            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=BEGIN_TICK_BEGIN tick={}",
                    context.current_tick()
                );
            }
            state.begin_tick();
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=BEGIN_TICK_RETURN tick={}",
                    context.current_tick()
                );
            }
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=COACH_BEGIN tick={}",
                    context.current_tick()
                );
            }
            FootballEngine::<W, H>::run_coach_evaluation(field, context, state, prof_on);
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=COACH_RETURN tick={}",
                    context.current_tick()
                );
            }
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=TACTICAL_BEGIN tick={}",
                    context.current_tick()
                );
            }
            FootballEngine::<W, H>::run_tactical_refresh(field, context, state, prof_on);
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=TACTICAL_RETURN tick={}",
                    context.current_tick()
                );
            }
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=LIVE_TICK_BEGIN tick={}",
                    context.current_tick()
                );
            }
            FootballEngine::<W, H>::run_live_tick(field, context, match_data, state);
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=LIVE_TICK_RETURN tick={}",
                    context.current_tick()
                );
            }
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=MEDICAL_BEGIN tick={}",
                    context.current_tick()
                );
            }
            FootballEngine::<W, H>::run_medical_pass(field, context, match_data, state);
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=MEDICAL_RETURN tick={}",
                    context.current_tick()
                );
            }
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=SUB_REVIEW_BEGIN tick={}",
                    context.current_tick()
                );
            }
            FootballEngine::<W, H>::run_substitution_review(context, state);
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=SUB_REVIEW_RETURN tick={}",
                    context.current_tick()
                );
            }
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=SUB_LOOK_BEGIN tick={}",
                    context.current_tick()
                );
            }
            FootballEngine::<W, H>::run_substitution_look(field, context, match_data, state);
            if trace_tick {
                println!(
                    "[FC_Sim][TickTrace] stage=SUB_LOOK_RETURN tick={}",
                    context.current_tick()
                );
            }
        }

        if processed < tick_budget {
            FootballEngine::<W, H>::finish_play_period(
                field,
                context,
                match_data,
                &mut state.tick_ctx,
            );
            self.state = None;
            return true;
        }
        false
    }
}

/// A player readout copied from the authoritative live match field.
#[derive(Clone, Debug)]
pub struct LivePlayerSnapshot {
    pub player_id: u32,
    pub team_id: u32,
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub facing_radians: f32,
    pub state: String,
    pub on_pitch: bool,
}

/// Read-only presentation data copied from one live engine state.
#[derive(Clone, Debug)]
pub struct LiveMatchSnapshot {
    pub status: String,
    /// Explicit match lifecycle phase, independent from the runtime status.
    pub match_phase: String,
    pub match_clock_ms: u64,
    pub period: String,
    pub home_score: u8,
    pub away_score: u8,
    pub field_width: usize,
    pub field_height: usize,
    pub ball_x: f32,
    pub ball_y: f32,
    pub ball_z: f32,
    pub ball_owner_id: Option<u32>,
    /// Most recent player to own the ball, retained while the ball is loose.
    pub last_ball_owner_id: Option<u32>,
    pub last_ball_owner_team_id: Option<u32>,
    /// Engine-side classification of live play versus a legitimate dead-ball restart.
    pub playing_phase: String,
    pub restart_origin: Option<String>,
    pub dead_time_reason: Option<String>,
    pub players: Vec<LivePlayerSnapshot>,
    pub is_finished: bool,
    pub half_time_waiting: bool,
    pub half_time_movement_complete: bool,
}

/// Why a live player action could not be queued.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LivePlayerActionError {
    MatchFinished,
    PlayerNotFound,
    PlayerNotOnPitch,
    NotInPossession,
    CommittedAction,
    ActionUnsupportedForPosition,
    ActionAlreadyPending,
}

/// Owns every mutable object for one match. A caller can advance one bounded
/// period slice at a time without rebuilding the field, context, RNG, or state
/// manager. Public methods expose only bounded stepping, read-only snapshots,
/// and the canonical final result.
pub struct LiveMatchSession<const W: usize, const H: usize> {
    field: MatchField,
    context: MatchContext,
    match_position_data: ResultMatchPositionData,
    state_manager: StateManager,
    period_runner: Option<PeriodRunner<W, H>>,
    shootout: Option<Shootout>,
    finished: bool,
    half_time_waiting: bool,
    advance_call_count: u64,
    last_ball_owner_id: Option<u32>,
}

impl<const W: usize, const H: usize> LiveMatchSession<W, H> {
    pub fn new(left_squad: MatchSquad, right_squad: MatchSquad, config: MatchEngineConfig) -> Self {
        PhaseProf::init_from_env();
        let (mut field, mut context, match_position_data) =
            FootballEngine::<W, H>::prepare_match(left_squad, right_squad, &config);

        let state_manager = StateManager::new();
        // Preserve the established kickoff setup and RNG ordering.
        StateManager::kick_off_period(&mut context, &mut field);
        let last_ball_owner_id = field.ball.current_owner.or(field.ball.previous_owner);

        Self {
            field,
            context,
            match_position_data,
            state_manager,
            period_runner: None,
            shootout: None,
            finished: false,
            half_time_waiting: false,
            advance_call_count: 0,
            last_ball_owner_id,
        }
    }

    /// Remember the last observed carrier so a loose ball can still resume
    /// with the same side after a recovery replay.
    pub fn capture_last_ball_owner(&mut self) {
        if let Some(owner_id) = self
            .field
            .ball
            .current_owner
            .or(self.field.ball.previous_owner)
        {
            self.last_ball_owner_id = Some(owner_id);
        }
    }

    /// Reassign possession without importing any saved ball coordinates.
    /// The saved owner is preferred; if he is no longer on the pitch, an
    /// active teammate receives the ball at his current replayed position.
    pub fn restore_ball_possession(&mut self, last_owner_id: u32, team_id: u32) -> Option<u32> {
        if self.finished || self.half_time_waiting {
            return None;
        }

        let owner = self
            .field
            .players
            .iter()
            .find(|player| {
                player.id == last_owner_id && !player.off_pitch && player.touchline.is_none()
            })
            .or_else(|| {
                self.field.players.iter().find(|player| {
                    !player.off_pitch
                        && player.touchline.is_none()
                        && team_id > 0
                        && player.team_id == team_id
                })
            })?;

        let assigned_id = owner.id;
        let owner_position = owner.position;
        let owner_velocity = owner.velocity;
        self.field.ball.previous_owner = self.field.ball.current_owner;
        self.field.ball.current_owner = Some(assigned_id);
        self.field.ball.controlled_by = Some(assigned_id);
        self.field.ball.position = owner_position;
        self.field.ball.velocity = owner_velocity;
        self.field.ball.spin = nalgebra::Vector3::zeros();
        self.field.ball.pass_target_player_id = None;
        self.field.ball.pending_pass_passer = None;
        self.last_ball_owner_id = Some(assigned_id);
        Some(assigned_id)
    }

    /// Advance at most tick_budget period-clock iterations or shootout kicks.
    /// A completed period is finalized before returning. Shootout state is
    /// retained between calls and yields after the requested number of kicks.
    pub fn advance(&mut self, tick_budget: usize) -> bool {
        self.advance_call_count = self.advance_call_count.saturating_add(1);
        let trace_call = (805..=812).contains(&self.advance_call_count);
        if trace_call {
            println!(
                "[FC_Sim][SessionTrace] stage=SESSION_ADVANCE_ENTER call={} finished={} tick_budget={} match_tick={} match_ms={}",
                self.advance_call_count,
                self.finished,
                tick_budget,
                self.context.current_tick(),
                self.context.total_match_time
            );
        }
        if self.half_time_waiting {
            return false;
        }
        if self.finished {
            if trace_call {
                println!(
                    "[FC_Sim][SessionTrace] stage=SESSION_ALREADY_FINISHED call={}",
                    self.advance_call_count
                );
            }
            return true;
        }

        loop {
            if self.shootout.is_some() {
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=SHOOTOUT_BRANCH call={}",
                        self.advance_call_count
                    );
                }
                for _ in 0..tick_budget {
                    let completed = {
                        let shootout = self.shootout.as_mut().expect("shootout session");
                        shootout.advance_one(&self.field, &mut self.context)
                    };
                    if completed {
                        let (home, away) =
                            self.shootout.as_ref().expect("completed shootout").scores();
                        self.context.score.home_shootout = home;
                        self.context.score.away_shootout = away;
                        self.shootout = None;
                        StateManager::handle_state_finish(&mut self.context, &mut self.field);
                        return false;
                    }
                }
                return false;
            }

            if self.period_runner.is_none() {
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=STATE_MANAGER_NEXT_BEGIN call={} state={:?}",
                        self.advance_call_count, self.context.state.match_state
                    );
                }
                let next = self
                    .state_manager
                    .next(&self.context.score, self.context.is_knockout);
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=STATE_MANAGER_NEXT_RETURN call={} next={:?}",
                        self.advance_call_count, next
                    );
                }
                let Some(next_state) = next else {
                    self.finished = true;
                    return true;
                };
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=SET_STATE_BEGIN call={} next={:?}",
                        self.advance_call_count, next_state
                    );
                }
                self.context.state.set(next_state);
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=SET_STATE_RETURN call={} state={:?}",
                        self.advance_call_count, self.context.state.match_state
                    );
                }

                if next_state == MatchState::PenaltyShootout {
                    self.shootout = Some(Shootout::new(
                        &self.field,
                        self.context.field_home_team_id,
                        self.context.field_away_team_id,
                    ));
                    continue;
                }

                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=PERIOD_RUNNER_NEW_BEGIN call={} state={:?}",
                        self.advance_call_count, self.context.state.match_state
                    );
                }
                let runner = PeriodRunner::<W, H>::new(
                    &mut self.field,
                    &mut self.context,
                    &self.match_position_data,
                );
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=PERIOD_RUNNER_NEW_RETURN call={} has_state={}",
                        self.advance_call_count,
                        runner.state.is_some()
                    );
                }
                // Half-time and extra-time interval are zero-tick states.
                // Their interval hooks have run in PeriodRunner::new.
                if runner.state.is_none() {
                    if self.context.state.match_state == MatchState::HalfTime {
                        // The interval hook ran in PeriodRunner::new. Swap sides
                        // and formation targets, then freeze the live match until
                        // the presentation layer completes the halftime sequence.
                        self.begin_half_time_relocation();
                        return false;
                    }
                    StateManager::handle_state_finish(&mut self.context, &mut self.field);
                    continue;
                }
                self.period_runner = Some(runner);
            }

            if trace_call {
                println!(
                    "[FC_Sim][SessionTrace] stage=PERIOD_ADVANCE_BEGIN call={} state={:?} match_tick={} match_ms={}",
                    self.advance_call_count,
                    self.context.state.match_state,
                    self.context.current_tick(),
                    self.context.total_match_time
                );
            }
            let completed = self.period_runner.as_mut().expect("period runner").advance(
                &mut self.field,
                &mut self.context,
                &mut self.match_position_data,
                tick_budget,
            );
            if trace_call {
                println!(
                    "[FC_Sim][SessionTrace] stage=PERIOD_ADVANCE_RETURN call={} completed={} match_tick={} match_ms={}",
                    self.advance_call_count,
                    completed,
                    self.context.current_tick(),
                    self.context.total_match_time
                );
            }
            if completed {
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=STATE_FINISH_BEGIN call={}",
                        self.advance_call_count
                    );
                }
                self.period_runner = None;
                StateManager::handle_state_finish(&mut self.context, &mut self.field);
                if trace_call {
                    println!(
                        "[FC_Sim][SessionTrace] stage=STATE_FINISH_RETURN call={}",
                        self.advance_call_count
                    );
                }
            }
            if trace_call {
                println!(
                    "[FC_Sim][SessionTrace] stage=SESSION_ADVANCE_EXIT call={} result=false",
                    self.advance_call_count
                );
            }
            return false;
        }
    }

    /// Apply the engine-side half-time side swap exactly once before relocation.
    fn begin_half_time_relocation(&mut self) {
        self.field.swap_squads();
        self.context.players.change_ends();
        self.context.tactics = TeamsTactics::from_field(&self.field);
        self.context.invalidate_skill_aggregates();
        self.half_time_waiting = true;
    }

    /// Resume the second half only after all on-pitch players reach their new slots.
    pub fn start_second_half(&mut self) -> bool {
        if !self.half_time_waiting || !self.half_time_movement_complete() {
            return false;
        }
        self.context.reset_period_time();
        self.field.ball.reset();
        StateManager::kick_off_period(&mut self.context, &mut self.field);
        self.half_time_waiting = false;
        true
    }

    /// Snap every on-pitch player to the swapped formation slot at half-time.
    /// This is a presentation transition, not a match tick: no player state,
    /// fatigue, ball, clock, RNG, or tactical decision processing runs.
    pub fn advance_half_time_movement(&mut self, _tick_budget: usize) -> bool {
        if !self.half_time_waiting {
            return false;
        }
        for player in self
            .field
            .players
            .iter_mut()
            .filter(|player| !player.off_pitch && player.touchline.is_none())
        {
            player.position.x = player.start_position.x;
            player.position.y = player.start_position.y;
            player.velocity.x = 0.0;
            player.velocity.y = 0.0;
        }
        self.half_time_movement_complete()
    }

    /// Check arrival using authoritative field coordinates, not UI positions.
    pub fn half_time_movement_complete(&self) -> bool {
        const ARRIVAL_EPSILON: f32 = 0.01;
        self.half_time_waiting
            && self.field.players.iter().all(|player| {
                player.off_pitch
                    || player.touchline.is_some()
                    || ((player.position.x - player.start_position.x).abs() <= ARRIVAL_EPSILON
                        && (player.position.y - player.start_position.y).abs() <= ARRIVAL_EPSILON)
            })
    }

    /// Queue a user intent for the controlled player. The command is consumed
    /// by the next full AI decision tick; the engine's existing state handler
    /// still decides and executes the resulting football action.
    pub fn queue_player_action(
        &mut self,
        player_id: u32,
        command: crate::r#match::player::state::UserActionCommand,
    ) -> Result<(), LivePlayerActionError> {
        if self.finished {
            return Err(LivePlayerActionError::MatchFinished);
        }
        let current_ball_owner = self.field.ball.current_owner;
        let player = self
            .field
            .players
            .iter_mut()
            .find(|player| player.id == player_id)
            .ok_or(LivePlayerActionError::PlayerNotFound)?;
        if player.off_pitch {
            return Err(LivePlayerActionError::PlayerNotOnPitch);
        }
        if current_ball_owner != Some(player_id) {
            return Err(LivePlayerActionError::NotInPossession);
        }
        if player.state.is_committed_action() {
            return Err(LivePlayerActionError::CommittedAction);
        }
        if player.pending_user_action.is_some() {
            return Err(LivePlayerActionError::ActionAlreadyPending);
        }
        let group = player.tactical_position.current_position.position_group();
        if command.destination(group).is_none() {
            return Err(LivePlayerActionError::ActionUnsupportedForPosition);
        }
        player.pending_user_action = Some(command);
        Ok(())
    }

    /// Return newly recorded engine events from a caller-owned cursor.
    /// The returned cursor is the event count after this read, so repeated
    /// snapshots do not resend events already consumed by the presentation layer.
    pub fn match_events_since(
        &self,
        cursor: usize,
    ) -> (Vec<crate::r#match::result::MatchEventData>, usize) {
        let events = self.match_position_data.match_events();
        let next_cursor = events.len();
        let start = cursor.min(next_cursor);
        (events[start..].to_vec(), next_cursor)
    }

    /// Copy a presentation snapshot from the current authoritative engine state.
    /// Player and ball coordinates are never reconstructed from replay recordings.
    pub fn snapshot(&self) -> LiveMatchSnapshot {
        let players = self
            .field
            .players
            .iter()
            .map(|player| LivePlayerSnapshot {
                player_id: player.id,
                team_id: player.team_id,
                x: player.position.x,
                y: player.position.y,
                z: player.height,
                facing_radians: player.velocity.y.atan2(player.velocity.x),
                state: format!("{:?}", player.state),
                on_pitch: !player.off_pitch && player.touchline.is_none(),
            })
            .collect();
        let last_ball_owner_id = self.field.ball.current_owner.or(self.last_ball_owner_id);
        let last_ball_owner_team_id = last_ball_owner_id.and_then(|owner_id| {
            self.field
                .players
                .iter()
                .chain(self.field.substitutes.iter())
                .chain(self.field.departed.iter())
                .find(|player| player.id == owner_id)
                .map(|player| player.team_id)
        });
        LiveMatchSnapshot {
            status: if self.finished {
                "LIVE_MATCH_FINISHED"
            } else {
                "LIVE_MATCH_TICK"
            }
            .to_string(),
            match_phase: if self.finished {
                "FULL_TIME"
            } else if self.half_time_waiting {
                "HALF_TIME"
            } else {
                match self.context.state.match_state {
                    MatchState::FirstHalf => "FIRST_HALF",
                    MatchState::SecondHalf => "SECOND_HALF",
                    MatchState::HalfTime => "HALF_TIME",
                    _ => "INTERVAL",
                }
            }
            .to_string(),
            match_clock_ms: self.context.total_match_time,
            period: format!("{:?}", self.context.state.match_state),
            home_score: self.context.score.home_team.get(),
            away_score: self.context.score.away_team.get(),
            field_width: self.field.size.width,
            field_height: self.field.size.height,
            ball_x: self.field.ball.position.x,
            ball_y: self.field.ball.position.y,
            ball_z: self.field.ball.position.z,
            ball_owner_id: self.field.ball.current_owner,
            last_ball_owner_id,
            last_ball_owner_team_id,
            playing_phase: format!(
                "{:?}",
                self.field.ball.playing_time(self.context.current_tick())
            ),
            restart_origin: self
                .field
                .ball
                .restart_in_progress()
                .map(|(origin, _)| format!("{:?}", origin)),
            dead_time_reason: if self.context.total_match_time < self.context.dead_ball_until_ms {
                Some(if self.context.goal_celebration.is_some() {
                    "GoalCelebration".to_string()
                } else if self.context.substitution_break.is_some() {
                    "SubstitutionBreak".to_string()
                } else {
                    "DeadTime".to_string()
                })
            } else {
                None
            },
            players,
            is_finished: self.finished,
            half_time_waiting: self.half_time_waiting,
            half_time_movement_complete: self.half_time_movement_complete(),
        }
    }

    pub fn into_result(self) -> MatchResultRaw {
        assert!(
            self.finished,
            "cannot build a match result before the final state"
        );
        #[cfg(feature = "match-logs")]
        TransitionGraph::note_final_states(self.field.players.iter().map(|p| p.state));

        let result = FootballEngine::<W, H>::build_result(
            self.field,
            self.context,
            self.match_position_data,
        );
        if PhaseProf::enabled() {
            PhaseProf::report_and_reset("match");
        }
        result
    }
}

/// The per-period mutable state retained between bounded session advances.
struct MatchLoopState {
    next_sub_time_ms: u64,
    sub_times_initialized: bool,
    sub_due: bool,
    next_sub_look_ms: u64,
    walk_on: bool,
    next_medical_time_ms: u64,
    next_medical_check_ms: u64,
    medical_period: Option<MatchState>,
    tick_ctx: GameTickContext,
    events: EventCollection,
    tick_parity: u32,
    coach_eval_counter: u32,
    tactical_eval_counter: u32,
    transition_window_remaining: u32,
    last_owner_id: Option<u32>,
    last_possession_team: Option<u32>,
    last_home_score: u8,
    last_away_score: u8,
    last_home_zone: BallZone,
    last_away_zone: BallZone,
    next_position_record_ms: u64,
    track_positions: bool,
}

impl MatchLoopState {
    fn new(
        field: &MatchField,
        context: &MatchContext,
        next_position_record_ms: u64,
        track_positions: bool,
    ) -> Self {
        let last_owner_id = field.ball.current_owner;
        let last_possession_team = last_owner_id
            .and_then(|id| field.players.iter().find(|p| p.id == id).map(|p| p.team_id));
        MatchLoopState {
            next_sub_time_ms: 0,
            sub_times_initialized: false,
            sub_due: false,
            next_sub_look_ms: 0,
            // Whether a change is played out at all — see
            // [`MatchContext::sub_walk_off`], the A/B control for what the walk
            // costs. Read once, here, rather than at each of the four sites that
            // branch on it.
            walk_on: !MatchContext::sub_walk_off(),
            next_medical_time_ms: 0,
            next_medical_check_ms: 0,
            medical_period: None,
            tick_ctx: GameTickContext::new(field, &context.players),
            events: EventCollection::with_capacity(10),
            tick_parity: 0,
            coach_eval_counter: 0,
            tactical_eval_counter: 0,
            transition_window_remaining: TRANSITION_WINDOW_TICKS,
            last_owner_id,
            last_possession_team,
            last_home_score: context.score.home_team.get(),
            last_away_score: context.score.away_team.get(),
            last_home_zone: context.tactical_home.ball_zone,
            last_away_zone: context.tactical_away.ball_zone,
            next_position_record_ms,
            track_positions,
        }
    }

    fn begin_tick(&mut self) {
        self.tick_parity += 1;
        self.coach_eval_counter += 1;
        self.tactical_eval_counter += 1;
        self.transition_window_remaining = self.transition_window_remaining.saturating_sub(1);
    }
}

#[cfg(test)]
mod halftime_relocation_tests {
    use super::*;
    use crate::club::player::builder::PlayerBuilder;
    use crate::club::player::{PlayerPosition, PlayerPositions};
    use crate::club::team::tactics::MatchTacticType;
    use crate::r#match::{MatchPlayer, PlayerSide, ShotTarget};
    use crate::shared::fullname::FullName;
    use crate::{PersonAttributes, PlayerAttributes, PlayerPositionType, PlayerSkills, Tactics};
    use chrono::NaiveDate;
    use nalgebra::Vector3;

    const POSITIONS: [PlayerPositionType; 11] = [
        PlayerPositionType::Goalkeeper,
        PlayerPositionType::DefenderLeft,
        PlayerPositionType::DefenderCenterLeft,
        PlayerPositionType::DefenderCenterRight,
        PlayerPositionType::DefenderRight,
        PlayerPositionType::MidfielderCenterLeft,
        PlayerPositionType::MidfielderCenterRight,
        PlayerPositionType::AttackingMidfielderLeft,
        PlayerPositionType::AttackingMidfielderCenter,
        PlayerPositionType::AttackingMidfielderRight,
        PlayerPositionType::Striker,
    ];

    fn test_squad(team_id: u32, first_player_id: u32) -> MatchSquad {
        let birth = NaiveDate::from_ymd_opt(1998, 5, 1).unwrap();
        let mut skills = PlayerSkills::default();
        skills.physical.pace = 14.0;
        skills.physical.acceleration = 14.0;
        skills.physical.agility = 14.0;
        skills.physical.stamina = 14.0;
        let main_squad = POSITIONS
            .iter()
            .enumerate()
            .map(|(index, position)| {
                let id = first_player_id + index as u32;
                let player = PlayerBuilder::new()
                    .id(id)
                    .full_name(FullName::new("Half".to_string(), format!("Test{id}")))
                    .birth_date(birth)
                    .country_id(1)
                    .attributes(PersonAttributes::default())
                    .skills(skills.clone())
                    .positions(PlayerPositions {
                        positions: vec![PlayerPosition {
                            position: *position,
                            level: 18,
                        }],
                    })
                    .player_attributes(PlayerAttributes {
                        condition: 9000,
                        current_ability: 150,
                        ..Default::default()
                    })
                    .build()
                    .unwrap();
                MatchPlayer::from_player(team_id, &player, *position, false, None)
            })
            .collect();

        MatchSquad {
            team_id,
            team_name: format!("HalfTime{team_id}"),
            tactics: Tactics::new(MatchTacticType::T4231),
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

    fn halftime_session() -> LiveMatchSession<840, 545> {
        let mut session = LiveMatchSession::new(
            test_squad(1, 100),
            test_squad(2, 200),
            MatchEngineConfig::seeded(0x4841_4C46_5449_4D45),
        );
        // Enter the isolated relocation state directly: this test does not
        // run a match clock or simulate either half to reach half-time.
        session.half_time_waiting = true;
        for player in &mut session.field.players {
            player.start_position = player.position;
            player.position.x += 35.0;
            player.position.y += 18.0;
            player.velocity.x = 0.0;
            player.velocity.y = 0.0;
        }
        session
    }

    #[test]
    fn period_end_drains_a_shot_without_advancing_match_clock() {
        let mut session = LiveMatchSession::<840, 545>::new(
            test_squad(1, 100),
            test_squad(2, 200),
            MatchEngineConfig::seeded(0x5045_5249_4F44_454E),
        );
        session.context.state.set(MatchState::SecondHalf);
        session.field.ball.position = Vector3::new(839.0, 20.0, 0.2);
        session.field.ball.velocity = Vector3::new(4.0, 0.0, 0.0);
        session.field.ball.current_owner = None;
        session.field.ball.previous_owner = Some(110);
        session.field.ball.flags.in_flight_state = 60;
        session.field.ball.cached_shot_target = Some(ShotTarget {
            goal_line_y: 272.5,
            goal_line_z: 0.4,
            defending_side: PlayerSide::Right,
            save_rolled: true,
            block_rolled: true,
            blocked_by: None,
            deflected: false,
            shooter_threat: 0.5,
            struck_from: Vector3::new(820.0, 20.0, 0.0),
            seen_from: Vector3::new(820.0, 20.0, 0.0),
        });

        let match_clock_before = session.context.total_match_time;
        let simulation_tick_before = session.context.current_tick();
        let mut tick_ctx = GameTickContext::new(&session.field, &session.context.players);
        FootballEngine::<840, 545>::finish_play_period(
            &mut session.field,
            &mut session.context,
            &mut session.match_position_data,
            &mut tick_ctx,
        );

        assert_eq!(session.context.total_match_time, match_clock_before);
        assert!(session.context.current_tick() > simulation_tick_before);
        assert!(
            session.field.ball.awaiting_restart.is_some()
                || session.field.ball.current_owner.is_some()
                || session.field.ball.cached_shot_target.is_none()
                || session.field.ball.in_net.is_some(),
            "the already-released shot must reach a terminal state before period closure"
        );
    }

    #[test]
    fn live_match_event_cursor_returns_only_new_engine_events() {
        let previous_events_mode = MatchRuntime::events_mode();
        MatchRuntime::set_events_mode(true);
        let mut config = MatchEngineConfig::seeded(0x4556_454E_5453);
        config.match_recordings = true;
        let mut session =
            LiveMatchSession::<840, 545>::new(test_squad(1, 100), test_squad(2, 200), config);
        MatchRuntime::set_events_mode(previous_events_mode);

        session
            .match_position_data
            .add_match_event(1_000, "ball", "first event".to_string());
        let (first_batch, cursor) = session.match_events_since(0);
        assert_eq!(first_batch.len(), 1);
        assert_eq!(first_batch[0].description, "first event");

        let (empty_batch, unchanged_cursor) = session.match_events_since(cursor);
        assert!(
            empty_batch.is_empty(),
            "a consumed event must not be resent"
        );
        assert_eq!(unchanged_cursor, cursor);

        session
            .match_position_data
            .add_match_event(2_000, "player", "second event".to_string());
        let (second_batch, next_cursor) = session.match_events_since(cursor);
        assert_eq!(second_batch.len(), 1);
        assert_eq!(second_batch[0].description, "second event");
        assert_eq!(next_cursor, cursor + 1);
    }

    #[test]
    fn bounded_advance_preserves_period_state_across_calls() {
        let mut session = halftime_session();
        session.half_time_waiting = false;

        assert!(
            !session.advance(1),
            "one tick must not finish the first half"
        );
        assert_eq!(session.snapshot().period, "FirstHalf");
        assert_eq!(
            session.context.total_match_time, 180,
            "one period iteration advances the compressed match clock by 180 ms"
        );
        assert_eq!(
            session.context.current_tick(),
            1,
            "one period iteration advances one 10 ms simulation tick"
        );

        assert!(
            !session.advance(1),
            "the retained period runner must continue on the next call"
        );
        assert_eq!(
            session.context.total_match_time, 360,
            "the second bounded call advances exactly one more match-clock step"
        );
        assert_eq!(
            session.context.current_tick(),
            2,
            "the simulation tick must not restart between bounded calls"
        );
    }

    #[test]
    fn first_half_state_transition_enters_halftime_relocation() {
        let mut session = halftime_session();
        session.half_time_waiting = false;
        session
            .state_manager
            .set_current_state_for_test(MatchState::FirstHalf);
        session.context.state.set(MatchState::FirstHalf);
        let before_clock = session.context.total_match_time;
        let before_positions: Vec<(u32, f32, f32)> = session
            .field
            .players
            .iter()
            .map(|p| (p.id, p.position.x, p.position.y))
            .collect();

        assert!(
            !session.advance(0),
            "entering half-time must pause instead of finishing the match"
        );
        let snapshot = session.snapshot();
        assert_eq!(snapshot.period, "HalfTime");
        assert!(
            snapshot.half_time_waiting,
            "the actual FirstHalf -> HalfTime transition must set the waiting state"
        );
        assert_eq!(
            session.context.total_match_time, before_clock,
            "the zero-tick transition must not advance the match clock"
        );
        for (id, x, y) in before_positions {
            let player = session
                .field
                .players
                .iter()
                .find(|p| p.id == id)
                .expect("player retained");
            assert_eq!(player.position.x, x, "side swap must not teleport player x");
            assert_eq!(player.position.y, y, "side swap must not teleport player y");
        }
    }

    #[test]
    fn halftime_side_swap_updates_targets_without_teleporting_players() {
        let mut session = halftime_session();
        let before_clock = session.context.total_match_time;
        let before_ball = session.field.ball.position;
        let before: Vec<(u32, u32, f32, f32, f32, f32)> = session
            .field
            .players
            .iter()
            .map(|p| {
                (
                    p.id,
                    p.team_id,
                    p.position.x,
                    p.position.y,
                    p.start_position.x,
                    p.start_position.y,
                )
            })
            .collect();

        session.half_time_waiting = false;
        session.begin_half_time_relocation();

        assert!(session.half_time_waiting);
        assert_eq!(session.context.total_match_time, before_clock);
        assert_eq!(session.field.ball.position, before_ball);
        let mut target_changed = false;
        for (id, team_id, x, y, target_x, target_y) in before {
            let player = session
                .field
                .players
                .iter()
                .find(|p| p.id == id)
                .expect("player retained");
            assert_eq!(
                player.team_id, team_id,
                "team identity must not change during end swap"
            );
            assert_eq!(player.position.x, x, "side swap must not teleport player x");
            assert_eq!(player.position.y, y, "side swap must not teleport player y");
            target_changed |=
                player.start_position.x != target_x || player.start_position.y != target_y;
        }
        assert!(
            target_changed,
            "side swap must update at least one formation destination"
        );
    }

    #[test]
    fn halftime_relocation_snaps_all_players_without_advancing_match_or_ball() {
        let mut session = halftime_session();
        let before_clock = session.context.total_match_time;
        let before_tick = session.context.current_tick();
        let before_ball = session.field.ball.position;

        assert!(
            !session.advance(50),
            "normal match advance must stay paused"
        );
        assert_eq!(session.context.total_match_time, before_clock);
        assert_eq!(session.context.current_tick(), before_tick);

        assert!(
            session.advance_half_time_movement(1),
            "one relocation call must place the full team"
        );
        assert!(session.half_time_movement_complete());
        for player in session
            .field
            .players
            .iter()
            .filter(|player| !player.off_pitch && player.touchline.is_none())
        {
            assert_eq!(
                player.position.x, player.start_position.x,
                "player x must snap to the new slot"
            );
            assert_eq!(
                player.position.y, player.start_position.y,
                "player y must snap to the new slot"
            );
            assert_eq!(player.velocity.x, 0.0);
            assert_eq!(player.velocity.y, 0.0);
        }
        assert_eq!(
            session.context.total_match_time, before_clock,
            "relocation must not advance the match clock"
        );
        assert_eq!(
            session.context.current_tick(),
            before_tick,
            "relocation must not advance engine ticks"
        );
        assert_eq!(
            session.field.ball.position, before_ball,
            "the ball must remain frozen"
        );
    }

    #[test]
    fn second_half_is_blocked_until_all_players_arrive_and_only_starts_once() {
        let mut session = halftime_session();
        // Model the real state reached by advance() before it pauses for relocation.
        session
            .state_manager
            .set_current_state_for_test(MatchState::HalfTime);
        session.context.state.set(MatchState::HalfTime);
        assert_eq!(session.snapshot().match_phase, "HALF_TIME");
        assert!(
            !session.start_second_half(),
            "cannot start while players are still moving"
        );
        assert!(session.half_time_waiting);
        assert_eq!(session.snapshot().match_phase, "HALF_TIME");

        assert!(
            session.advance_half_time_movement(10_000),
            "all on-pitch players should reach their targets"
        );
        assert!(session.half_time_movement_complete());

        assert!(
            session.start_second_half(),
            "the first valid request starts the second half"
        );
        assert!(!session.half_time_waiting);
        // The start request releases the pause; the next advance() performs
        // the authoritative HalfTime -> SecondHalf state-manager transition.
        assert_eq!(session.snapshot().match_phase, "HALF_TIME");
        let after_start_clock = session.context.total_match_time;
        let after_start_ball = session.field.ball.position;
        assert!(
            !session.start_second_half(),
            "a duplicate request must be rejected"
        );
        assert_eq!(session.context.total_match_time, after_start_clock);
        assert_eq!(session.field.ball.position, after_start_ball);

        let second_half_targets: Vec<(u32, Option<crate::r#match::PlayerSide>, f32, f32)> =
            session.field.players.iter().map(|player| (
                player.id,
                player.side,
                player.start_position.x,
                player.start_position.y,
            )).collect();

        assert!(!session.advance(0), "the released session must enter the second-half state");
        assert_eq!(session.snapshot().match_phase, "SECOND_HALF");
        for (player_id, side, target_x, target_y) in second_half_targets {
            let player = session.field.players.iter()
                .find(|player| player.id == player_id)
                .expect("player remains in the match");
            assert_eq!(player.side, side, "second-half transition must not swap ends twice");
            assert_eq!(player.start_position.x, target_x,
                "second-half transition must preserve the relocated x target");
            assert_eq!(player.start_position.y, target_y,
                "second-half transition must preserve the relocated y target");
        }

        session.finished = true;
        assert_eq!(session.snapshot().match_phase, "FULL_TIME");
    }

    #[test]
    fn recovery_possession_uses_saved_owner_without_saved_ball_coordinates() {
        let mut session = LiveMatchSession::<840, 545>::new(
            test_squad(1, 100),
            test_squad(2, 200),
            MatchEngineConfig::seeded(0x504F_5353_4553_53),
        );
        let saved_ball_position = nalgebra::Vector3::new(799.0, 500.0, 0.0);
        session.field.ball.position = saved_ball_position;

        let assigned = session
            .restore_ball_possession(100, 1)
            .expect("saved owner remains on pitch");
        assert_eq!(assigned, 100);
        assert_eq!(session.field.ball.current_owner, Some(100));
        let owner = session
            .field
            .players
            .iter()
            .find(|player| player.id == assigned)
            .unwrap();
        assert_eq!(
            session.field.ball.position, owner.position,
            "ball must snap to the current owner, not the saved ball coordinates"
        );
        assert_ne!(session.field.ball.position, saved_ball_position);
    }

    #[test]
    fn recovery_possession_falls_back_to_an_active_teammate_when_last_owner_is_off_pitch() {
        let mut session = LiveMatchSession::<840, 545>::new(
            test_squad(1, 100),
            test_squad(2, 200),
            MatchEngineConfig::seeded(0x5445_414D_4F57_4E52),
        );
        session
            .field
            .players
            .iter_mut()
            .find(|player| player.id == 100)
            .unwrap()
            .off_pitch = true;

        let assigned = session
            .restore_ball_possession(100, 1)
            .expect("an active teammate can receive possession");
        let owner = session
            .field
            .players
            .iter()
            .find(|player| player.id == assigned)
            .unwrap();
        assert_ne!(assigned, 100);
        assert_eq!(owner.team_id, 1);
        assert!(!owner.off_pitch);
        assert_eq!(session.field.ball.current_owner, Some(assigned));
        assert_eq!(session.field.ball.position, owner.position);
    }
}

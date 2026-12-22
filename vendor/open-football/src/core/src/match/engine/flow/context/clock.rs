//! The match clock: the 180 ms presentation tick, period boundaries, stoppage-time
//! accounting, and the goal/concede timestamps the rest of the engine
//! measures "recently" against.

use super::match_context::MatchContext;
use crate::r#match::engine::result::PlayingTime;
use crate::r#match::{
    MATCH_EXTRA_TIME_MS, MATCH_HALF_TIME_MS, MATCH_TIME_MS, MatchState, MatchTime,
    PassOriginRestart, PlayerSide,
};

/// Real simulation step represented by one engine iteration.
pub const PHYSICS_STEP_MS: u64 = 10;

/// Match-clock increment per engine iteration. Kept at the original value
/// until all tick consumers have been assigned explicitly to a time axis.
pub const MATCH_CLOCK_STEP_MS: u64 = 180;

/// Backwards-compatible name for existing match-clock duration conversions.
/// New code should use PHYSICS_STEP_MS or MATCH_CLOCK_STEP_MS explicitly.
pub const MATCH_TIME_INCREMENT_MS: u64 = MATCH_CLOCK_STEP_MS;
const MAX_STOPPAGE_PER_PERIOD_MS: u64 = 15 * 60 * 1000;

impl MatchContext {
    pub fn increment_time(&mut self) -> bool {
        let period_end = match self.state.match_state {
            MatchState::FirstHalf | MatchState::SecondHalf => {
                MATCH_HALF_TIME_MS + self.period_stoppage_time_ms
            }
            MatchState::ExtraTimeFirst | MatchState::ExtraTimeSecond => {
                MATCH_EXTRA_TIME_MS + self.period_stoppage_time_ms
            }
            _ => return false,
        };
        if self.time.time >= period_end {
            return false;
        }

        // Clamp the final increment to the exact period boundary. This lets
        // the boundary iteration run its physics step without adding a
        // phantom clock tick after 45:00 / 90:00.
        let step_ms = (period_end - self.time.time).min(MATCH_CLOCK_STEP_MS);
        self.time.increment(step_ms);
        self.total_match_time += step_ms;
        true
    }

    pub fn reset_period_time(&mut self) {
        self.time = MatchTime::new();
        self.period_stoppage_time_ms = 0;
        self.stoppage_credit_ms = 0.0;
        self.time_wasting.reset_period();
    }

    /// **The dead-ball ledger.** Every tick of a timed period is booked
    /// once, with why the ball was dead if it was, and the referee adds the
    /// share of it the Laws allow for to this period's stoppage time.
    pub fn note_tick(&mut self, time: PlayingTime) {
        self.tally.note_tick(time, MATCH_TIME_INCREMENT_MS);
        let PlayingTime::Dead(why) = time else {
            return;
        };
        self.stoppage_credit_ms += self.referee.add_back(why) * MATCH_TIME_INCREMENT_MS as f32;
        let whole = self.stoppage_credit_ms.floor();
        if whole >= 1.0 {
            self.stoppage_credit_ms -= whole;
            self.record_stoppage_time(whole as u64);
        }
    }

    /// One tick of the game waiting on `origin` to be played.
    pub fn note_restart_wait(&mut self, origin: PassOriginRestart) {
        self.tally
            .note_restart_wait(origin, MATCH_TIME_INCREMENT_MS);
    }

    fn record_stoppage_time(&mut self, time: u64) {
        if !self.state.match_state.is_timed() {
            return;
        }

        let room = MAX_STOPPAGE_PER_PERIOD_MS.saturating_sub(self.period_stoppage_time_ms);
        let added = time.min(room);
        self.period_stoppage_time_ms += added;
        self.additional_time_ms += added;
    }

    /// The last third of the match has started. Read off the whole-match
    /// clock: the period clock restarts at half time and never gets there.
    pub fn is_running_out(&self) -> bool {
        self.total_match_time > 2 * MATCH_TIME_MS / 3
    }

    /// Record one completed engine iteration, including dead-time iterations.
    pub fn note_simulation_step(&mut self) {
        self.simulation_elapsed_ms += PHYSICS_STEP_MS;
    }

    /// Number of completed real simulation iterations, including dead time.
    pub fn simulation_tick(&self) -> u64 {
        self.simulation_elapsed_ms / PHYSICS_STEP_MS
    }

    /// Number of live physics iterations actually integrated.
    pub fn physics_tick(&self) -> u64 {
        self.physics_elapsed_ms / PHYSICS_STEP_MS
    }

    /// Record one live ball/player physics step. Called only when the live
    /// simulation body runs, not during dead-time windows.
    pub fn note_physics_step(&mut self) {
        self.physics_elapsed_ms += PHYSICS_STEP_MS;
    }

    /// Match-clock tick for match-minute and match-duration windows.
    pub fn match_tick(&self) -> u64 {
        self.total_match_time / MATCH_CLOCK_STEP_MS
    }

    /// Simulation tick for physics, AI cadence, ball timestamps and short
    /// reaction windows. It deliberately does not use the accelerated clock.
    pub fn current_tick(&self) -> u64 {
        self.simulation_tick()
    }

    /// How far into the closing stage of the match the clock is, 0..1:
    /// the last third of the second half, and the last two thirds of the
    /// second period of extra time. Zero everywhere else.
    pub fn closing_stage(&self) -> f32 {
        let (start, span) = match self.state.match_state {
            MatchState::SecondHalf => (2 * MATCH_HALF_TIME_MS / 3, MATCH_HALF_TIME_MS / 3),
            MatchState::ExtraTimeSecond => (MATCH_EXTRA_TIME_MS / 3, 2 * MATCH_EXTRA_TIME_MS / 3),
            _ => return 0.0,
        };
        (self.time.time.saturating_sub(start) as f32 / span as f32).clamp(0.0, 1.0)
    }

    pub fn can_shoot_after_goal(&self) -> bool {
        true
    }

    pub fn record_goal_tick(&mut self) {
        self.last_goal_tick = self.match_tick();
    }

    /// Mark that the given side just conceded a goal. Read by the
    /// forward shot decision to dampen willingness in the immediate
    /// post-concede window. See `last_conceded_tick` docs for the
    /// mechanism rationale.
    pub fn record_conceded(&mut self, side: PlayerSide) {
        let tick = self.match_tick();
        let idx = match side {
            PlayerSide::Left => 0,
            PlayerSide::Right => 1,
        };
        self.last_conceded_tick[idx] = tick;
    }

    /// Did the given side concede within the last `window_ticks` match-clock ticks?
    /// The duration follows the match clock, not the accelerated simulation cadence.
    pub fn conceded_recently(&self, side: PlayerSide, window_ticks: u64) -> bool {
        let idx = match side {
            PlayerSide::Left => 0,
            PlayerSide::Right => 1,
        };
        let last = self.last_conceded_tick[idx];
        if last == u64::MAX {
            return false;
        }
        self.match_tick().saturating_sub(last) < window_ticks
    }
}

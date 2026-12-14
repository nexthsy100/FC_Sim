$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$corePath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs"
$takeBallPath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/goalkeepers/states/takeball/mod.rs"

if (-not (Test-Path $corePath)) { throw "Open Football source not found: $corePath. Run git submodule update --init --recursive." }
if (-not (Test-Path $takeBallPath)) { throw "Open Football goalkeeper source not found: $takeBallPath." }

function Replace-Once([string]$Text, [string]$Old, [string]$New, [string]$Marker, [string]$Label) {
    # Here-strings inherit Windows CRLF while source text is normalized to LF.
    # Normalize every anchor before exact matching so multiline patches work on Windows.
    $Text = $Text.Replace("`r`n", "`n")
    $Old = $Old.Replace("`r`n", "`n")
    $New = $New.Replace("`r`n", "`n")
    if ($Text.Contains($Marker)) { return $Text }
    $count = [regex]::Matches($Text, [regex]::Escape($Old)).Count
    if ($count -ne 1) { throw "$Label patch anchor count was $count; expected exactly 1. Source revision may have changed." }
    return $Text.Replace($Old, $New)
}

$core = [System.IO.File]::ReadAllText($corePath).Replace("`r`n", "`n")
$core = Replace-Once $core `
'    use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};' `
'    use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
    use std::sync::Mutex;' `
'use std::sync::Mutex;' "Add mutex import"


$oldHelperDiag = @'
pub mod helper_diag {
    pub struct HelperDiag;
    use std::sync::atomic::{AtomicU64, Ordering};
    pub static CALLS: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_HARDGATE: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_FAR: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_XG: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_INSIDE_SIX_XG: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_NO_CLEAR: AtomicU64 = AtomicU64::new(0);
    pub static PASS_DEFERRAL: AtomicU64 = AtomicU64::new(0);
    pub static REACHED_ROLL: AtomicU64 = AtomicU64::new(0);
    pub static ROLL_PASSED: AtomicU64 = AtomicU64::new(0);
    pub static SUM_XG_X1000: AtomicU64 = AtomicU64::new(0);
    pub static SUM_WILLINGNESS_X1000: AtomicU64 = AtomicU64::new(0);
    impl HelperDiag {
        pub fn reset() {
            for c in [
                &CALLS,
                &HOLD_HARDGATE,
                &HOLD_FAR,
                &HOLD_XG,
                &HOLD_INSIDE_SIX_XG,
                &HOLD_NO_CLEAR,
                &PASS_DEFERRAL,
                &REACHED_ROLL,
                &ROLL_PASSED,
                &SUM_XG_X1000,
                &SUM_WILLINGNESS_X1000,
            ] {
                c.store(0, Ordering::Relaxed);
            }
        }
    }
}
'@
$newHelperDiag = @'
pub mod helper_diag {
    pub struct HelperDiag;
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::sync::Mutex;

    #[derive(Clone)]
    struct OpportunityRecord {
        key: u64,
        player_id: u32,
        tag: &'static str,
        distance: f32,
        first_ms: u64,
        last_ms: u64,
        samples: u64,
        better_placed_samples: u64,
        better_placed: bool,
        max_appetite: f32,
        min_threshold: f32,
        max_gap: f32,
        max_margin: f32,
        outlet_id: u32,
        outcome: u8,
    }

    static OPPORTUNITIES: Mutex<Vec<OpportunityRecord>> = Mutex::new(Vec::new());

    pub static CALLS: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_HARDGATE: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_FAR: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_XG: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_INSIDE_SIX_XG: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_NO_CLEAR: AtomicU64 = AtomicU64::new(0);
    pub static PASS_DEFERRAL: AtomicU64 = AtomicU64::new(0);
    pub static REACHED_ROLL: AtomicU64 = AtomicU64::new(0);
    pub static ROLL_PASSED: AtomicU64 = AtomicU64::new(0);
    pub static SUM_XG_X1000: AtomicU64 = AtomicU64::new(0);
    pub static SUM_WILLINGNESS_X1000: AtomicU64 = AtomicU64::new(0);

    impl HelperDiag {
        pub fn reset() {
            for c in [
                &CALLS, &HOLD_HARDGATE, &HOLD_FAR, &HOLD_XG,
                &HOLD_INSIDE_SIX_XG, &HOLD_NO_CLEAR, &PASS_DEFERRAL,
                &REACHED_ROLL, &ROLL_PASSED, &SUM_XG_X1000,
                &SUM_WILLINGNESS_X1000,
            ] {
                c.store(0, Ordering::Relaxed);
            }
            if let Ok(mut records) = OPPORTUNITIES.lock() {
                records.clear();
            }
        }

        pub fn note_opportunity(
            key: u64, time_ms: u64, player_id: u32, tag: &'static str,
            distance: f32, appetite: f32, threshold: f32,
            better_placed: bool, outlet_id: u32, margin: f32, outcome: u8,
        ) {
            let Ok(mut records) = OPPORTUNITIES.lock() else { return; };
            if let Some(record) = records.iter_mut().find(|record| record.key == key) {
                record.last_ms = time_ms;
                record.tag = tag;
                record.distance = distance;
                record.samples += 1;
                record.max_appetite = record.max_appetite.max(appetite);
                record.min_threshold = record.min_threshold.min(threshold);
                record.max_gap = record.max_gap.max(appetite - threshold);
                if better_placed {
                    record.better_placed_samples += 1;
                    record.better_placed = true;
                    if margin >= record.max_margin {
                        record.max_margin = margin;
                        record.outlet_id = outlet_id;
                    }
                }
                if outcome > 0 { record.outcome = outcome; }
            } else {
                records.push(OpportunityRecord {
                    key, player_id, tag, distance,
                    first_ms: time_ms, last_ms: time_ms, samples: 1,
                    better_placed_samples: if better_placed { 1 } else { 0 },
                    better_placed, max_appetite: appetite,
                    min_threshold: threshold,
                    max_gap: appetite - threshold,
                    max_margin: if better_placed { margin } else { 0.0 },
                    outlet_id: if better_placed { outlet_id } else { 0 },
                    outcome,
                });
            }
        }

        pub fn opportunity_summary() -> [u64; 5] {
            let Ok(records) = OPPORTUNITIES.lock() else { return [0; 5]; };
            [
                records.len() as u64,
                records.iter().filter(|r| r.better_placed).count() as u64,
                records.iter().filter(|r| r.outcome == 1).count() as u64,
                records.iter().filter(|r| r.outcome == 2).count() as u64,
                records.iter().map(|r| r.samples).sum(),
            ]
        }

        pub fn opportunity_trace() -> Vec<String> {
            let Ok(records) = OPPORTUNITIES.lock() else { return Vec::new(); };
            let mut rows = records.clone();
            rows.sort_by(|a, b| {
                b.max_gap.partial_cmp(&a.max_gap)
                    .unwrap_or(std::cmp::Ordering::Equal)
            });
            rows.into_iter().take(64)
                .map(|r| format!(
                    "player_id={} tag={} distance={:.1} first_ms={} last_ms={} samples={} better_samples={} outlet_id={} margin={:.1} max_appetite={:.3} min_threshold={:.3} max_gap={:.3} outcome={}",
                    r.player_id, r.tag, r.distance, r.first_ms, r.last_ms, r.samples,
                    r.better_placed_samples, r.outlet_id, r.max_margin,
                    r.max_appetite, r.min_threshold, r.max_gap, r.outcome
                )).collect()
        }
    }
}
'@
$core = Replace-Once $core $oldHelperDiag $newHelperDiag 'note_opportunity(' "Add possession-level shot opportunity diagnostics"

$oldDecisionStart = @'
        let appetite = self.appetite();
        let bar = self.bar();
'@
$newDecisionStart = @'
        let appetite = self.appetite();
        let bar = self.bar();

        #[cfg(feature = "match-logs")]
        {
            let possession_start = self.ctx.current_tick()
                .saturating_sub(self.ctx.tick_context.ball.ownership_duration as u64);
            let opportunity_key = possession_start.wrapping_mul(0x9E37_79B9_7F4A_7C15)
                ^ (self.ctx.player.id as u64).wrapping_mul(0xBF58_476D_1CE4_E5B9);
            let outlet_id = bar.outlet.as_ref().map(|target| target.id).unwrap_or(0);
            let margin = bar.outlet.as_ref().map(|target| {
                self.distance - (self.ctx.player().opponent_goal_position() - target.position).magnitude()
            }).unwrap_or(0.0);
            helper_diag::HelperDiag::note_opportunity(
                opportunity_key, self.ctx.context.total_match_time,
                self.ctx.player.id, self.tag, self.distance, appetite.value,
                bar.threshold, bar.better_placed, outlet_id, margin, 0,
            );
        }
'@
$core = Replace-Once $core $oldDecisionStart $newDecisionStart 'helper_diag::HelperDiag::note_opportunity(' "Record unique shot opportunities"

$oldShoot = @'
            return ShotDecision::Shoot { reason: self.tag };
'@
$newShoot = @'
            #[cfg(feature = "match-logs")]
            {
                let possession_start = self.ctx.current_tick()
                    .saturating_sub(self.ctx.tick_context.ball.ownership_duration as u64);
                let opportunity_key = possession_start.wrapping_mul(0x9E37_79B9_7F4A_7C15)
                    ^ (self.ctx.player.id as u64).wrapping_mul(0xBF58_476D_1CE4_E5B9);
                helper_diag::HelperDiag::note_opportunity(
                    opportunity_key, self.ctx.context.total_match_time,
                    self.ctx.player.id, self.tag, self.distance, appetite.value,
                    bar.threshold, bar.better_placed,
                    bar.outlet.as_ref().map(|target| target.id).unwrap_or(0), 0.0, 1,
                );
            }
            return ShotDecision::Shoot { reason: self.tag };
'@
$core = Replace-Once $core $oldShoot $newShoot 'bar.outlet.as_ref().map(|target| target.id).unwrap_or(0), 0.0, 1,' "Count unique shot outcomes"

$oldPass = @'
        if bar.better_placed {
            #[cfg(feature = "match-logs")]
            helper_diag::PASS_DEFERRAL.fetch_add(1, Ordering::Relaxed);
            #[cfg(feature = "match-logs")]
            TimeBandDiag::record_reject(4, self.distance);
            return ShotDecision::Pass;
        }
'@
$newPass = @'
        if bar.better_placed {
            #[cfg(feature = "match-logs")]
            helper_diag::PASS_DEFERRAL.fetch_add(1, Ordering::Relaxed);
            #[cfg(feature = "match-logs")]
            TimeBandDiag::record_reject(4, self.distance);
            #[cfg(feature = "match-logs")]
            {
                let possession_start = self.ctx.current_tick()
                    .saturating_sub(self.ctx.tick_context.ball.ownership_duration as u64);
                let opportunity_key = possession_start.wrapping_mul(0x9E37_79B9_7F4A_7C15)
                    ^ (self.ctx.player.id as u64).wrapping_mul(0xBF58_476D_1CE4_E5B9);
                helper_diag::HelperDiag::note_opportunity(
                    opportunity_key, self.ctx.context.total_match_time,
                    self.ctx.player.id, self.tag, self.distance, appetite.value,
                    bar.threshold, true,
                    bar.outlet.as_ref().map(|target| target.id).unwrap_or(0), 0.0, 2,
                );
            }
            return ShotDecision::Pass;
        }
'@
$core = Replace-Once $core $oldPass $newPass 'bar.outlet.as_ref().map(|target| target.id).unwrap_or(0), 0.0, 2,' "Count unique better-placed pass deferrals"

$oldChase = @'
    pub struct KeeperChaseDiag;

    impl KeeperChaseDiag {
        /// One exit from `TakeBall`, by reason, and whether it happened on
        /// the tick he arrived.
        pub fn note_exit(reason: usize, first_tick: bool) {
            if first_tick {
                GK_CHASE_EXIT[0].fetch_add(1, Ordering::Relaxed);
                if reason < GK_CHASE_EXIT.len() {
                    GK_CHASE_EXIT[reason].fetch_add(1, Ordering::Relaxed);
                }
            } else {
                GK_CHASE_EXIT[7].fetch_add(1, Ordering::Relaxed);
            }
        }

        pub fn snapshot() -> [u64; 8] {
            let mut out = [0u64; 8];
            for (slot, c) in out.iter_mut().zip(GK_CHASE_EXIT.iter()) {
                *slot = c.load(Ordering::Relaxed);
            }
            out
        }
    }
'@
$newChase = @'
    pub struct KeeperChaseDiag;

    pub static GK_CHASE_TARGET_TRACE: Mutex<Vec<String>> = Mutex::new(Vec::new());

    impl KeeperChaseDiag {
        /// Count every exit by reason; separately retain the first-tick and
        /// later-exit totals. The old counter only recorded reasons on the
        /// first tick, leaving ordinary exits unclassified.
        pub fn note_exit(reason: usize, first_tick: bool) {
            if first_tick {
                GK_CHASE_EXIT[0].fetch_add(1, Ordering::Relaxed);
            } else {
                GK_CHASE_EXIT[7].fetch_add(1, Ordering::Relaxed);
            }
            if (1..=6).contains(&reason) {
                GK_CHASE_EXIT[reason].fetch_add(1, Ordering::Relaxed);
            }
        }

        pub fn snapshot() -> [u64; 8] {
            let mut out = [0u64; 8];
            for (slot, c) in out.iter_mut().zip(GK_CHASE_EXIT.iter()) {
                *slot = c.load(Ordering::Relaxed);
            }
            out
        }

        pub fn clear_target_trace() {
            if let Ok(mut trace) = GK_CHASE_TARGET_TRACE.lock() {
                trace.clear();
            }
        }

        pub fn note_target_trace(line: String) {
            if let Ok(mut trace) = GK_CHASE_TARGET_TRACE.lock() {
                if trace.len() < 256 {
                    trace.push(line);
                }
            }
        }

        pub fn target_trace_snapshot() -> Vec<String> {
            GK_CHASE_TARGET_TRACE
                .lock()
                .map(|trace| trace.clone())
                .unwrap_or_default()
        }
    }
'@
if (-not $core.Contains("pub static GK_CHASE_TARGET_TRACE")) {
    $chasePattern = '(?s)    pub struct KeeperChaseDiag;.*?(?=    /// \*\*Why a goalkeeper''s one-on-one ends\.)'
    $chaseCount = [regex]::Matches($core, $chasePattern).Count
    if ($chaseCount -ne 1) { throw "Keeper chase diagnostic block count was $chaseCount; expected exactly 1. Check pinned Open Football source." }
    $core = [regex]::Replace($core, $chasePattern, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $newChase + "`n`n" }, 1)
}

$core = Replace-Once $core '    pub const WFACTORS: usize = 16;' '    pub const WFACTORS: usize = 31;' 'pub const WFACTORS: usize = 31' "Expand shot factor diagnostics"

$core = Replace-Once $core `
'        let settle_window: u64 = 900_000;
        if self.ctx.context.total_match_time < settle_window {
            let progress = self.ctx.context.total_match_time as f32 / settle_window as f32;
            situational *= 0.55 + 0.45 * progress;
        }' `
'        let settle_window: u64 = var("OF_SHOT_SETTLE_MS")
            .ok()
            .and_then(|value| value.parse::<u64>().ok())
            .unwrap_or(900_000);
        if self.ctx.context.total_match_time < settle_window {
            let progress = self.ctx.context.total_match_time as f32 / settle_window.max(1) as f32;
            situational *= 0.55 + 0.45 * progress;
        }' `
'var("OF_SHOT_SETTLE_MS")' "Allow controlled shot-settle timing for short match tests"

$oldFactorComment = @'
    /// Per-distance-band sums (x1000) of each multiplicative factor in
    /// the willingness product, so the distance-correlated suppressor
    /// can be READ rather than guessed at. Order:
    /// 0 urge, 1 reach, 2 angle_quality, 3 lane, 4 poise, 5 boldness,
    /// 6 situational, 7 psychology, 8 final appetite,
    /// 9 pressure_clarity, 10 corridor_clarity, 11 threshold.
'@
$newFactorComment = @'
    /// Per-distance-band sums of the appetite and threshold components.
    /// 0-15 retain the original factor order; 16 target_size, 17 angle_term,
    /// 18 corridor, 19 clear_run, 20 pressure_lift, 21 discernment,
    /// 22 desire, 23 shot_history, 24 spread, 25 range_ease, 26 bar_shape,
    /// 27 bar_level, 28 bar_population, 29 bar_unfloored, 30 threshold_floor.
'@
$core = Replace-Once $core $oldFactorComment $newFactorComment '30 threshold_floor.' "Update shot factor documentation"

$oldFactors = @'
            TimeBandDiag::record_will_factors(
                dband,
                [
                    appetite.urge,
                    self.reach,
                    self.sight_angle_quality,
                    self.sight_lane,
                    self.poise,
                    appetite.boldness,
                    appetite.situational,
                    Psychology::initiative_for(&self.ctx.context.psychology, self.ctx.player.id),
                    appetite.value,
                    self.sight_pressure_clarity,
                    self.sight_corridor_clarity,
                    bar.threshold,
                    ShotBarPopulation::quality(self.ctx),
                    MatchStandard::of(
                        &self.ctx.context.home_skill_aggregates,
                        &self.ctx.context.away_skill_aggregates,
                    ),
                    MatchStandard::keeper_of(
                        &self.ctx.context.home_skill_aggregates,
                        &self.ctx.context.away_skill_aggregates,
                    ),
                    (self.ctx.context.home_skill_aggregates.defensive_quality
                        + self.ctx.context.away_skill_aggregates.defensive_quality)
                        * 0.5,
                ],
            );
'@
$newFactors = @'
            let discernment = (1.0 + (self.selection - 0.5) * 0.9).clamp(0.55, 1.45);
            let desire = self.desire();
            let shots_so_far = self.ctx.memory().shots_taken;
            let shot_history = if shots_so_far > 14 {
                (1.0 - (shots_so_far - 14) as f32 * 0.04).clamp(0.35, 1.0)
            } else {
                1.0
            };
            let mut range_ease = self.speculative_ease().max(self.close_ease());
            if bar.better_placed {
                range_ease = 0.0;
            }
            let spread = self.spread();
            let bar_shape = RELIEF_REFERENCE_BASE + spread * 0.24 - range_ease;
            let bar_level = ShotBarPopulation::base() / RELIEF_REFERENCE_BASE;
            let bar_population = ShotBarPopulation::scale(self.ctx);
            let bar_unfloored = bar_shape * bar_level * bar_population;
            let threshold_floor = LONG_RANGE_FLOOR * bar_level * bar_population;
            let target_size = self.sight_angle_clarity.clamp(0.0, 1.0).powf(TARGET_SIZE_WEIGHT);
            let angle_term = self.sight_angle_quality.powf(0.45);
            let corridor_floor = {
                let near = 1.0 - (self.distance / CORRIDOR_FLOOR_SPAN).clamp(0.0, 1.0);
                CORRIDOR_FLOOR_FAR + (CORRIDOR_FLOOR_NEAR - CORRIDOR_FLOOR_FAR) * near
            };
            let corridor = corridor_floor + (1.0 - corridor_floor) * self.sight_corridor_clarity;
            let clear_run = 1.0 + (1.0 - self.sight_cover).clamp(0.0, 1.0) * THROUGH_ON_GOAL_LIFT;
            let pressure_lift = 1.0 + self.pressure * 0.30;
            TimeBandDiag::record_will_factors(
                dband,
                [
                    appetite.urge,
                    self.reach,
                    self.sight_angle_quality,
                    self.sight_lane,
                    self.poise,
                    appetite.boldness,
                    appetite.situational,
                    Psychology::initiative_for(&self.ctx.context.psychology, self.ctx.player.id),
                    appetite.value,
                    self.sight_pressure_clarity,
                    self.sight_corridor_clarity,
                    bar.threshold,
                    ShotBarPopulation::quality(self.ctx),
                    MatchStandard::of(
                        &self.ctx.context.home_skill_aggregates,
                        &self.ctx.context.away_skill_aggregates,
                    ),
                    MatchStandard::keeper_of(
                        &self.ctx.context.home_skill_aggregates,
                        &self.ctx.context.away_skill_aggregates,
                    ),
                    (self.ctx.context.home_skill_aggregates.defensive_quality
                        + self.ctx.context.away_skill_aggregates.defensive_quality)
                        * 0.5,
                    target_size,
                    angle_term,
                    corridor,
                    clear_run,
                    pressure_lift,
                    discernment,
                    desire,
                    shot_history,
                    spread,
                    range_ease,
                    bar_shape,
                    bar_level,
                    bar_population,
                    bar_unfloored,
                    threshold_floor,
                ],
            );
'@
$core = Replace-Once $core $oldFactors $newFactors 'let shot_history = if shots_so_far > 14' "Record decomposed shot appetite and bar factors"

$takeBall = [System.IO.File]::ReadAllText($takeBallPath).Replace("`r`n", "`n")
$oldRestartBranch = @'
        if ctx.tick_context.ball.restart_taker == Some(ctx.player.id)
            && let Some(mark) = ctx.tick_context.ball.restart_mark
        {
            if ctx.tick_context.ball.restart_set
                || (ctx.player.position - mark).magnitude() < KeeperGoalKick::MARK_REACH * 0.5
            {
                return Some(Vector3::zeros());
            }
            return Some(
                SteeringBehavior::Arrive {
                    target: mark,
                    slowing_distance: 6.0,
                }
                .calculate(ctx.player)
                .velocity
                    * KeeperGoalKick::BACKING_PACE,
            );
        }
'@
$newRestartBranch = @'
        if ctx.tick_context.ball.restart_taker == Some(ctx.player.id)
            && let Some(mark) = ctx.tick_context.ball.restart_mark
        {
            let mark_distance = (ctx.player.position - mark).magnitude();
            let waiting_for_restart = ctx.tick_context.ball.restart_set;
            let arrived_at_mark = mark_distance < KeeperGoalKick::MARK_REACH * 0.5;
            #[cfg(feature = "match-logs")]
            if ctx.in_state_time == 0 || ctx.in_state_time % 20 == 0 {
                let action = if waiting_for_restart {
                    "restart_set_wait"
                } else if arrived_at_mark {
                    "at_mark_wait"
                } else {
                    "arrive_mark"
                };
                KeeperChaseDiag::note_target_trace(format!(
                    "t={}ms player={} age_ticks={} mode=restart_mark restart_taker=true restart_set={} mark=({:.2},{:.2},{:.2}) keeper=({:.2},{:.2},{:.2}) ball=({:.2},{:.2},{:.2}) ball_velocity=({:.2},{:.2},{:.2}) mark_distance={:.2} ball_distance={:.2} action={}",
                    ctx.context.total_match_time,
                    ctx.player.id,
                    ctx.in_state_time,
                    waiting_for_restart,
                    mark.x, mark.y, mark.z,
                    ctx.player.position.x, ctx.player.position.y, ctx.player.position.z,
                    ctx.tick_context.positions.ball.position.x,
                    ctx.tick_context.positions.ball.position.y,
                    ctx.tick_context.positions.ball.position.z,
                    ctx.tick_context.positions.ball.velocity.x,
                    ctx.tick_context.positions.ball.velocity.y,
                    ctx.tick_context.positions.ball.velocity.z,
                    mark_distance,
                    ctx.ball().distance(),
                    action
                ));
            }
            if waiting_for_restart || arrived_at_mark {
                return Some(Vector3::zeros());
            }
            return Some(
                SteeringBehavior::Arrive {
                    target: mark,
                    slowing_distance: 6.0,
                }
                .calculate(ctx.player)
                .velocity
                    * KeeperGoalKick::BACKING_PACE,
            );
        }
'@
$takeBall = Replace-Once $takeBall $oldRestartBranch $newRestartBranch "mode=restart_mark" "Trace goalkeeper restart-mark waits"

$oldTarget = @'
        let target = LooseBallChase::meeting_point(
            ctx,
            ctx.tick_context.positions.ball.position,
            ctx.tick_context.positions.ball.velocity,
        );
        let target = if ctx.tick_context.ball.restart_taker == Some(ctx.player.id) {
            target
        } else {
            KeeperSweepLimit::contain(ctx, target, &GoalkeeperSkillProfile::from_ctx(ctx))
        };
'@
$newTarget = @'
        let raw_target = LooseBallChase::meeting_point(
            ctx,
            ctx.tick_context.positions.ball.position,
            ctx.tick_context.positions.ball.velocity,
        );
        let is_restart_taker = ctx.tick_context.ball.restart_taker == Some(ctx.player.id);
        let target = if is_restart_taker {
            raw_target
        } else {
            KeeperSweepLimit::contain(ctx, raw_target, &GoalkeeperSkillProfile::from_ctx(ctx))
        };

        #[cfg(feature = "match-logs")]
        if ctx.in_state_time == 0 || ctx.in_state_time % 20 == 0 {
            KeeperChaseDiag::note_target_trace(format!(
                "t={}ms player={} age_ticks={} mode=loose_ball restart_taker={} restart_set={} restart_mark={:?} raw_target=({:.2},{:.2},{:.2}) contained_target=({:.2},{:.2},{:.2}) keeper=({:.2},{:.2},{:.2}) ball=({:.2},{:.2},{:.2}) ball_velocity=({:.2},{:.2},{:.2}) ball_distance={:.2} pass_target={:?}",
                ctx.context.total_match_time,
                ctx.player.id,
                ctx.in_state_time,
                is_restart_taker,
                ctx.tick_context.ball.restart_set,
                ctx.tick_context.ball.restart_mark,
                raw_target.x, raw_target.y, raw_target.z,
                target.x, target.y, target.z,
                ctx.player.position.x, ctx.player.position.y, ctx.player.position.z,
                ctx.tick_context.positions.ball.position.x,
                ctx.tick_context.positions.ball.position.y,
                ctx.tick_context.positions.ball.position.z,
                ctx.tick_context.positions.ball.velocity.x,
                ctx.tick_context.positions.ball.velocity.y,
                ctx.tick_context.positions.ball.velocity.z,
                ctx.ball().distance(),
                ctx.tick_context.ball.pass_target
            ));
        }
'@
$takeBall = Replace-Once $takeBall $oldTarget $newTarget "let raw_target = LooseBallChase::meeting_point(" "Goalkeeper target trace"

[System.IO.File]::WriteAllText($corePath, $core, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText($takeBallPath, $takeBall, [System.Text.UTF8Encoding]::new($false))
Write-Host "[FC_Sim] Open Football goalkeeper diagnostics patch applied."

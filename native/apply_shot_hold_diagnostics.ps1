$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$corePath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs"
$standalonePath = Join-Path $PSScriptRoot "src/bin/open_football_standalone.rs"

if (-not (Test-Path $corePath)) { throw "Open Football source not found: $corePath. Run git submodule update --init --recursive." }
if (-not (Test-Path $standalonePath)) { throw "Standalone runner source not found: $standalonePath." }

function Replace-Once([string]$Text, [string]$Old, [string]$New, [string]$Marker, [string]$Label) {
    $Text = $Text.Replace("`r`n", "`n")
    $Old = $Old.Replace("`r`n", "`n")
    $New = $New.Replace("`r`n", "`n")
    if ($Text.Contains($Marker)) { return $Text }
    $count = [regex]::Matches($Text, [regex]::Escape($Old)).Count
    if ($count -ne 1) { throw "$Label patch anchor count was $count; expected exactly 1. Check the pinned Open Football source." }
    return $Text.Replace($Old, $New)
}

$core = [System.IO.File]::ReadAllText($corePath).Replace("`r`n", "`n")

$core = Replace-Once $core @'
    pub static SUM_WILLINGNESS_X1000: AtomicU64 = AtomicU64::new(0);

    impl HelperDiag {
'@ @'
    pub static SUM_WILLINGNESS_X1000: AtomicU64 = AtomicU64::new(0);
    pub static FINAL_HOLD: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_TEAM_GATE: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_PLAYER_GATE: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_NO_LANE: AtomicU64 = AtomicU64::new(0);
    pub static HOLD_NO_ANGLE: AtomicU64 = AtomicU64::new(0);
    static HOLD_TRACE_SEQUENCE: AtomicU64 = AtomicU64::new(0);
    static HOLD_TRACE: Mutex<Vec<String>> = Mutex::new(Vec::new());

    impl HelperDiag {
        pub fn note_hold_trace<F>(build: F)
        where
            F: FnOnce() -> String,
        {
            let sequence = HOLD_TRACE_SEQUENCE.fetch_add(1, Ordering::Relaxed);
            if sequence % 16 != 0 { return; }
            let line = build();
            if let Ok(mut rows) = HOLD_TRACE.lock() {
                if rows.len() < 512 { rows.push(line); }
            }
        }

        pub fn hold_trace_snapshot() -> Vec<String> {
            HOLD_TRACE.lock().map(|rows| rows.clone()).unwrap_or_default()
        }

        /// Appetite and shot-bar factor sums, plus the exact per-band
        /// roll counts used as their denominator.
        pub fn factor_snapshot() -> (Vec<Vec<u64>>, Vec<u64>) {
            let sums = super::time_band_diag::TimeBandDiag::will_factor_snapshot();
            let distances = super::time_band_diag::TimeBandDiag::distance_snapshot();
            (
                sums.iter().map(|row| row.to_vec()).collect(),
                distances[2].to_vec(),
            )
        }
'@ 'static HOLD_TRACE_SEQUENCE' "Add bounded, sampled Hold trace"

# Migrate a source file left patched by the earlier diagnostic-script revision.
# The marker-based first patch is intentionally idempotent, so this explicit
# migration also handles an already-patched local submodule after a failed build.
$core = Replace-Once $core @'
    static HOLD_TRACE_SEQUENCE: AtomicU64 = AtomicU64::new(0);
    static HOLD_TRACE: Mutex<Vec<String>> = Mutex::new(Vec::new());

    pub fn note_hold_trace<F>(build: F)
    where
        F: FnOnce() -> String,
    {
        let sequence = HOLD_TRACE_SEQUENCE.fetch_add(1, Ordering::Relaxed);
        if sequence % 16 != 0 { return; }
        let line = build();
        if let Ok(mut rows) = HOLD_TRACE.lock() {
            if rows.len() < 512 { rows.push(line); }
        }
    }

    pub fn hold_trace_snapshot() -> Vec<String> {
        HOLD_TRACE.lock().map(|rows| rows.clone()).unwrap_or_default()
    }

    impl HelperDiag {
'@ @'
    static HOLD_TRACE_SEQUENCE: AtomicU64 = AtomicU64::new(0);
    static HOLD_TRACE: Mutex<Vec<String>> = Mutex::new(Vec::new());

    impl HelperDiag {
        pub fn note_hold_trace<F>(build: F)
        where
            F: FnOnce() -> String,
        {
            let sequence = HOLD_TRACE_SEQUENCE.fetch_add(1, Ordering::Relaxed);
            if sequence % 16 != 0 { return; }
            let line = build();
            if let Ok(mut rows) = HOLD_TRACE.lock() {
                if rows.len() < 512 { rows.push(line); }
            }
        }

        pub fn hold_trace_snapshot() -> Vec<String> {
            HOLD_TRACE.lock().map(|rows| rows.clone()).unwrap_or_default()
        }
'@ '        pub fn note_hold_trace' "Migrate Hold trace helpers into HelperDiag impl"

# Add the factor snapshot accessor even when the local submodule already had
# the HelperDiag trace helpers from an earlier diagnostic-script run.
$core = Replace-Once $core @'
        pub fn hold_trace_snapshot() -> Vec<String> {
            HOLD_TRACE.lock().map(|rows| rows.clone()).unwrap_or_default()
        }
'@ @'
        pub fn hold_trace_snapshot() -> Vec<String> {
            HOLD_TRACE.lock().map(|rows| rows.clone()).unwrap_or_default()
        }

        pub fn factor_snapshot() -> (Vec<Vec<u64>>, Vec<u64>) {
            let sums = super::time_band_diag::TimeBandDiag::will_factor_snapshot();
            let distances = super::time_band_diag::TimeBandDiag::distance_snapshot();
            (
                sums.iter().map(|row| row.to_vec()).collect(),
                distances[2].to_vec(),
            )
        }
'@ 'pub fn factor_snapshot()' "Expose collected shot factor sums to the standalone runner"

$core = Replace-Once $core @'
                &SUM_WILLINGNESS_X1000,
            ] {
'@ @'
                &SUM_WILLINGNESS_X1000,
                &FINAL_HOLD,
                &HOLD_TEAM_GATE,
                &HOLD_PLAYER_GATE,
                &HOLD_NO_LANE,
                &HOLD_NO_ANGLE,
            ] {
'@ '&HOLD_NO_ANGLE,' "Reset Hold diagnostic counters"

$core = Replace-Once $core @'
                &HOLD_NO_ANGLE,
            ] {
                c.store(0, Ordering::Relaxed);
            }
'@ @'
                &HOLD_NO_ANGLE,
            ] {
                c.store(0, Ordering::Relaxed);
            }
            HOLD_TRACE_SEQUENCE.store(0, Ordering::Relaxed);
            if let Ok(mut rows) = HOLD_TRACE.lock() {
                rows.clear();
            }
'@ 'HOLD_TRACE_SEQUENCE.store(0' "Reset sampled Hold trace"

$core = Replace-Once $core @'
        if !can_team || !can_player {
            #[cfg(feature = "match-logs")]
            helper_diag::HOLD_HARDGATE.fetch_add(1, Ordering::Relaxed);
            return None;
        }
'@ @'
        if !can_team || !can_player {
            #[cfg(feature = "match-logs")]
            {
                helper_diag::HOLD_HARDGATE.fetch_add(1, Ordering::Relaxed);
                if !can_team {
                    helper_diag::HOLD_TEAM_GATE.fetch_add(1, Ordering::Relaxed);
                }
                if !can_player {
                    helper_diag::HOLD_PLAYER_GATE.fetch_add(1, Ordering::Relaxed);
                }
                helper_diag::HelperDiag::note_hold_trace(|| format!(
                    "t_ms={} player_id={} reason=shoot_permission team_can_shoot={} player_can_shoot={} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
                    ctx.context.total_match_time, ctx.player.id, can_team, can_player,
                    ctx.player.position.x, ctx.player.position.y, ctx.player.position.z,
                    ctx.tick_context.positions.ball.position.x,
                    ctx.tick_context.positions.ball.position.y,
                    ctx.tick_context.positions.ball.position.z
                ));
            }
            return None;
        }
'@ 'reason=shoot_permission' "Trace team/player shooting permission gates"

$core = Replace-Once $core @'
        if distance > 320.0 {
            #[cfg(feature = "match-logs")]
            helper_diag::HOLD_FAR.fetch_add(1, Ordering::Relaxed);
            #[cfg(feature = "match-logs")]
            TimeBandDiag::record_reject(0, distance);
            return None;
        }
'@ @'
        if distance > 320.0 {
            #[cfg(feature = "match-logs")]
            {
                helper_diag::HOLD_FAR.fetch_add(1, Ordering::Relaxed);
                TimeBandDiag::record_reject(0, distance);
                helper_diag::HelperDiag::note_hold_trace(|| format!(
                    "t_ms={} player_id={} reason=beyond_range distance={:.1} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
                    ctx.context.total_match_time, ctx.player.id, distance,
                    ctx.player.position.x, ctx.player.position.y, ctx.player.position.z,
                    ctx.tick_context.positions.ball.position.x,
                    ctx.tick_context.positions.ball.position.y,
                    ctx.tick_context.positions.ball.position.z
                ));
            }
            return None;
        }
'@ 'reason=beyond_range' "Trace absolute shot-range gate"

$core = Replace-Once $core @'
        if sight.lane <= 0.0 || sight.angle_quality <= 0.0 {
            // Blind angle, or a defender physically in front of the ball.
            #[cfg(feature = "match-logs")]
            helper_diag::HOLD_NO_CLEAR.fetch_add(1, Ordering::Relaxed);
            #[cfg(feature = "match-logs")]
            TimeBandDiag::record_reject(3, distance);
            return None;
        }
'@ @'
        if sight.lane <= 0.0 || sight.angle_quality <= 0.0 {
            // Blind angle, or a defender physically in front of the ball.
            #[cfg(feature = "match-logs")]
            {
                helper_diag::HOLD_NO_CLEAR.fetch_add(1, Ordering::Relaxed);
                TimeBandDiag::record_reject(3, distance);
                if sight.lane <= 0.0 {
                    helper_diag::HOLD_NO_LANE.fetch_add(1, Ordering::Relaxed);
                }
                if sight.angle_quality <= 0.0 {
                    helper_diag::HOLD_NO_ANGLE.fetch_add(1, Ordering::Relaxed);
                }
                helper_diag::HelperDiag::note_hold_trace(|| format!(
                    "t_ms={} player_id={} reason=no_clear_sight distance={:.1} lane={:.3} angle_quality={:.3} angle_clarity={:.3} cover={:.3} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
                    ctx.context.total_match_time, ctx.player.id, distance,
                    sight.lane, sight.angle_quality, sight.angle_clarity, sight.cover,
                    ctx.player.position.x, ctx.player.position.y, ctx.player.position.z,
                    ctx.tick_context.positions.ball.position.x,
                    ctx.tick_context.positions.ball.position.y,
                    ctx.tick_context.positions.ball.position.z
                ));
            }
            return None;
        }
'@ 'reason=no_clear_sight' "Trace blocked lane and blind angle gates"

$core = Replace-Once $core @'
        if self.distance > NEVER_RELEASE_INSIDE
            && self.distance <= self.comfortable
            && releasable
            && self.ctx.player().pressure().is_under_immediate_pressure()
        {
'@ @'
        let immediate_pressure = self.ctx.player().pressure().is_under_immediate_pressure();
        if self.distance > NEVER_RELEASE_INSIDE
            && self.distance <= self.comfortable
            && releasable
            && immediate_pressure
        {
'@ 'let immediate_pressure = self.ctx.player().pressure().is_under_immediate_pressure();' "Expose the existing pressure-release decision without changing its conditions"

$core = Replace-Once $core @'
        ShotDecision::Hold
    }
}

impl ShotDecision {
'@ @'
        #[cfg(feature = "match-logs")]
        {
            helper_diag::FINAL_HOLD.fetch_add(1, Ordering::Relaxed);
            helper_diag::HelperDiag::note_hold_trace(|| {
                let outlet_id = bar.outlet.as_ref().map(|target| target.id).unwrap_or(0);
                let outlet_goal_distance = bar.outlet.as_ref()
                    .map(|target| (self.ctx.player().opponent_goal_position() - target.position).magnitude())
                    .unwrap_or(-1.0);
                let outlet_goal_margin = self.distance - outlet_goal_distance;
                let outlet_unmarked = bar.outlet.as_ref().is_some_and(|target| {
                    self.ctx.tick_context.grid.opponents(target.id, 24.0).next().is_none()
                });
                let outlet_generosity = (0.78 + self.decisions * 0.14).clamp(0.78, 0.92);
                let outlet_ratio_ok = outlet_goal_distance < self.distance * outlet_generosity;
                let outlet_margin_ok = outlet_goal_distance < self.distance - 96.0;
                format!(
                    "t_ms={} player_id={} possession_start_tick={} ownership_duration={} reason=appetite_below_threshold_no_pass tag={} distance={:.1} comfortable={:.1} reach={:.3} appetite={:.4} urge={:.4} selection={:.3} discernment={:.3} boldness={:.3} situational={:.3} desire={:.3} shots_so_far={} shot_history_factor={:.3} spread={:.3} range_ease={:.3} threshold={:.4} gap={:.4} xg={:.4} pressure={:.3} immediate_pressure={} angle_quality={:.3} angle_clarity={:.3} lane={:.3} corridor={:.3} pressure_clarity={:.3} cover={:.3} poise={:.3} better_placed={} outlet_id={} outlet_goal_distance={:.1} outlet_goal_margin={:.1} outlet_ratio_ok={} outlet_margin_ok={} outlet_unmarked={} releasable={} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
                    self.ctx.context.total_match_time, self.ctx.player.id,
                    self.ctx.current_tick().saturating_sub(self.ctx.tick_context.ball.ownership_duration as u64),
                    self.ctx.tick_context.ball.ownership_duration, self.tag,
                    self.distance, self.comfortable, self.reach, appetite.value,
                    appetite.urge, self.selection,
                    (1.0 + (self.selection - 0.5) * 0.9).clamp(0.55, 1.45),
                    appetite.boldness, appetite.situational, self.desire(),
                    self.ctx.memory().shots_taken,
                    if self.ctx.memory().shots_taken > 14 {
                        (1.0 - (self.ctx.memory().shots_taken - 14) as f32 * 0.04).clamp(0.35, 1.0)
                    } else { 1.0 },
                    self.spread(),
                    if bar.better_placed { 0.0 } else { self.speculative_ease().max(self.close_ease()) },
                    bar.threshold, appetite.value - bar.threshold,
                    self.profile.expected_xg(self.distance, self.ctx.player().has_clear_shot()),
                    self.pressure, immediate_pressure, self.sight_angle_quality,
                    self.sight_angle_clarity, self.sight_lane, self.sight_corridor_clarity,
                    self.sight_pressure_clarity, self.sight_cover, self.poise,
                    bar.better_placed, outlet_id, outlet_goal_distance, outlet_goal_margin,
                    outlet_ratio_ok, outlet_margin_ok, outlet_unmarked, releasable,
                    self.ctx.player.position.x, self.ctx.player.position.y, self.ctx.player.position.z,
                    self.ctx.tick_context.positions.ball.position.x,
                    self.ctx.tick_context.positions.ball.position.y,
                    self.ctx.tick_context.positions.ball.position.z
                )
            });
        }
        ShotDecision::Hold
    }
}

impl ShotDecision {
'@ 'reason=appetite_below_threshold_no_pass' "Trace final Hold decisions with the exact failed comparison and match state"

# Upgrade an already-patched local source so reruns receive the expanded trace fields too.
$core = Replace-Once $core @'
                    "t_ms={} player_id={} reason=appetite_below_threshold_no_pass tag={} distance={:.1} comfortable={:.1} reach={:.3} appetite={:.4} threshold={:.4} gap={:.4} xg={:.4} pressure={:.3} immediate_pressure={} angle_quality={:.3} angle_clarity={:.3} lane={:.3} corridor={:.3} pressure_clarity={:.3} cover={:.3} poise={:.3} better_placed={} outlet_id={} outlet_goal_distance={:.1} outlet_goal_margin={:.1} outlet_ratio_ok={} outlet_margin_ok={} outlet_unmarked={} releasable={} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
'@ @'
                    "t_ms={} player_id={} possession_start_tick={} ownership_duration={} reason=appetite_below_threshold_no_pass tag={} distance={:.1} comfortable={:.1} reach={:.3} appetite={:.4} urge={:.4} selection={:.3} discernment={:.3} boldness={:.3} situational={:.3} desire={:.3} shots_so_far={} shot_history_factor={:.3} spread={:.3} range_ease={:.3} threshold={:.4} gap={:.4} xg={:.4} pressure={:.3} immediate_pressure={} angle_quality={:.3} angle_clarity={:.3} lane={:.3} corridor={:.3} pressure_clarity={:.3} cover={:.3} poise={:.3} better_placed={} outlet_id={} outlet_goal_distance={:.1} outlet_goal_margin={:.1} outlet_ratio_ok={} outlet_margin_ok={} outlet_unmarked={} releasable={} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
'@ 'possession_start_tick={}' "Expand existing Hold trace format"

$core = Replace-Once $core @'
                    self.ctx.context.total_match_time, self.ctx.player.id, self.tag,
                    self.distance, self.comfortable, self.reach, appetite.value,
                    bar.threshold, appetite.value - bar.threshold,
'@ @'
                    self.ctx.context.total_match_time, self.ctx.player.id,
                    self.ctx.current_tick().saturating_sub(self.ctx.tick_context.ball.ownership_duration as u64),
                    self.ctx.tick_context.ball.ownership_duration, self.tag,
                    self.distance, self.comfortable, self.reach, appetite.value,
                    appetite.urge, self.selection,
                    (1.0 + (self.selection - 0.5) * 0.9).clamp(0.55, 1.45),
                    appetite.boldness, appetite.situational, self.desire(),
                    self.ctx.memory().shots_taken,
                    if self.ctx.memory().shots_taken > 14 {
                        (1.0 - (self.ctx.memory().shots_taken - 14) as f32 * 0.04).clamp(0.35, 1.0)
                    } else { 1.0 },
                    self.spread(),
                    if bar.better_placed { 0.0 } else { self.speculative_ease().max(self.close_ease()) },
                    bar.threshold, appetite.value - bar.threshold,
'@ 'self.ctx.current_tick().saturating_sub' "Expand existing Hold trace arguments"

# Keep reruns safe when the local Open Football submodule was patched by an earlier revision.
$core = $core.Replace("helper_diag::note_hold_trace(", "helper_diag::HelperDiag::note_hold_trace(")
$core = $core.Replace("helper_diag::hold_trace_snapshot()", "helper_diag::HelperDiag::hold_trace_snapshot()")
[System.IO.File]::WriteAllText($corePath, $core, [System.Text.UTF8Encoding]::new($false))

$standalone = [System.IO.File]::ReadAllText($standalonePath).Replace("`r`n", "`n")
$standalone = $standalone.Replace("helper_diag::hold_trace_snapshot()", "helper_diag::HelperDiag::hold_trace_snapshot()")

# Export the 31 factor sums already collected by Open Football. The previous
# run accumulated these values but never printed them, so the analysis could
# not identify which multiplier suppresses appetite or raises the bar.
$standalone = Replace-Once $standalone @'
    println!("[FC_Sim][ForwardShotHoldSummary] final_hold={} team_gate={} player_gate={} beyond_range={} no_lane={} no_angle={} sampled_trace={}",
'@ @'
    const SHOT_FACTOR_NAMES: [&str; 31] = [
        "urge", "reach", "angle_quality", "lane", "poise", "boldness",
        "situational", "psychology", "final_appetite", "pressure_clarity",
        "corridor_clarity", "threshold", "population_quality", "match_standard",
        "keeper_standard", "defensive_quality", "target_size", "angle_term",
        "corridor", "clear_run", "pressure_lift", "discernment", "desire",
        "shot_history", "spread", "range_ease", "bar_shape", "bar_level",
        "bar_population", "bar_unfloored", "threshold_floor",
    ];
    const SHOT_DISTANCE_BANDS: [&str; 6] = [
        "under_48", "48_88", "88_132", "132_176", "176_240", "240_plus",
    ];
    let (factor_sums, factor_samples) = helper_diag::HelperDiag::factor_snapshot();
    for (factor_index, factor_name) in SHOT_FACTOR_NAMES.iter().enumerate() {
        for band in 0..SHOT_DISTANCE_BANDS.len() {
            let samples = factor_samples[band];
            let mean = if samples > 0 {
                factor_sums[factor_index][band] as f64 / 1_000_000.0 / samples as f64
            } else {
                0.0
            };
            println!("[FC_Sim][ForwardShotFactor] factor={} band={} samples={} mean={:.6}",
                factor_name, SHOT_DISTANCE_BANDS[band], samples, mean);
        }
    }
    println!("[FC_Sim][ForwardShotHoldSummary] final_hold={} team_gate={} player_gate={} beyond_range={} no_lane={} no_angle={} sampled_trace={}",
'@ 'factor={} band={} samples={}' "Export per-distance Appetite and Threshold factors"

$standalone = Replace-Once $standalone @'
    println!("[FC_Sim][ForwardShotHoldSummary] final_hold={} team_gate={} player_gate={} beyond_range={} no_lane={} no_angle={} sampled_trace={}",
'@ @'
    const SHOT_FACTOR_NAMES: [&str; 31] = [
        "urge", "reach", "angle_quality", "lane", "poise", "boldness",
        "situational", "psychology", "final_appetite", "pressure_clarity",
        "corridor_clarity", "threshold", "population_quality", "match_standard",
        "keeper_standard", "defensive_quality", "target_size", "angle_term",
        "corridor", "clear_run", "pressure_lift", "discernment", "desire",
        "shot_history", "spread", "range_ease", "bar_shape", "bar_level",
        "bar_population", "bar_unfloored", "threshold_floor",
    ];
    const SHOT_DISTANCE_BANDS: [&str; 6] = [
        "under_48", "48_88", "88_132", "132_176", "176_240", "240_plus",
    ];
    let (factor_sums, factor_samples) = helper_diag::HelperDiag::factor_snapshot();
    for (factor_index, factor_name) in SHOT_FACTOR_NAMES.iter().enumerate() {
        for band in 0..SHOT_DISTANCE_BANDS.len() {
            let samples = factor_samples[band];
            let mean = if samples > 0 {
                factor_sums[factor_index][band] as f64 / 1_000_000.0 / samples as f64
            } else {
                0.0
            };
            println!("[FC_Sim][ForwardShotFactor] factor={} band={} samples={} mean={:.6}",
                factor_name, SHOT_DISTANCE_BANDS[band], samples, mean);
        }
    }
    println!("[FC_Sim][ForwardShotHoldSummary] final_hold={} team_gate={} player_gate={} beyond_range={} no_lane={} no_angle={} sampled_trace={}",
'@ 'ForwardShotFactor]' "Migrate existing standalone runner to print collected factors"
$standalone = Replace-Once $standalone @'
    for trace in helper_diag::HelperDiag::opportunity_trace() {
        println!("[FC_Sim][ForwardShotBetterPlacedTrace] {}", trace);
    }
'@ @'
    for trace in helper_diag::HelperDiag::opportunity_trace() {
        println!("[FC_Sim][ForwardShotBetterPlacedTrace] {}", trace);
    }
    println!("[FC_Sim][ForwardShotHoldSummary] final_hold={} team_gate={} player_gate={} beyond_range={} no_lane={} no_angle={} sampled_trace={}",
        helper_diag::FINAL_HOLD.load(Relaxed),
        helper_diag::HOLD_TEAM_GATE.load(Relaxed),
        helper_diag::HOLD_PLAYER_GATE.load(Relaxed),
        helper_diag::HOLD_FAR.load(Relaxed),
        helper_diag::HOLD_NO_LANE.load(Relaxed),
        helper_diag::HOLD_NO_ANGLE.load(Relaxed),
        helper_diag::HelperDiag::hold_trace_snapshot().len());
    for trace in helper_diag::HelperDiag::hold_trace_snapshot() {
        println!("[FC_Sim][ForwardShotHoldTrace] {}", trace);
    }
'@ '[FC_Sim][ForwardShotHoldTrace]' "Export Hold summary and sampled player/time traces"
[System.IO.File]::WriteAllText($standalonePath, $standalone, [System.Text.UTF8Encoding]::new($false))

Write-Host "[ShotHoldDiagnostics] Open Football Hold traces applied."

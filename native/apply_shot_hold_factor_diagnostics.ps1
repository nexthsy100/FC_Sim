$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$shotPath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs"
if (-not (Test-Path $shotPath)) { throw "Open Football shot decision source missing: $shotPath" }

$crlf = [string]([char]13) + [char]10
$lf = [string][char]10
$shot = [System.IO.File]::ReadAllText($shotPath).Replace($crlf, $lf)

function Replace-Once([string]$Text, [string]$Old, [string]$New, [string]$Marker, [string]$Label) {
    $Old = $Old.Replace($crlf, $lf)
    $New = $New.Replace($crlf, $lf)
    if ($Text.Contains($Marker)) { return $Text }
    $count = [regex]::Matches($Text, [regex]::Escape($Old)).Count
    if ($count -ne 1) { throw "$Label anchor count was $count; expected exactly 1. Confirm linked diagnostics ran first and the pinned Open Football source is unchanged." }
    return $Text.Replace($Old, $New)
}

# Capture the exact factors used by the existing Appetite and Threshold formulas.
# This block runs only while writing a match-log diagnostic; it does not feed
# any value back into the decision or alter the original calculations.
$shot = Replace-Once $shot @'
                let outlet_ratio_ok = outlet_goal_distance < self.distance * outlet_generosity;
'@ @'
                let outlet_ratio_ok = outlet_goal_distance < self.distance * outlet_generosity;
                let diag_spread = self.spread();
                let diag_range_ease = if bar.better_placed {
                    0.0
                } else {
                    self.speculative_ease().max(self.close_ease())
                };
                let diag_bar_shape = RELIEF_REFERENCE_BASE + diag_spread * 0.24 - diag_range_ease;
                let diag_bar_level = ShotBarPopulation::base() / RELIEF_REFERENCE_BASE;
                let diag_bar_population = ShotBarPopulation::scale(self.ctx);
                let diag_bar_unfloored = diag_bar_shape * diag_bar_level * diag_bar_population;
                let diag_threshold_floor = LONG_RANGE_FLOOR * diag_bar_level * diag_bar_population;
                let diag_target_size = self.sight_angle_clarity.clamp(0.0, 1.0).powf(TARGET_SIZE_WEIGHT);
                let diag_angle_term = self.sight_angle_quality.powf(0.45);
                let diag_corridor_floor = {
                    let near = 1.0 - (self.distance / CORRIDOR_FLOOR_SPAN).clamp(0.0, 1.0);
                    CORRIDOR_FLOOR_FAR + (CORRIDOR_FLOOR_NEAR - CORRIDOR_FLOOR_FAR) * near
                };
                let diag_corridor = diag_corridor_floor
                    + (1.0 - diag_corridor_floor) * self.sight_corridor_clarity;
                let diag_clear_run = 1.0
                    + (1.0 - self.sight_cover).clamp(0.0, 1.0) * THROUGH_ON_GOAL_LIFT;
                let diag_pressure_lift = 1.0 + self.pressure * 0.30;
                let diag_discernment = (1.0 + (self.selection - 0.5) * 0.9).clamp(0.55, 1.45);
                let diag_desire = self.desire();
                let diag_boldness = self.temperament();
                let diag_situational = self.situational();
                let diag_shot_history_factor = if self.ctx.memory().shots_taken > 14 {
                    (1.0 - (self.ctx.memory().shots_taken - 14) as f32 * 0.04).clamp(0.35, 1.0)
                } else { 1.0 };
'@ 'let diag_bar_shape =' "Compute Appetite and Threshold factor snapshot"

$shot = Replace-Once $shot @'
corridor_strongest_block={:.3} corridor_strongest_id={} better_placed={} outlet_id={}
'@ @'
corridor_strongest_block={:.3} corridor_strongest_id={} target_size={:.4} angle_term={:.4} corridor_floor={:.4} corridor_factor={:.4} clear_run={:.4} pressure_lift={:.4} discernment={:.4} boldness={:.4} situational={:.4} desire={:.4} shot_history_factor_exact={:.4} bar_shape={:.4} bar_level={:.4} bar_population={:.4} bar_unfloored={:.4} threshold_floor={:.4} range_ease={:.4} spread={:.4} better_placed={} outlet_id={}
'@ 'target_size={:.4} angle_term={:.4}' "Add factor values to the same Hold trace"

$shot = Replace-Once $shot @'
                    self.sight_corridor_strongest_block, self.sight_corridor_strongest_id,
                    bar.better_placed, outlet_id, outlet_goal_distance, outlet_goal_margin,
'@ @'
                    self.sight_corridor_strongest_block, self.sight_corridor_strongest_id,
                    diag_target_size, diag_angle_term, diag_corridor_floor, diag_corridor,
                    diag_clear_run, diag_pressure_lift, diag_discernment, diag_boldness,
                    diag_situational, diag_desire, diag_shot_history_factor,
                    diag_bar_shape, diag_bar_level, diag_bar_population, diag_bar_unfloored,
                    diag_threshold_floor, diag_range_ease, diag_spread,
                    bar.better_placed, outlet_id, outlet_goal_distance, outlet_goal_margin,
'@ 'diag_threshold_floor, diag_range_ease' "Pass factor values into Hold trace format"

[System.IO.File]::WriteAllText($shotPath, $shot, [System.Text.UTF8Encoding]::new($false))
Write-Host "[ShotHoldFactorDiagnostics] Exact Appetite/Threshold factors added to linked Hold trace. Gameplay decision logic unchanged."

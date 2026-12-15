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

# The pinned source may already contain the original factor snapshot from an
# earlier diagnostic pass. Remove a second contiguous copy of those factor
# declarations before validating/inserting anything; preserve the Poise and
# geometry declarations that follow the first copy.
$duplicateFactorBlock = @'
                let diag_spread = self.spread();
                let diag_range_ease = if bar.better_placed {
                    0.0
                } else {
                    self.speculative_ease().max(self.close_ease())
                };
                let diag_bar_shape = RELIEF_REFERENCE_BASE + diag_spread * 0.24 - diag_range_ease;
                let diag_bar_level = ShotBarPopulation::base() / RELIEF_REFERENCE_BASE;
                let diag_bar_population = ShotBarPopulation::scale(self.ctx);
                let diag_target_size = self.sight_angle_clarity.clamp(0.0, 1.0).powf(TARGET_SIZE_WEIGHT);
                let diag_angle_term = self.sight_angle_quality.powf(0.45);
                let diag_corridor_floor = {
                    let near = 1.0 - (self.distance / CORRIDOR_FLOOR_SPAN).clamp(0.0, 1.0);
                    CORRIDOR_FLOOR_FAR + (CORRIDOR_FLOOR_NEAR - CORRIDOR_FLOOR_FAR) * near
                };
                let diag_corridor = diag_corridor_floor
                    + (1.0 - diag_corridor_floor) * self.sight_corridor_clarity;
'@
$duplicateCount = [regex]::Matches($shot, [regex]::Escape($duplicateFactorBlock)).Count
if ($duplicateCount -gt 1) {
    # Keep the first occurrence; remove subsequent exact copies only.
    $first = $shot.IndexOf($duplicateFactorBlock)
    $prefix = $shot.Substring(0, $first + $duplicateFactorBlock.Length)
    $suffix = $shot.Substring($first + $duplicateFactorBlock.Length).Replace($duplicateFactorBlock, '')
    $shot = $prefix + $suffix
}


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
                // Exact Poise decomposition: diagnostic-only mirrors of the original formula.
                let diag_minute = sc::minute_from_ms(self.ctx.context.total_match_time);
                let diag_first_touch_skill = sc::n(sc::eff(self.ctx.player, ActionContext::technical(diag_minute), |p| {
                    p.skills.technical.first_touch
                }));
                let diag_composure_skill = sc::n(sc::eff(self.ctx.player, ActionContext::mental(diag_minute), |p| {
                    p.skills.mental.composure
                }));
                let diag_strength_norm = (self.ctx.player.skills.physical.strength / 20.0).clamp(0.0, 1.0);
                let diag_agility_norm = (self.ctx.player.skills.physical.agility / 20.0).clamp(0.0, 1.0);
                let diag_sprinting = Poise::pace(self.ctx);
                let diag_body_control = self.profile.body_control;
                let diag_stretched = (diag_sprinting * (1.0 - diag_body_control)).clamp(0.0, 1.0);
                let diag_stretch_factor = 1.0 - diag_stretched * STRETCH_COST;
                let diag_physical_balance = (diag_strength_norm + diag_agility_norm
                    + diag_first_touch_skill + diag_composure_skill) / 4.0;
                let diag_balance_factor = 0.80 + diag_physical_balance * 0.20;
                let diag_first_time = Poise::first_time(self.ctx);
                let diag_first_time_factor = 1.0 - diag_first_time * FIRST_TIME_COST;
                let diag_poise_reconstructed = (diag_stretch_factor * diag_balance_factor * diag_first_time_factor).clamp(0.0, 1.0);
                let diag_poise_delta = diag_poise_reconstructed - self.poise;
                let diag_goal_position = self.ctx.player().opponent_goal_position();
                let diag_goal_lateral_offset = (self.ctx.player.position.y - diag_goal_position.y).abs();
                let diag_goal_distance = (diag_goal_position - self.ctx.player.position).norm();
                let diag_visible_opening_rad = (
                    (diag_goal_lateral_offset + 29.0).atan2(diag_goal_distance.max(1.0))
                    - (diag_goal_lateral_offset - 29.0).atan2(diag_goal_distance.max(1.0))
                ).abs();
'@ 'let diag_target_size =' "Compute Appetite factors and Poise/goal-geometry component snapshot"

function Ensure-HoldTraceFormatFragment([string]$Text, [string]$Old, [string]$New, [string]$Marker, [string]$Label) {
    $start = $Text.IndexOf('reason=appetite_below_threshold_no_pass')
    if ($start -lt 0) { throw "${Label}: Hold trace format string was not found." }
    $end = $Text.IndexOf([char]34, $start)
    if ($end -lt 0) { throw "${Label}: Hold trace format string terminator was not found." }
    $format = $Text.Substring($start, $end - $start)
    if ($format.Contains($Marker)) { return $Text }
    $count = [regex]::Matches($format, [regex]::Escape($Old)).Count
    if ($count -ne 1) { throw "${Label}: format fragment count was $count; expected exactly 1. No source was written." }
    $updatedFormat = $format.Replace($Old, $New)
    return $Text.Substring(0, $start) + $updatedFormat + $Text.Substring($end)
}

$shot = Ensure-HoldTraceFormatFragment $shot `
    'angle_term={:.4} corridor_floor={:.4}' `
    'angle_term={:.4} angle_clarity_raw={:.4} visible_opening_rad={:.4} goal_distance={:.1} goal_lateral_offset={:.1} corridor_floor={:.4}' `
    'angle_clarity_raw={:.4}' "Add goal-geometry values to the same Hold trace"

$shot = Ensure-HoldTraceFormatFragment $shot `
    'shot_history_factor_exact={:.4} bar_shape={:.4}' `
    'shot_history_factor_exact={:.4} poise_sprinting={:.4} poise_body_control={:.4} poise_stretched={:.4} poise_stretch_factor={:.4} poise_reconstructed={:.4} poise_delta={:.5} strength_norm={:.4} agility_norm={:.4} first_touch_skill={:.4} composure_skill={:.4} physical_balance={:.4} balance_factor={:.4} first_time_cost_input={:.4} first_time_factor={:.4} bar_shape={:.4}' `
    'poise_sprinting={:.4}' "Add Poise values to the same Hold trace"

$traceStart = $shot.IndexOf('reason=appetite_below_threshold_no_pass')
$traceEnd = if ($traceStart -ge 0) { $shot.IndexOf([char]34, $traceStart) } else { -1 }
if ($traceStart -lt 0 -or $traceEnd -lt 0) { throw "Final Hold trace format validation failed; source was not written." }
$traceFormat = $shot.Substring($traceStart, $traceEnd - $traceStart)
foreach ($requiredField in @('angle_clarity_raw={:.4}', 'visible_opening_rad={:.4}', 'goal_distance={:.1}', 'goal_lateral_offset={:.1}', 'poise_sprinting={:.4}', 'poise_body_control={:.4}', 'poise_stretched={:.4}', 'poise_stretch_factor={:.4}', 'poise_reconstructed={:.4}', 'poise_delta={:.5}', 'strength_norm={:.4}', 'agility_norm={:.4}', 'first_touch_skill={:.4}', 'composure_skill={:.4}', 'physical_balance={:.4}', 'balance_factor={:.4}', 'first_time_cost_input={:.4}', 'first_time_factor={:.4}')) {
    if (-not $traceFormat.Contains($requiredField)) { throw "Final Hold trace format is missing $requiredField; source was not written." }
}

$oldArgumentBlock = @'
                    diag_target_size, diag_angle_term, diag_corridor_floor, diag_corridor,
                    diag_clear_run, diag_pressure_lift, diag_discernment, diag_boldness,
                    diag_situational, diag_desire, diag_shot_history_factor,
'@
$newArgumentBlock = @'
                    diag_target_size, diag_angle_term, self.sight_angle_clarity,
                    diag_visible_opening_rad, diag_goal_distance, diag_goal_lateral_offset,
                    diag_corridor_floor, diag_corridor,
                    diag_clear_run, diag_pressure_lift, diag_discernment, diag_boldness,
                    diag_situational, diag_desire, diag_shot_history_factor,
                    diag_sprinting, diag_body_control, diag_stretched, diag_stretch_factor,
                    diag_poise_reconstructed, diag_poise_delta, diag_strength_norm, diag_agility_norm,
                    diag_first_touch_skill, diag_composure_skill, diag_physical_balance, diag_balance_factor,
                    diag_first_time, diag_first_time_factor,
'@

# Detect an already-complete argument block by its boundaries and contents,
# not by an exact whitespace-sensitive multi-line match.
$argumentStart = $shot.IndexOf('diag_target_size, diag_angle_term, self.sight_angle_clarity,')
$argumentEnd = if ($argumentStart -ge 0) {
    $shot.IndexOf('diag_first_time, diag_first_time_factor,', $argumentStart)
} else { -1 }

if ($argumentStart -ge 0 -and $argumentEnd -ge 0) {
    $argumentBlock = $shot.Substring($argumentStart, $argumentEnd - $argumentStart + 'diag_first_time, diag_first_time_factor,'.Length)
    foreach ($requiredArgument in @('diag_visible_opening_rad', 'diag_goal_distance', 'diag_goal_lateral_offset', 'diag_sprinting', 'diag_body_control', 'diag_stretched', 'diag_stretch_factor', 'diag_poise_reconstructed', 'diag_poise_delta', 'diag_strength_norm', 'diag_agility_norm', 'diag_first_touch_skill', 'diag_composure_skill', 'diag_physical_balance', 'diag_balance_factor')) {
        if (-not $argumentBlock.Contains($requiredArgument)) { throw "Existing Hold trace argument block is incomplete: missing $requiredArgument. No source was written." }
    }
} else {
    $argumentAnchorCount = [regex]::Matches($shot, [regex]::Escape($oldArgumentBlock)).Count
    if ($argumentAnchorCount -ne 1) {
        throw "Hold trace argument block is neither complete nor safely patchable (legacy anchor count $argumentAnchorCount). No source was written."
    }
    $shot = $shot.Replace($oldArgumentBlock, $newArgumentBlock)
}

$argumentStart = $shot.IndexOf('diag_target_size, diag_angle_term, self.sight_angle_clarity,')
if ($argumentStart -lt 0) { throw "Hold trace argument validation failed: geometry argument block was not inserted." }
$argumentEnd = $shot.IndexOf('diag_first_time, diag_first_time_factor,', $argumentStart)
if ($argumentEnd -lt 0) { throw "Hold trace argument validation failed: Poise argument block was not inserted." }
$argumentBlock = $shot.Substring($argumentStart, $argumentEnd - $argumentStart + 'diag_first_time, diag_first_time_factor,'.Length)
foreach ($requiredArgument in @('diag_visible_opening_rad', 'diag_goal_distance', 'diag_goal_lateral_offset', 'diag_sprinting', 'diag_body_control', 'diag_stretched', 'diag_stretch_factor', 'diag_poise_reconstructed', 'diag_poise_delta', 'diag_strength_norm', 'diag_agility_norm', 'diag_first_touch_skill', 'diag_composure_skill', 'diag_physical_balance', 'diag_balance_factor')) {
    if (-not $argumentBlock.Contains($requiredArgument)) { throw "Hold trace argument block is missing $requiredArgument; source was not written." }
}

[System.IO.File]::WriteAllText($shotPath, $shot, [System.Text.UTF8Encoding]::new($false))
Write-Host "[ShotHoldFactorDiagnostics] Exact Appetite/Threshold + Poise/goal-geometry factors added to linked Hold trace. Gameplay decision logic unchanged."

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$playerPath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/player.rs"
if (-not (Test-Path $playerPath)) {
    throw "Open Football player source not found: $playerPath. Run git submodule update --init --recursive."
}

$crlf = [string]([char]13) + [char]10
$lf = [string][char]10
$source = [System.IO.File]::ReadAllText($playerPath).Replace($crlf, $lf)

function Replace-Once([string]$Text, [string]$Old, [string]$New, [string]$Marker, [string]$Label) {
    $Text = $Text.Replace($crlf, $lf)
    $Old = $Old.Replace($crlf, $lf)
    $New = $New.Replace($crlf, $lf)
    if ($Text.Contains($Marker)) { return $Text }
    $count = [regex]::Matches($Text, [regex]::Escape($Old)).Count
    if ($count -ne 1) {
        throw "$Label patch anchor count was $count; expected exactly 1. Open Football source revision may have changed."
    }
    return $Text.Replace($Old, $New)
}

$source = Replace-Once $source 'use std::env::var;
use std::sync::OnceLock;' 'use std::env::var;
use std::sync::OnceLock;
#[cfg(feature = "match-logs")]
use std::sync::atomic::{AtomicU64, Ordering};
#[cfg(feature = "match-logs")]
static GOAL_SIGHT_DIAG_SEQUENCE: AtomicU64 = AtomicU64::new(0);' 'static GOAL_SIGHT_DIAG_SEQUENCE' "Add sampled GoalSight diagnostic counter"

$source = Replace-Once $source @'
        let mut corridor_blockage: f32 = 0.0;
        // …and, off the same walk, how much of the RUN is still covered.
'@ @'
        let mut corridor_blockage: f32 = 0.0;
        #[cfg(feature = "match-logs")]
        let mut corridor_candidates: u32 = 0;
        #[cfg(feature = "match-logs")]
        let mut corridor_inside: u32 = 0;
        #[cfg(feature = "match-logs")]
        let mut corridor_perp_sum: f32 = 0.0;
        #[cfg(feature = "match-logs")]
        let mut corridor_nearest_perp: f32 = f32::MAX;
        #[cfg(feature = "match-logs")]
        let mut corridor_nearest_projection: f32 = 0.0;
        #[cfg(feature = "match-logs")]
        let mut corridor_nearest_id: u32 = 0;
        #[cfg(feature = "match-logs")]
        let mut corridor_strongest_block: f32 = 0.0;
        #[cfg(feature = "match-logs")]
        let mut corridor_strongest_id: u32 = 0;
        // …and, off the same walk, how much of the RUN is still covered.
'@ 'let mut corridor_candidates: u32 = 0;' "Track shot-corridor defender census"

$source = Replace-Once $source @'
            if projection < 3.0 || projection > check_distance {
                continue;
            }
            let opp_skills = self.skills(opp.id);
'@ @'
            if projection < 3.0 || projection > check_distance {
                continue;
            }
            #[cfg(feature = "match-logs")]
            {
                corridor_candidates += 1;
                corridor_perp_sum += perp_distance;
                if perp_distance < corridor_nearest_perp {
                    corridor_nearest_perp = perp_distance;
                    corridor_nearest_projection = projection;
                    corridor_nearest_id = opp.id;
                }
            }
            let opp_skills = self.skills(opp.id);
'@ 'corridor_nearest_id = opp.id;' "Measure defenders inside the existing shot-line search range"

$source = Replace-Once $source @'
            if perp_distance > corridor_half {
                continue;
            }
            // Linear falloff with perpendicular distance.
'@ @'
            if perp_distance > corridor_half {
                continue;
            }
            #[cfg(feature = "match-logs")]
            {
                corridor_inside += 1;
            }
            // Linear falloff with perpendicular distance.
'@ 'corridor_inside += 1;' "Count defenders inside the existing effective corridor"

$source = Replace-Once $source @'
            let block = perp_factor * (0.50 + 0.50 * prox_factor) * (0.50 + 0.50 * def_quality);
            // Compound: each defender's block reduces remaining clarity.
'@ @'
            let block = perp_factor * (0.50 + 0.50 * prox_factor) * (0.50 + 0.50 * def_quality);
            #[cfg(feature = "match-logs")]
            if block > corridor_strongest_block {
                corridor_strongest_block = block;
                corridor_strongest_id = opp.id;
            }
            // Compound: each defender's block reduces remaining clarity.
'@ 'corridor_strongest_block = block;' "Identify the strongest individual corridor obstruction"

$source = Replace-Once $source @'
        let corridor_clarity = (1.0 - corridor_blockage).clamp(0.0, 1.0);

        // GK position is intentionally NOT used as a clarity multiplier.
'@ @'
        let corridor_clarity = (1.0 - corridor_blockage).clamp(0.0, 1.0);

        // Sample only: this reads the values already computed by Open Football.
        // It does not alter the GoalSight result or any shooting decision.
        #[cfg(feature = "match-logs")]
        {
            let sequence = GOAL_SIGHT_DIAG_SEQUENCE.fetch_add(1, Ordering::Relaxed);
            if sequence % 128 == 0 {
                let mean_perp = if corridor_candidates > 0 {
                    corridor_perp_sum / corridor_candidates as f32
                } else {
                    0.0
                };
                println!(
                    "[FC_Sim][GoalSightCorridorDiag] t_ms={} sample={} player_id={} distance={:.1} lateral={:.1} angle_clarity={:.3} angle_quality={:.3} pressure_clarity={:.3} corridor_clarity={:.3} lane={:.3} cover={:.3} candidates={} inside={} mean_perp={:.1} nearest_perp={:.1} nearest_projection={:.1} nearest_defender_id={} strongest_block={:.3} strongest_defender_id={}",
                    self.ctx.context.total_match_time,
                    sequence,
                    self.ctx.player.id,
                    distance_to_goal,
                    lateral_offset,
                    angle_clarity,
                    angle_quality,
                    pressure_clarity,
                    corridor_clarity,
                    (pressure_clarity * corridor_clarity).clamp(0.0, 1.0),
                    cover.clamp(0.0, 1.0),
                    corridor_candidates,
                    corridor_inside,
                    mean_perp,
                    if corridor_candidates > 0 { corridor_nearest_perp } else { -1.0 },
                    corridor_nearest_projection,
                    corridor_nearest_id,
                    corridor_strongest_block,
                    corridor_strongest_id,
                );
            }
        }

        // GK position is intentionally NOT used as a clarity multiplier.
'@ '[FC_Sim][GoalSightCorridorDiag]' "Emit sampled GoalSight corridor measurements"

[System.IO.File]::WriteAllText($playerPath, $source, [System.Text.UTF8Encoding]::new($false))
Write-Host "[GoalSightDiagnostics] Sampled corridor census applied (1 in 128 GoalSight calls)."

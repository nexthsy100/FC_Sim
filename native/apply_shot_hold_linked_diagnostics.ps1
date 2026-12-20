$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$playerPath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/player.rs"
$shotPath = Join-Path $repoRoot "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs"
if (-not (Test-Path $playerPath)) { throw "Open Football player source missing: $playerPath" }
if (-not (Test-Path $shotPath)) { throw "Open Football shot decision source missing: $shotPath" }

$crlf = [string]([char]13) + [char]10
$lf = [string][char]10
function Replace-Once([string]$Text, [string]$Old, [string]$New, [string]$Marker, [string]$Label) {
    $Text = $Text.Replace($crlf, $lf)
    $Old = $Old.Replace($crlf, $lf)
    $New = $New.Replace($crlf, $lf)
    if ($Text.Contains($Marker)) { return $Text }
    $count = [regex]::Matches($Text, [regex]::Escape($Old)).Count
    if ($count -ne 1) { throw "$Label anchor count was $count; expected exactly 1. Check the pinned Open Football source." }
    return $Text.Replace($Old, $New)
}

$player = [System.IO.File]::ReadAllText($playerPath).Replace($crlf, $lf)

$player = Replace-Once $player @'
    pub cover: f32,
}
'@ @'
    pub cover: f32,
    // Diagnostic-only census captured from this exact GoalSight computation.
    #[cfg(feature = "match-logs")]
    pub corridor_candidates: u32,
    #[cfg(feature = "match-logs")]
    pub corridor_inside: u32,
    #[cfg(feature = "match-logs")]
    pub corridor_mean_perp: f32,
    #[cfg(feature = "match-logs")]
    pub corridor_nearest_perp: f32,
    #[cfg(feature = "match-logs")]
    pub corridor_nearest_projection: f32,
    #[cfg(feature = "match-logs")]
    pub corridor_nearest_id: u32,
    #[cfg(feature = "match-logs")]
    pub corridor_strongest_block: f32,
    #[cfg(feature = "match-logs")]
    pub corridor_strongest_id: u32,
}
'@ 'pub corridor_candidates: u32,' "Add exact GoalSight diagnostic payload"

$player = Replace-Once $player @'
            corridor_clarity: 0.0,
            cover: 1.0,
'@ @'
            corridor_clarity: 0.0,
            cover: 1.0,
            #[cfg(feature = "match-logs")]
            corridor_candidates: 0,
            #[cfg(feature = "match-logs")]
            corridor_inside: 0,
            #[cfg(feature = "match-logs")]
            corridor_mean_perp: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_perp: -1.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_projection: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_id: 0,
            #[cfg(feature = "match-logs")]
            corridor_strongest_block: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_strongest_id: 0,
'@ 'cover: 1.0,
            #[cfg(feature = "match-logs")]
            corridor_candidates: 0,' "Initialize diagnostics for blind sight"

$player = Replace-Once $player @'
            corridor_clarity: 1.0,
            cover: 0.0,
'@ @'
            corridor_clarity: 1.0,
            cover: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_candidates: 0,
            #[cfg(feature = "match-logs")]
            corridor_inside: 0,
            #[cfg(feature = "match-logs")]
            corridor_mean_perp: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_perp: -1.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_projection: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_id: 0,
            #[cfg(feature = "match-logs")]
            corridor_strongest_block: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_strongest_id: 0,
'@ 'cover: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_candidates: 0,' "Initialize diagnostics for wide-open sight"

$player = Replace-Once $player @'
            corridor_clarity,
            cover: cover.clamp(0.0, 1.0),
'@ @'
            corridor_clarity,
            cover: cover.clamp(0.0, 1.0),
            #[cfg(feature = "match-logs")]
            corridor_candidates,
            #[cfg(feature = "match-logs")]
            corridor_inside,
            #[cfg(feature = "match-logs")]
            corridor_mean_perp: if corridor_candidates > 0 {
                corridor_perp_sum / corridor_candidates as f32
            } else { 0.0 },
            #[cfg(feature = "match-logs")]
            corridor_nearest_perp: if corridor_candidates > 0 { corridor_nearest_perp } else { -1.0 },
            #[cfg(feature = "match-logs")]
            corridor_nearest_projection,
            #[cfg(feature = "match-logs")]
            corridor_nearest_id,
            #[cfg(feature = "match-logs")]
            corridor_strongest_block,
            #[cfg(feature = "match-logs")]
            corridor_strongest_id,
'@ 'corridor_mean_perp: if corridor_candidates > 0' "Return exact corridor census with GoalSight"

# Repair duplicate initializer blocks left by earlier reruns of this diagnostic patch.
# Earlier versions could leave one duplicate block after blind_reason, so adjacency
# checks alone were insufficient. Remove only that exact diagnostic-only block.
$diagInitBlock = @'
            #[cfg(feature = "match-logs")]
            corridor_candidates: 0,
            #[cfg(feature = "match-logs")]
            corridor_inside: 0,
            #[cfg(feature = "match-logs")]
            corridor_mean_perp: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_perp: -1.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_projection: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_nearest_id: 0,
            #[cfg(feature = "match-logs")]
            corridor_strongest_block: 0.0,
            #[cfg(feature = "match-logs")]
            corridor_strongest_id: 0,
'@
$diagInitBlock = $diagInitBlock.Replace($crlf, $lf).TrimEnd()
foreach ($blindReason in @('            blind_reason: _reason,', '            blind_reason: 0,')) {
    $duplicateAfterReason = $blindReason + $lf + $diagInitBlock
    if ($player.Contains($duplicateAfterReason)) {
        $player = $player.Replace($duplicateAfterReason, $blindReason)
    }
}
while ($player.Contains($diagInitBlock + $lf + $diagInitBlock)) {
    $player = $player.Replace($diagInitBlock + $lf + $diagInitBlock, $diagInitBlock)
}
while ($player.Contains($diagInitBlock + $diagInitBlock)) {
    $player = $player.Replace($diagInitBlock + $diagInitBlock, $diagInitBlock)
}

[System.IO.File]::WriteAllText($playerPath, $player, [System.Text.UTF8Encoding]::new($false))

$shot = [System.IO.File]::ReadAllText($shotPath).Replace($crlf, $lf)
$shot = Replace-Once $shot @'
    sight_cover: f32,
    striking_range: f32,
'@ @'
    sight_cover: f32,
    #[cfg(feature = "match-logs")]
    sight_corridor_candidates: u32,
    #[cfg(feature = "match-logs")]
    sight_corridor_inside: u32,
    #[cfg(feature = "match-logs")]
    sight_corridor_mean_perp: f32,
    #[cfg(feature = "match-logs")]
    sight_corridor_nearest_perp: f32,
    #[cfg(feature = "match-logs")]
    sight_corridor_nearest_projection: f32,
    #[cfg(feature = "match-logs")]
    sight_corridor_nearest_id: u32,
    #[cfg(feature = "match-logs")]
    sight_corridor_strongest_block: f32,
    #[cfg(feature = "match-logs")]
    sight_corridor_strongest_id: u32,
    striking_range: f32,
'@ 'sight_corridor_candidates: u32,' "Carry GoalSight census into the shot decision"

$shot = Replace-Once $shot @'
            sight_cover: sight.cover,
            striking_range,
'@ @'
            sight_cover: sight.cover,
            #[cfg(feature = "match-logs")]
            sight_corridor_candidates: sight.corridor_candidates,
            #[cfg(feature = "match-logs")]
            sight_corridor_inside: sight.corridor_inside,
            #[cfg(feature = "match-logs")]
            sight_corridor_mean_perp: sight.corridor_mean_perp,
            #[cfg(feature = "match-logs")]
            sight_corridor_nearest_perp: sight.corridor_nearest_perp,
            #[cfg(feature = "match-logs")]
            sight_corridor_nearest_projection: sight.corridor_nearest_projection,
            #[cfg(feature = "match-logs")]
            sight_corridor_nearest_id: sight.corridor_nearest_id,
            #[cfg(feature = "match-logs")]
            sight_corridor_strongest_block: sight.corridor_strongest_block,
            #[cfg(feature = "match-logs")]
            sight_corridor_strongest_id: sight.corridor_strongest_id,
            striking_range,
'@ 'sight_corridor_candidates: sight.corridor_candidates,' "Copy GoalSight census into ForwardShot"

$shot = Replace-Once $shot @'
                    "t_ms={} player_id={} possession_start_tick={} ownership_duration={} reason=appetite_below_threshold_no_pass tag={} distance={:.1} comfortable={:.1} reach={:.3} appetite={:.4} urge={:.4} selection={:.3} discernment={:.3} boldness={:.3} situational={:.3} desire={:.3} shots_so_far={} shot_history_factor={:.3} spread={:.3} range_ease={:.3} threshold={:.4} gap={:.4} xg={:.4} pressure={:.3} immediate_pressure={} angle_quality={:.3} angle_clarity={:.3} lane={:.3} corridor={:.3} pressure_clarity={:.3} cover={:.3} poise={:.3} better_placed={} outlet_id={} outlet_goal_distance={:.1} outlet_goal_margin={:.1} outlet_ratio_ok={} outlet_margin_ok={} outlet_unmarked={} releasable={} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
'@ @'
                    "t_ms={} player_id={} possession_start_tick={} ownership_duration={} reason=appetite_below_threshold_no_pass tag={} role={:?} distance={:.1} comfortable={:.1} reach={:.3} appetite={:.4} urge={:.4} selection={:.3} discernment={:.3} boldness={:.3} situational={:.3} desire={:.3} shots_so_far={} shot_history_factor={:.3} spread={:.3} range_ease={:.3} threshold={:.4} gap={:.4} xg={:.4} pressure={:.3} immediate_pressure={} angle_quality={:.3} angle_clarity={:.3} lane={:.3} corridor={:.3} pressure_clarity={:.3} cover={:.3} poise={:.3} corridor_candidates={} corridor_inside={} corridor_mean_perp={:.1} corridor_nearest_perp={:.1} corridor_nearest_projection={:.1} corridor_nearest_id={} corridor_strongest_block={:.3} corridor_strongest_id={} better_placed={} outlet_id={} outlet_goal_distance={:.1} outlet_goal_margin={:.1} outlet_ratio_ok={} outlet_margin_ok={} outlet_unmarked={} releasable={} player=({:.1},{:.1},{:.1}) ball=({:.1},{:.1},{:.1})",
'@ 'corridor_candidates={} corridor_inside={}' "Link Hold trace to the exact GoalSight defender census"

$shot = Replace-Once $shot @'
                    self.ctx.tick_context.ball.ownership_duration, self.tag,
                    self.distance, self.comfortable, self.reach, appetite.value,
'@ @'
                    self.ctx.tick_context.ball.ownership_duration, self.tag,
                    self.ctx.player.tactical_position.current_position,
                    self.distance, self.comfortable, self.reach, appetite.value,
'@ 'self.ctx.player.tactical_position.current_position,' "Add player tactical role to Hold trace"

$shot = Replace-Once $shot @'
                    self.sight_pressure_clarity, self.sight_cover, self.poise,
                    bar.better_placed, outlet_id, outlet_goal_distance, outlet_goal_margin,
'@ @'
                    self.sight_pressure_clarity, self.sight_cover, self.poise,
                    self.sight_corridor_candidates, self.sight_corridor_inside,
                    self.sight_corridor_mean_perp, self.sight_corridor_nearest_perp,
                    self.sight_corridor_nearest_projection, self.sight_corridor_nearest_id,
                    self.sight_corridor_strongest_block, self.sight_corridor_strongest_id,
                    bar.better_placed, outlet_id, outlet_goal_distance, outlet_goal_margin,
'@ 'self.sight_corridor_strongest_block,' "Add exact GoalSight values to Hold trace arguments"

[System.IO.File]::WriteAllText($shotPath, $shot, [System.Text.UTF8Encoding]::new($false))
Write-Host "[ShotHoldLinkedDiagnostics] Hold trace now carries same-call GoalSight defender data. Gameplay logic unchanged."

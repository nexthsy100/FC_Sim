$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$seedFiles = @("shot_hold_components_seed01.txt","shot_hold_components_seed02.txt","shot_hold_components_seed03.txt")
function Get-Field([string]$Line,[string]$Name) {
    $m=[regex]::Match($Line,"(?:^|\s)$([regex]::Escape($Name))=(-?(?:\d+(?:\.\d*)?|\.\d+))(?=\s|$)")
    if(-not $m.Success){throw "Missing numeric field '$Name' in HoldTrace."}
    return [double]::Parse($m.Groups[1].Value,$culture)
}
function Mean($Items,[string]$Field) {
    if($Items.Count -eq 0){return 0.0}
    $sum=0.0
    foreach($item in $Items){$sum += [double]$item.$Field}
    return $sum / $Items.Count
}
function F([double]$Value){return $Value.ToString("0.000",$culture)}
$rows=New-Object System.Collections.Generic.List[object]
$skippedNoGoalDistance=0
foreach($file in $seedFiles){
    $path=Join-Path $logRoot $file
    if(-not(Test-Path -LiteralPath $path)){throw "Missing diagnostic log: $path"}
    $raw=[IO.File]::ReadAllText($path)
    if($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$'){throw "$file did not finish successfully."}
    $matches=[regex]::Matches($raw,'(?m)^\[FC_Sim\]\[ForwardShotHoldTrace\].*$')
    if($matches.Count -eq 0){throw "$file has no ForwardShotHoldTrace records."}
    foreach($match in $matches){
        $line=$match.Value
        # The same trace tag also emits reason=beyond_range records without goal_distance.
        # Keep the appetite-vs-threshold Hold population and count excluded records.
        if($line -notmatch 'goal_distance=-?(?:\d+(?:\.\d*)?|\.\d+)(?:\s|$)'){
            $skippedNoGoalDistance++
            continue
        }
        $rows.Add([pscustomobject]@{
            seed=$file
            # Match the engine decision input: ForwardShot::distance uses ball-to-opponent-goal distance.
            distance=Get-Field $line "distance"
            player_goal_distance=Get-Field $line "goal_distance"
            distance_reference_delta=(Get-Field $line "goal_distance")-(Get-Field $line "distance")
            gap=Get-Field $line "gap"
            appetite=Get-Field $line "appetite"
            threshold=Get-Field $line "threshold"
            urge=Get-Field $line "urge"
            range_ease=Get-Field $line "range_ease"
            spread=Get-Field $line "spread"
            corridor=Get-Field $line "corridor"
            pressure_clarity=Get-Field $line "pressure_clarity"
            corridor_inside=Get-Field $line "corridor_inside"
            strongest_block=Get-Field $line "corridor_strongest_block"
            nearest_perp=Get-Field $line "corridor_nearest_perp"
            nearest_projection=Get-Field $line "corridor_nearest_projection"
            candidates=Get-Field $line "corridor_candidates"
        })
    }
}
$groups=@(
    @{Name="DIST_000_062";Filter={ $args[0].distance -lt 62 }},
    @{Name="DIST_062_110";Filter={ $args[0].distance -ge 62 -and $args[0].distance -lt 110 }},
    @{Name="DIST_110_176";Filter={ $args[0].distance -ge 110 -and $args[0].distance -lt 176 }},
    @{Name="DIST_176_PLUS";Filter={ $args[0].distance -ge 176 }},
    @{Name="DIST_176_184";Filter={ $args[0].distance -ge 176 -and $args[0].distance -le 184 }},
    @{Name="DIST_184_PLUS";Filter={ $args[0].distance -gt 184 }},
    @{Name="CORRIDOR_LT_040";Filter={ $args[0].corridor -lt 0.4 }},
    @{Name="CORRIDOR_040_070";Filter={ $args[0].corridor -ge 0.4 -and $args[0].corridor -lt 0.7 }},
    @{Name="CORRIDOR_GE_070";Filter={ $args[0].corridor -ge 0.7 }},
    @{Name="PRESSURE_CLARITY_LT_050";Filter={ $args[0].pressure_clarity -lt 0.5 }},
    @{Name="PRESSURE_CLARITY_GE_050";Filter={ $args[0].pressure_clarity -ge 0.5 }},
    @{Name="BOTH_LOW";Filter={ $args[0].corridor -lt 0.5 -and $args[0].pressure_clarity -lt 0.5 }},
    @{Name="CORRIDOR_LOW_PRESSURE_CLEAR";Filter={ $args[0].corridor -lt 0.5 -and $args[0].pressure_clarity -ge 0.5 }},
    @{Name="CORRIDOR_CLEAR_PRESSURE_LOW";Filter={ $args[0].corridor -ge 0.5 -and $args[0].pressure_clarity -lt 0.5 }}
)
$report=New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim HoldTrace Corridor / Pressure / Distance Cross Analysis")
$report.Add("Read-only descriptive analysis of existing HoldTrace records; not a causal estimate.")
$report.Add("Low-factor cuts are descriptive only, not engine decision thresholds.")
$report.Add(("TOTAL_HOLD_TRACE_ROWS={0}" -f $rows.Count))
$distanceGroupTotal=0
foreach($group in $groups[0..3]){ foreach($row in $rows){ if([bool](& $group.Filter $row)){$distanceGroupTotal++} } }
$distancePartition=if($distanceGroupTotal -eq $rows.Count){"PASS"}else{"FAIL"}
$report.Add(("DISTANCE_GROUP_TOTAL={0}" -f $distanceGroupTotal))
$report.Add(("DISTANCE_GROUP_PARTITION_CHECK={0}" -f $distancePartition))
$report.Add("DISTANCE_REFERENCE=distance is ball-to-opponent-goal (engine decision input); player_goal_distance is player-position diagnostic.")
$report.Add("BOUNDARY_CHECK=184u: BOX_RELIEF applies at distance <=184; above 184 only speculative_ease remains.")
$report.Add(("SKIPPED_TRACE_ROWS_WITHOUT_GOAL_DISTANCE={0}" -f $skippedNoGoalDistance))
$report.Add("group,n,mean_gap,mean_appetite,mean_threshold,mean_corridor,mean_pressure_clarity,mean_inside,mean_strongest_block,mean_nearest_perp,mean_nearest_projection,mean_candidates,mean_player_goal_distance,mean_player_ball_distance_delta,mean_urge,mean_range_ease,mean_spread")
foreach($group in $groups){
    $items=New-Object System.Collections.Generic.List[object]
    foreach($row in $rows){ if([bool](& $group.Filter $row)){ $items.Add($row) } }
    $n=$items.Count
    $values=@($group.Name,$n,(F (Mean $items "gap")),(F (Mean $items "appetite")),(F (Mean $items "threshold")),(F (Mean $items "corridor")),(F (Mean $items "pressure_clarity")),(F (Mean $items "corridor_inside")),(F (Mean $items "strongest_block")),(F (Mean $items "nearest_perp")),(F (Mean $items "nearest_projection")),(F (Mean $items "candidates")),(F (Mean $items "player_goal_distance")),(F (Mean $items "distance_reference_delta")),(F (Mean $items "urge")),(F (Mean $items "range_ease")),(F (Mean $items "spread")))
    $report.Add(($values -join ","))
}
$report.Add("")
$report.Add("INTERPRETATION=Distance bands now use the exact ball-to-goal distance consumed by the engine; player-to-goal distance is retained only as a comparison.")
$report.Add("CAUSALITY=Descriptive group differences only; do not infer that a single factor caused a Hold.")
$report.Add("NEXT_CHECK=Compare shot-distance bands against threshold and corridor geometry before any gameplay change.")
$outPath=Join-Path $logRoot "shot_hold_corridor_pressure_distance_analysis.txt"
[IO.File]::WriteAllLines($outPath,$report,(New-Object Text.UTF8Encoding($false)))
$report | ForEach-Object {Write-Host $_}
Write-Host ""
Write-Host "Analysis report: $outPath"

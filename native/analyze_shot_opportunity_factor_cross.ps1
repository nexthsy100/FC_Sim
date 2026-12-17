$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$seedFiles = @(
    "shot_hold_components_seed01.txt",
    "shot_hold_components_seed02.txt",
    "shot_hold_components_seed03.txt"
)
$bands = @(
    @{ name = "under_48"; min = 0.0; max = 48.0 },
    @{ name = "48_88"; min = 48.0; max = 88.0 },
    @{ name = "88_132"; min = 88.0; max = 132.0 },
    @{ name = "132_176"; min = 132.0; max = 176.0 },
    @{ name = "176_240"; min = 176.0; max = 240.0 },
    @{ name = "240_plus"; min = 240.0; max = [double]::PositiveInfinity }
)
$componentFields = @("urge_target_size", "urge_angle_quality", "urge_corridor", "urge_reach", "urge_poise", "urge_clear_run", "urge_pressure")
$rows = New-Object System.Collections.Generic.List[object]
$report = New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim Shot Opportunity Factor Cross Analysis")
$report.Add("Read-only analysis of sampled ForwardShotOpportunityTrace records.")
$report.Add("These are opportunity-level aggregates, not individual ticks or causal estimates.")
$report.Add("")

foreach ($file in $seedFiles) {
    $path = Join-Path $logRoot $file
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing diagnostic log: $path" }
    $raw = [System.IO.File]::ReadAllText($path)
    if ($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$') {
        throw "$file did not finish successfully."
    }
    $matches = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotOpportunityTrace\].*$')
    if ($matches.Count -eq 0) { throw "$file has no ForwardShotOpportunityTrace records." }
    $fileRows = 0
    foreach ($match in $matches) {
        $values = @{}
        foreach ($item in [regex]::Matches($match.Value, '([a-z_]+)=(-?(?:\d+(?:\.\d*)?|\.\d+))')) {
            $values[$item.Groups[1].Value] = [double]::Parse($item.Groups[2].Value, $culture)
        }
        $required = @("distance", "max_gap", "max_appetite", "min_threshold") + $componentFields
        foreach ($field in $required) {
            if (-not $values.ContainsKey($field)) { throw "$file opportunity trace missing $field." }
        }
        $player = [regex]::Match($match.Value, '\bplayer_id=(\d+)')
        if (-not $player.Success) { throw "$file opportunity trace missing player_id." }
        $row = [ordered]@{
            seed = $file
            player_id = $player.Groups[1].Value
            distance = $values["distance"]
            gap = $values["max_gap"]
            appetite = $values["max_appetite"]
            threshold = $values["min_threshold"]
        }
        foreach ($field in $componentFields) { $row[$field] = $values[$field] }
        $rows.Add([pscustomobject]$row)
        $fileRows++
    }
    $report.Add(("{0}: opportunity_traces={1}" -f $file, $fileRows))
}

function Get-Mean([object[]]$Items, [string]$Field) {
    if ($Items.Count -eq 0) { return 0.0 }
    $sum = 0.0
    foreach ($item in $Items) { $sum += [double]$item.$Field }
    return $sum / $Items.Count
}
function Get-Correlation([object[]]$Items, [string]$FieldX, [string]$FieldY) {
    if ($Items.Count -lt 2) { return 0.0 }
    $mx = Get-Mean $Items $FieldX
    $my = Get-Mean $Items $FieldY
    $cov = 0.0
    $vx = 0.0
    $vy = 0.0
    foreach ($item in $Items) {
        $dx = [double]$item.$FieldX - $mx
        $dy = [double]$item.$FieldY - $my
        $cov += $dx * $dy
        $vx += $dx * $dx
        $vy += $dy * $dy
    }
    if ($vx -le 0 -or $vy -le 0) { return 0.0 }
    return $cov / [math]::Sqrt($vx * $vy)
}
function F([double]$Value, [string]$Format = "0.0000") {
    return $Value.ToString($Format, $culture)
}

$report.Add("")
$report.Add(("TOTAL_OPPORTUNITY_TRACES={0}" -f $rows.Count))
$report.Add("")
$report.Add("DISTANCE_FACTOR_CROSS_SUMMARY")
$report.Add("band,n,mean_gap,mean_appetite,mean_threshold,target_size,corridor,poise,angle_quality,reach,near_miss_0_to_minus_005,deep_gap_below_minus_015,target_lt_070,corridor_lt_070,poise_lt_070,target_and_corridor_lt_070")
foreach ($band in $bands) {
    $items = @($rows | Where-Object { $_.distance -ge $band.min -and $_.distance -lt $band.max })
    if ($items.Count -eq 0) { continue }
    $near = @($items | Where-Object { $_.gap -le 0 -and $_.gap -ge -0.05 }).Count
    $deep = @($items | Where-Object { $_.gap -lt -0.15 }).Count
    $targetLow = @($items | Where-Object { $_.urge_target_size -lt 0.70 }).Count
    $corridorLow = @($items | Where-Object { $_.urge_corridor -lt 0.70 }).Count
    $poiseLow = @($items | Where-Object { $_.urge_poise -lt 0.70 }).Count
    $bothLow = @($items | Where-Object { $_.urge_target_size -lt 0.70 -and $_.urge_corridor -lt 0.70 }).Count
    $parts = @(
        $band.name, [string]$items.Count, (F (Get-Mean $items "gap")),
        (F (Get-Mean $items "appetite")), (F (Get-Mean $items "threshold")),
        (F (Get-Mean $items "urge_target_size")), (F (Get-Mean $items "urge_corridor")),
        (F (Get-Mean $items "urge_poise")), (F (Get-Mean $items "urge_angle_quality")),
        (F (Get-Mean $items "urge_reach")), [string]$near, [string]$deep,
        [string]$targetLow, [string]$corridorLow, [string]$poiseLow, [string]$bothLow
    )
    $report.Add(($parts -join ","))
}

$report.Add("")
$report.Add("FACTOR_GAP_CORRELATION")
$report.Add("factor,n,pearson_r_with_max_gap,mean_factor")
$allRows = $rows.ToArray()
foreach ($field in $componentFields) {
    $correlation = Get-Correlation -Items $allRows -FieldX $field -FieldY "gap"
    $factorMean = Get-Mean -Items $allRows -Field $field
    $report.Add(("{0},{1},{2},{3}" -f $field, $allRows.Count,
        (F $correlation), (F $factorMean)))
}
$report.Add("")
$report.Add("INTERPRETATION_GUIDE")
$report.Add("max_gap is max_appetite minus min_threshold; values closer to zero are closer to a shot decision.")
$report.Add("Negative correlation means higher factor values tend to accompany a less-negative (better) gap in this sampled data.")
$report.Add("Low-factor counts use 0.70 as a descriptive cut, not an engine decision threshold.")
$report.Add("Near-miss and deep-gap counts describe opportunity aggregates, not extra shots or conversion estimates.")
$report.Add("No gameplay logic, player attributes, or shot thresholds were changed.")
$report.Add("ANALYSIS=PASS")

$outPath = Join-Path $logRoot "shot_opportunity_factor_cross_analysis.txt"
[System.IO.File]::WriteAllLines($outPath, $report, (New-Object System.Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Opportunity factor cross-analysis report: $outPath"

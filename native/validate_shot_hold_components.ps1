$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$seedFiles = @(
    "shot_hold_components_seed01.txt",
    "shot_hold_components_seed02.txt",
    "shot_hold_components_seed03.txt"
)
$expectedFactors = 31
$expectedBands = 6
$expectedFactorRows = $expectedFactors * $expectedBands
$runRows = New-Object System.Collections.Generic.List[object]
$factorTotals = @{}

foreach ($file in $seedFiles) {
    $path = Join-Path $logRoot $file
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing diagnostic log: $path" }
    $raw = [System.IO.File]::ReadAllText($path)

    if ($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$') {
        throw "$file did not finish successfully. Check its .stderr.txt file."
    }

    $decision = [regex]::Match($raw, '(?m)^\[FC_Sim\]\[ForwardShotDecisionDiag\] calls=(\d+) hardgate=(\d+) beyond_range=(\d+) no_clear_lane_or_angle=(\d+) reached_appetite_roll=(\d+) roll_approved=(\d+) pass_deferral=(\d+) hold_after_roll=(\d+) mean_xg=([0-9.]+) mean_willingness=([0-9.]+)')
    if (-not $decision.Success) { throw "$file is missing ForwardShotDecisionDiag." }

    $hold = [regex]::Match($raw, '(?m)^\[FC_Sim\]\[ForwardShotHoldSummary\] final_hold=(\d+) team_gate=(\d+) player_gate=(\d+) beyond_range=(\d+) no_lane=(\d+) no_angle=(\d+) sampled_trace=(\d+)')
    if (-not $hold.Success) { throw "$file is missing ForwardShotHoldSummary." }

    $match = [regex]::Match($raw, '(?m)^\[FC_Sim\]\[StandaloneMatchSummary\].*$')
    if (-not $match.Success) { throw "$file is missing StandaloneMatchSummary." }

    $factorMatches = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotFactor\] factor=([a-z_]+) band=([a-z0-9_]+) samples=(\d+) mean=([0-9.]+)\s*$')
    if ($factorMatches.Count -ne $expectedFactorRows) {
        throw "$file has $($factorMatches.Count) factor rows; expected $expectedFactorRows."
    }

    $traceCount = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotHoldTrace\] ').Count
    $reportedTrace = [int64]$hold.Groups[7].Value
    if ($traceCount -ne $reportedTrace) { throw "$file reports $reportedTrace Hold traces but contains $traceCount." }

    $opportunityTrace = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotOpportunityTrace\].* urge=[-0-9.]+ reach=[-0-9.]+ angle_quality=[-0-9.]+ angle_clarity=[-0-9.]+ lane=[-0-9.]+ corridor=[-0-9.]+ poise=[-0-9.]+ pressure=[-0-9.]+ boldness=[-0-9.]+ situational=[-0-9.]+ selection=[-0-9.]+ range_ease=[-0-9.]+ spread=[-0-9.]+ xg=[-0-9.]+ appetite_at_peak_gap=[-0-9.]+ threshold_at_peak_gap=[-0-9.]+ discernment=[-0-9.]+ desire=[-0-9.]+ shot_history=[-0-9.]+ without_urge=[-0-9.]+ without_boldness=[-0-9.]+ without_situational=[-0-9.]+ without_desire=[-0-9.]+ without_shot_history=[-0-9.]+ bar_shape=[-0-9.]+ bar_level=[-0-9.]+ bar_population=[-0-9.]+ bar_unfloored=[-0-9.]+ threshold_floor=[-0-9.]+ outcome=3\s*$')
    if ($opportunityTrace.Count -eq 0) { throw "$file is missing component-enriched Hold opportunity traces." }

    $opportunityMatches = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotOpportunityBand\] band=([a-z0-9_]+) opportunities=(\d+) shoot=(\d+) pass=(\d+) hold=(\d+) appetite_cleared=(\d+) mean_max_appetite=(-?[0-9.]+) mean_threshold=(-?[0-9.]+) mean_max_gap=(-?[0-9.]+) mean_samples=([0-9.]+)\s*$')
    if ($opportunityMatches.Count -ne $expectedBands) {
        throw "$file has $($opportunityMatches.Count) opportunity-band rows; expected $expectedBands."
    }

    $opportunityRows = New-Object System.Collections.Generic.List[string]
    $seenBands = @{}
    foreach ($m in $opportunityMatches) {
        $band = $m.Groups[1].Value
        if ($seenBands.ContainsKey($band)) { throw "$file has duplicate opportunity band $band." }
        $seenBands[$band] = $true

        $opportunities = [int64]$m.Groups[2].Value
        $shoot = [int64]$m.Groups[3].Value
        $pass = [int64]$m.Groups[4].Value
        $holdCount = [int64]$m.Groups[5].Value
        $cleared = [int64]$m.Groups[6].Value
        if (($shoot + $pass + $holdCount) -ne $opportunities) {
            throw "$file band $band outcome counts do not equal its unique opportunities."
        }
        if ($cleared -gt $opportunities) {
            throw "$file band $band has more cleared opportunities than total opportunities."
        }
        $opportunityRows.Add($m.Value)
    }

    foreach ($m in $factorMatches) {
        $factor = $m.Groups[1].Value
        $band = $m.Groups[2].Value
        $samples = [int64]$m.Groups[3].Value
        $mean = [double]::Parse($m.Groups[4].Value, $culture)
        $key = "$factor|$band"
        if (-not $factorTotals.ContainsKey($key)) {
            $factorTotals[$key] = @{ factor = $factor; band = $band; samples = [int64]0; weighted = [double]0.0 }
        }
        $factorTotals[$key].samples += $samples
        $factorTotals[$key].weighted += ($mean * $samples)
    }

    $runRows.Add([pscustomobject]@{
        Log = $file
        Calls = [int64]$decision.Groups[1].Value
        ReachedRoll = [int64]$decision.Groups[5].Value
        Approved = [int64]$decision.Groups[6].Value
        PassDeferral = [int64]$decision.Groups[7].Value
        HoldAfterRoll = [int64]$decision.Groups[8].Value
        MeanXg = $decision.Groups[9].Value
        MeanWillingness = $decision.Groups[10].Value
        FinalHold = [int64]$hold.Groups[1].Value
        SampledTrace = $traceCount
        OpportunityRows = @($opportunityRows)
        OpportunityTraceRows = @($opportunityTrace | ForEach-Object { $_.Value })
        Match = $match.Value
    })
}

$report = New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim Shot Hold Component Diagnostic Validation")
$report.Add("Gameplay shot probabilities and thresholds were not changed.")
$report.Add("")
$report.Add("PER-SEED RESULTS")
foreach ($row in $runRows) {
    $report.Add(("{0}: calls={1} reached_roll={2} approved={3} pass={4} hold={5} final_hold={6} trace={7} mean_xg={8} mean_willingness={9}" -f $row.Log, $row.Calls, $row.ReachedRoll, $row.Approved, $row.PassDeferral, $row.HoldAfterRoll, $row.FinalHold, $row.SampledTrace, $row.MeanXg, $row.MeanWillingness))
    $report.Add($row.Match)
}

$report.Add("")
$report.Add("UNIQUE POSSESSION OPPORTUNITIES BY FINAL DISTANCE BAND")
foreach ($row in $runRows) {
    $report.Add($row.Log)
    foreach ($opportunityRow in $row.OpportunityRows) { $report.Add($opportunityRow) }
    $report.Add("NEAR-THRESHOLD HOLD COMPONENT TRACES")
    foreach ($traceRow in ($row.OpportunityTraceRows | Select-Object -First 12)) { $report.Add($traceRow) }
}

$report.Add("")
$report.Add("WEIGHTED FACTOR MEANS ACROSS THREE SEEDS")
$report.Add("factor,band,samples,weighted_mean")
foreach ($key in ($factorTotals.Keys | Sort-Object)) {
    $v = $factorTotals[$key]
    $mean = if ($v.samples -gt 0) { $v.weighted / $v.samples } else { 0.0 }
    $report.Add(("{0},{1},{2},{3}" -f $v.factor, $v.band, $v.samples, $mean.ToString("0.000000", $culture)))
}

$report.Add("")
$report.Add("VALIDATION=PASS")
$outPath = Join-Path $logRoot "shot_hold_components_validation.txt"
[System.IO.File]::WriteAllLines($outPath, $report, (New-Object System.Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Validation report: $outPath"
)
    if ($opportunityTrace.Count -eq 0) { throw "$file is missing component-enriched Hold opportunity traces." }

    $opportunityMatches = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotOpportunityBand\] band=([a-z0-9_]+) opportunities=(\d+) shoot=(\d+) pass=(\d+) hold=(\d+) appetite_cleared=(\d+) mean_max_appetite=(-?[0-9.]+) mean_threshold=(-?[0-9.]+) mean_max_gap=(-?[0-9.]+) mean_samples=([0-9.]+)\s*$')
    if ($opportunityMatches.Count -ne $expectedBands) {
        throw "$file has $($opportunityMatches.Count) opportunity-band rows; expected $expectedBands."
    }

    $opportunityRows = New-Object System.Collections.Generic.List[string]
    $seenBands = @{}
    foreach ($m in $opportunityMatches) {
        $band = $m.Groups[1].Value
        if ($seenBands.ContainsKey($band)) { throw "$file has duplicate opportunity band $band." }
        $seenBands[$band] = $true

        $opportunities = [int64]$m.Groups[2].Value
        $shoot = [int64]$m.Groups[3].Value
        $pass = [int64]$m.Groups[4].Value
        $holdCount = [int64]$m.Groups[5].Value
        $cleared = [int64]$m.Groups[6].Value
        if (($shoot + $pass + $holdCount) -ne $opportunities) {
            throw "$file band $band outcome counts do not equal its unique opportunities."
        }
        if ($cleared -gt $opportunities) {
            throw "$file band $band has more cleared opportunities than total opportunities."
        }
        $opportunityRows.Add($m.Value)
    }

    foreach ($m in $factorMatches) {
        $factor = $m.Groups[1].Value
        $band = $m.Groups[2].Value
        $samples = [int64]$m.Groups[3].Value
        $mean = [double]::Parse($m.Groups[4].Value, $culture)
        $key = "$factor|$band"
        if (-not $factorTotals.ContainsKey($key)) {
            $factorTotals[$key] = @{ factor = $factor; band = $band; samples = [int64]0; weighted = [double]0.0 }
        }
        $factorTotals[$key].samples += $samples
        $factorTotals[$key].weighted += ($mean * $samples)
    }

    $runRows.Add([pscustomobject]@{
        Log = $file
        Calls = [int64]$decision.Groups[1].Value
        ReachedRoll = [int64]$decision.Groups[5].Value
        Approved = [int64]$decision.Groups[6].Value
        PassDeferral = [int64]$decision.Groups[7].Value
        HoldAfterRoll = [int64]$decision.Groups[8].Value
        MeanXg = $decision.Groups[9].Value
        MeanWillingness = $decision.Groups[10].Value
        FinalHold = [int64]$hold.Groups[1].Value
        SampledTrace = $traceCount
        OpportunityRows = @($opportunityRows)
        OpportunityTraceRows = @($opportunityTrace | ForEach-Object { $_.Value })
        Match = $match.Value
    })
}

$report = New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim Shot Hold Component Diagnostic Validation")
$report.Add("Gameplay shot probabilities and thresholds were not changed.")
$report.Add("")
$report.Add("PER-SEED RESULTS")
foreach ($row in $runRows) {
    $report.Add(("{0}: calls={1} reached_roll={2} approved={3} pass={4} hold={5} final_hold={6} trace={7} mean_xg={8} mean_willingness={9}" -f $row.Log, $row.Calls, $row.ReachedRoll, $row.Approved, $row.PassDeferral, $row.HoldAfterRoll, $row.FinalHold, $row.SampledTrace, $row.MeanXg, $row.MeanWillingness))
    $report.Add($row.Match)
}

$report.Add("")
$report.Add("UNIQUE POSSESSION OPPORTUNITIES BY FINAL DISTANCE BAND")
foreach ($row in $runRows) {
    $report.Add($row.Log)
    foreach ($opportunityRow in $row.OpportunityRows) { $report.Add($opportunityRow) }
    $report.Add("NEAR-THRESHOLD HOLD COMPONENT TRACES")
    foreach ($traceRow in ($row.OpportunityTraceRows | Select-Object -First 12)) { $report.Add($traceRow) }
}

$report.Add("")
$report.Add("WEIGHTED FACTOR MEANS ACROSS THREE SEEDS")
$report.Add("factor,band,samples,weighted_mean")
foreach ($key in ($factorTotals.Keys | Sort-Object)) {
    $v = $factorTotals[$key]
    $mean = if ($v.samples -gt 0) { $v.weighted / $v.samples } else { 0.0 }
    $report.Add(("{0},{1},{2},{3}" -f $v.factor, $v.band, $v.samples, $mean.ToString("0.000000", $culture)))
}

$report.Add("")
$report.Add("VALIDATION=PASS")
$outPath = Join-Path $logRoot "shot_hold_components_validation.txt"
[System.IO.File]::WriteAllLines($outPath, $report, (New-Object System.Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Validation report: $outPath"

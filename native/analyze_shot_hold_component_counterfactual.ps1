$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$seedFiles = @(
    "shot_hold_components_seed01.txt",
    "shot_hold_components_seed02.txt",
    "shot_hold_components_seed03.txt"
)
$components = @("urge_target_size", "urge_angle_quality", "urge_corridor", "urge_reach", "urge_poise", "urge_clear_run", "urge_pressure")
$bands = @(
    @{ name = "under_48"; min = 0.0; max = 48.0 },
    @{ name = "48_88"; min = 48.0; max = 88.0 },
    @{ name = "88_132"; min = 88.0; max = 132.0 },
    @{ name = "132_176"; min = 132.0; max = 176.0 },
    @{ name = "176_240"; min = 176.0; max = 240.0 },
    @{ name = "240_plus"; min = 240.0; max = [double]::PositiveInfinity }
)
$bandStats = @{}
foreach ($band in $bands) {
    $bandStats[$band.name] = @{}
    foreach ($component in $components) {
        $bandStats[$band.name][$component] = [ordered]@{ samples = [int64]0; factor_sum = [double]0; appetite_delta_sum = [double]0; newly_cleared = [int64]0 }
    }
}
$stats = @{}
foreach ($component in $components) {
    $stats[$component] = [ordered]@{
        samples = [int64]0
        factor_sum = [double]0
        appetite_delta_sum = [double]0
        baseline_cleared = [int64]0
        counterfactual_cleared = [int64]0
        newly_cleared = [int64]0
        no_longer_cleared = [int64]0
        delta_positive = [int64]0
        delta_negative = [int64]0
    }
}

$allTraceCount = 0
$clampedUrgeSkipped = 0
$report = New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim Shot Hold Component Counterfactual Analysis")
$report.Add("Read-only analysis. No gameplay code, shot probabilities, or thresholds are changed.")
$report.Add("Method: for each sampled Hold opportunity, set one urge multiplier to 1.0 while keeping every other recorded value fixed.")
$report.Add("Counterfactual appetite = observed appetite * (1 / component_value) ^ discernment.")
$report.Add("Caution: each match emits at most 64 Hold traces, ranked by best appetite-threshold gap; this is a near-threshold-biased sample, not all Holds.")
$report.Add("")

foreach ($file in $seedFiles) {
    $path = Join-Path $logRoot $file
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing diagnostic log: $path" }
    $raw = [System.IO.File]::ReadAllText($path)
    if ($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$') {
        throw "$file did not finish successfully."
    }
    $traces = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotOpportunityTrace\].*outcome=3\s*$')
    if ($traces.Count -eq 0) { throw "$file has no Hold opportunity traces." }
    $report.Add(("{0}: hold_traces={1}" -f $file, $traces.Count))

    foreach ($trace in $traces) {
        $fields = @{}
        foreach ($m in [regex]::Matches($trace.Value, '([a-z_]+)=(-?(?:\d+(?:\.\d*)?|\.\d+))')) {
            $fields[$m.Groups[1].Value] = [double]::Parse($m.Groups[2].Value, $culture)
        }
        foreach ($required in (@("appetite_at_peak_gap", "threshold_at_peak_gap", "discernment", "urge", "distance") + $components)) {
            if (-not $fields.ContainsKey($required)) { throw "$file has a trace missing $required." }
        }

        $appetite = $fields["appetite_at_peak_gap"]
        $threshold = $fields["threshold_at_peak_gap"]
        $discernment = $fields["discernment"]
        $urge = $fields["urge"]
        $baselineCleared = $appetite -ge $threshold
        # The source clamps urge to 1.0. Once clamped, the pre-clamp product
        # cannot be reconstructed from the log, so exclude those traces.
        if ($urge -ge 0.9999 -or $urge -le 0) {
            $clampedUrgeSkipped++
            $allTraceCount++
            continue
        }
        $nonUrgeMultiplier = $appetite / [math]::Pow($urge, $discernment)
        foreach ($component in $components) {
            $factor = $fields[$component]
            if ($factor -le 0) { continue }
            $counterfactualUrge = [math]::Min(1.0, ($urge / $factor))
            $counterfactual = $nonUrgeMultiplier * [math]::Pow($counterfactualUrge, $discernment)
            $delta = $counterfactual - $appetite
            $counterfactualCleared = $counterfactual -ge $threshold
            $s = $stats[$component]
            $s.samples++
            $band = $bands | Where-Object { $fields["distance"] -ge $_.min -and $fields["distance"] -lt $_.max } | Select-Object -First 1
            if ($null -ne $band) {
                $bs = $bandStats[$band.name][$component]
                $bs.samples++
                $bs.factor_sum += $factor
                $bs.appetite_delta_sum += $delta
                if (-not $baselineCleared -and $counterfactualCleared) { $bs.newly_cleared++ }
            }
            $s.factor_sum += $factor
            $s.appetite_delta_sum += $delta
            if ($baselineCleared) { $s.baseline_cleared++ }
            if ($counterfactualCleared) { $s.counterfactual_cleared++ }
            if (-not $baselineCleared -and $counterfactualCleared) { $s.newly_cleared++ }
            if ($baselineCleared -and -not $counterfactualCleared) { $s.no_longer_cleared++ }
            if ($delta -gt 0) { $s.delta_positive++ }
            elseif ($delta -lt 0) { $s.delta_negative++ }
        }
        $allTraceCount++
    }
}
$report.Add("")
$report.Add(("TOTAL_HOLD_TRACES_READ={0}" -f $allTraceCount))
$report.Add(("SKIPPED_URGE_CLAMPED_TRACES={0}" -f $clampedUrgeSkipped))
$report.Add(("ANALYZABLE_TRACES={0}" -f ($allTraceCount - $clampedUrgeSkipped)))
$report.Add("")
$report.Add("COMPONENT COUNTERFACTUAL SUMMARY")
$report.Add("component,samples,mean_factor,mean_appetite_delta,baseline_cleared,counterfactual_cleared,newly_cleared,no_longer_cleared,delta_positive,delta_negative")
foreach ($component in $components) {
    $s = $stats[$component]
    if ($s.samples -eq 0) { throw "No valid samples for $component." }
    $meanFactor = $s.factor_sum / $s.samples
    $meanDelta = $s.appetite_delta_sum / $s.samples
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9}" -f $component, $s.samples, $meanFactor.ToString("0.000000", $culture), $meanDelta.ToString("0.000000", $culture), $s.baseline_cleared, $s.counterfactual_cleared, $s.newly_cleared, $s.no_longer_cleared, $s.delta_positive, $s.delta_negative))
}
$report.Add("")
$report.Add("DISTANCE-BAND COUNTERFACTUAL SUMMARY")
$report.Add("band,component,samples,mean_factor,mean_appetite_delta,newly_cleared")
foreach ($band in $bands) {
    foreach ($component in $components) {
        $bs = $bandStats[$band.name][$component]
        if ($bs.samples -gt 0) {
            $meanFactor = $bs.factor_sum / $bs.samples
            $meanDelta = $bs.appetite_delta_sum / $bs.samples
            $report.Add(("{0},{1},{2},{3},{4},{5}" -f $band.name, $component, $bs.samples, $meanFactor.ToString("0.000000", $culture), $meanDelta.ToString("0.000000", $culture), $bs.newly_cleared))
        }
    }
}
$report.Add("")
$report.Add("INTERPRETATION")
$report.Add("newly_cleared counts sampled Holds that would cross the recorded threshold if that one multiplier were neutralized.")
$report.Add("no_longer_cleared counts sampled opportunities where removing a beneficial multiplier lowers appetite below threshold.")
$report.Add("These are local, one-factor-at-a-time counterfactuals; they are not a prediction of match shot totals and must not be added together.")
$report.Add("ANALYSIS=PASS")

$outPath = Join-Path $logRoot "shot_hold_component_counterfactual.txt"
[System.IO.File]::WriteAllLines($outPath, $report, (New-Object System.Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Counterfactual report: $outPath"

$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$bars = @("080", "082")
$seeds = @("01", "02", "03")
$fields = @("distance", "goal_distance", "goal_lateral_offset", "angle_clarity", "angle_quality", "lane", "corridor", "pressure_clarity", "pressure", "appetite", "threshold", "gap", "xg", "reach", "range_ease", "poise")
function Get-Number([string]$Line, [string]$Name) {
    $m = [regex]::Match($Line, "(?:^|\s)$([regex]::Escape($Name))=(-?(?:\d+(?:\.\d*)?|\.\d+))(?=\s|$)")
    if (-not $m.Success) { return $null }
    return [double]::Parse($m.Groups[1].Value, $culture)
}
function Mean([object[]]$Items, [string]$Field) {
    $values = @($Items | Where-Object { $null -ne $_.$Field } | ForEach-Object { [double]$_.$Field })
    if ($values.Count -eq 0) { return 0.0 }
    $sum = 0.0
    foreach ($value in $values) { $sum += $value }
    return $sum / $values.Count
}
function F([double]$Value) { return $Value.ToString("0.000", $culture) }
$report = New-Object System.Collections.Generic.List[string]
$all = @{}
$matchRows = @{}
$report.Add("FC_Sim Shot Hold Bar 0.80 vs 0.82 Source-Matched Analysis")
$report.Add("Read-only descriptive analysis. No game logic, attributes, shot probability, or thresholds are changed.")
$report.Add("Input: Log/shot_hold_bar080_source_matched_seed01-03.txt and bar082 equivalents.")
$report.Add("Decision distance uses ForwardShotHoldTrace distance= (ball-to-opponent-goal).")
$report.Add("Only appetite-vs-threshold records with gap= are included; no_clear_sight-only records are excluded.")
$report.Add("")
foreach ($bar in $bars) {
    $rows = New-Object System.Collections.Generic.List[object]
    $matchList = New-Object System.Collections.Generic.List[object]
    $heads = New-Object System.Collections.Generic.List[string]
    foreach ($seed in $seeds) {
        $file = "shot_hold_bar$($bar)_source_matched_seed$($seed).txt"
        $path = Join-Path $logRoot $file
        if (-not (Test-Path -LiteralPath $path)) { throw "Missing log: $path" }
        $raw = [IO.File]::ReadAllText($path)
        if ($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$') { throw "$file did not finish successfully." }
        $head = [regex]::Match($raw, '(?m)^\[FC_Sim\]\[SourceFingerprint\] repo_head=([0-9a-f]+)\r?$')
        if (-not $head.Success) { throw "$file is missing its source fingerprint." }
        $heads.Add($head.Groups[1].Value)
        $summary = [regex]::Match($raw, '(?m)^\[FC_Sim\]\[StandaloneMatchSummary\] (.+)$')
        if (-not $summary.Success) { throw "$file is missing StandaloneMatchSummary." }
        $mv = @{}
        foreach ($m in [regex]::Matches($summary.Groups[1].Value, '([a-z_]+)=([^\s]+)')) { $mv[$m.Groups[1].Value] = $m.Groups[2].Value }
        foreach ($required in @("score", "goals", "home_shots", "away_shots", "home_on_target", "away_on_target", "home_xg", "away_xg")) {
            if (-not $mv.ContainsKey($required)) { throw "$file summary missing $required." }
        }
        $matchList.Add([pscustomobject]@{
            seed = $seed; score = $mv["score"]; goals = [int]$mv["goals"]
            shots = ([int]$mv["home_shots"] + [int]$mv["away_shots"])
            on_target = ([int]$mv["home_on_target"] + [int]$mv["away_on_target"])
            xg = ([double]::Parse($mv["home_xg"], $culture) + [double]::Parse($mv["away_xg"], $culture))
            duration_ms = [int64]$mv["duration_ms"]
        })
        $traces = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotHoldTrace\].*gap=-?(?:\d+(?:\.\d*)?|\.\d+).*$')
        if ($traces.Count -eq 0) { throw "$file has no appetite-vs-threshold HoldTrace records." }
        foreach ($trace in $traces) {
            $row = [ordered]@{ bar = $bar; seed = $seed }
            foreach ($field in $fields) { $row[$field] = Get-Number $trace.Value $field }
            foreach ($required in @("distance", "angle_clarity", "appetite", "threshold", "gap")) {
                if ($null -eq $row[$required]) { throw "$file trace missing required field $required." }
            }
            $rows.Add([pscustomobject]$row)
        }
    }
    $uniqueHeads = @($heads | Select-Object -Unique)
    if ($uniqueHeads.Count -ne 1) { throw "Bar $bar logs do not share one source revision: $($uniqueHeads -join ', ')" }
    $all[$bar] = $rows.ToArray()
    $matchRows[$bar] = $matchList.ToArray()
    $totalShots = ($matchList | Measure-Object -Property shots -Sum).Sum
    $totalOnTarget = ($matchList | Measure-Object -Property on_target -Sum).Sum
    $totalGoals = ($matchList | Measure-Object -Property goals -Sum).Sum
    $totalXg = ($matchList | Measure-Object -Property xg -Sum).Sum
    $report.Add(("BAR_0.{0} source_head={1} hold_trace_rows={2}" -f $bar, $uniqueHeads[0], $rows.Count))
    $report.Add(("BAR_0.{0} MATCH_TOTAL shots={1} on_target={2} goals={3} xg={4} on_target_pct={5} goals_per_shot_pct={6}" -f $bar, $totalShots, $totalOnTarget, $totalGoals, (F $totalXg), (F (100.0 * $totalOnTarget / [math]::Max(1, $totalShots))), (F (100.0 * $totalGoals / [math]::Max(1, $totalShots)))))
    foreach ($m in $matchList) {
        $report.Add(("BAR_0.{0} SEED_{1} score={2} shots={3} on_target={4} goals={5} xg={6} duration_ms={7}" -f $bar, $m.seed, $m.score, $m.shots, $m.on_target, $m.goals, (F $m.xg), $m.duration_ms))
    }
    $report.Add("")
}
$report.Add("DISTANCE_BAND_COMPARISON")
$report.Add("bar,band,n,mean_gap,mean_appetite,mean_threshold,mean_angle_clarity,mean_angle_quality,mean_lane,mean_corridor,mean_pressure_clarity,mean_pressure,mean_xg,mean_reach,mean_range_ease,mean_poise")
foreach ($bar in $bars) {
    $rows = $all[$bar]
    $bands = @(
        @{ Name = "NEAR_000_120"; Test = { param($r) $r.distance -lt 120.0 } },
        @{ Name = "MID_120_200"; Test = { param($r) $r.distance -ge 120.0 -and $r.distance -le 200.0 } },
        @{ Name = "FAR_OVER_200"; Test = { param($r) $r.distance -gt 200.0 } }
    )
    foreach ($band in $bands) {
        $items = @($rows | Where-Object { & $band.Test $_ })
        $values = @($bar, $band.Name, $items.Count)
        foreach ($field in @("gap", "appetite", "threshold", "angle_clarity", "angle_quality", "lane", "corridor", "pressure_clarity", "pressure", "xg", "reach", "range_ease", "poise")) {
            $values += (F (Mean $items $field))
        }
        $report.Add(($values -join ","))
    }
    $report.Add("")
}
$report.Add("COMPARISON_NOTES")
$report.Add("Bar 0.82 is not considered better merely because total goals are higher in three stochastic matches.")
$report.Add("Compare shot volume, on-target rate, xG, and the distance-band Hold gap together.")
$report.Add("Distance bands are descriptive. They do not establish a causal effect for angle_clarity or corridor.")
$report.Add("The 0.80 and 0.82 logs must share the same source fingerprint; otherwise this analysis stops.")
$report.Add("ANALYSIS=PASS")
$outPath = Join-Path $logRoot "shot_hold_bar080_082_distance_analysis.txt"
[IO.File]::WriteAllLines($outPath, $report, (New-Object Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Analysis report: $outPath"

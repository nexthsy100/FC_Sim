$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$logDir = Join-Path $repoRoot "Log"
$bars = @("0.80", "0.82", "0.84")
$seedNumbers = @("01", "02", "03")
$culture = [Globalization.CultureInfo]::InvariantCulture
$rows = New-Object System.Collections.Generic.List[object]
$bandRows = New-Object System.Collections.Generic.List[object]

foreach ($bar in $bars) {
    foreach ($seedNo in $seedNumbers) {
        $file = "shot_bar_{0}_seed{1}.txt" -f $bar, $seedNo
        $path = Join-Path $logDir $file
        if (-not (Test-Path -LiteralPath $path)) { throw "Missing sensitivity log: $path" }
        $raw = Get-Content -LiteralPath $path -Raw

        $run = [regex]::Match($raw, '(?m)^\[FC_Sim\]\[RunResult\] exit_code=(\d+)\s*$')
        if (-not $run.Success) { throw "$file has no RunResult marker." }
        if ([int]$run.Groups[1].Value -ne 0) { throw "$file did not finish successfully." }

        $match = [regex]::Match($raw, '(?m)^\[FC_Sim\]\[StandaloneMatchSummary\] home=(\S+) score=(\d+)-(\d+) away=(\S+) duration_ms=(\d+) goals=(\d+) home_shots=(\d+) home_on_target=(\d+) home_goals=(\d+) home_player_goals=(\d+) home_xg=([0-9.]+) away_shots=(\d+) away_on_target=(\d+) away_goals=(\d+) away_player_goals=(\d+) away_xg=([0-9.]+)\s*$')
        if (-not $match.Success) { throw "$file is missing the standalone match summary." }

        $rows.Add([pscustomobject]@{
            Bar = $bar
            Seed = $seedNo
            DurationMs = [long]$match.Groups[5].Value
            Goals = [int]$match.Groups[6].Value
            Shots = ([int]$match.Groups[7].Value + [int]$match.Groups[12].Value)
            OnTarget = ([int]$match.Groups[8].Value + [int]$match.Groups[13].Value)
            HomeScore = [int]$match.Groups[2].Value
            AwayScore = [int]$match.Groups[3].Value
        })

        $bands = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotOpportunityBand\] band=([a-z0-9_]+) opportunities=(\d+) shoot=(\d+) pass=(\d+) hold=(\d+) appetite_cleared=(\d+) mean_max_appetite=(-?[0-9.]+) mean_threshold=(-?[0-9.]+) mean_max_gap=(-?[0-9.]+) mean_samples=([0-9.]+)\s*$')
        if ($bands.Count -ne 6) { throw "$file has $($bands.Count) distance-band summaries; expected 6." }
        foreach ($b in $bands) {
            $bandRows.Add([pscustomobject]@{
                Bar = $bar
                Seed = $seedNo
                Band = $b.Groups[1].Value
                Opportunities = [int]$b.Groups[2].Value
                Shoot = [int]$b.Groups[3].Value
                Pass = [int]$b.Groups[4].Value
                Hold = [int]$b.Groups[5].Value
                Appetite = [double]::Parse($b.Groups[7].Value, $culture)
                Threshold = [double]::Parse($b.Groups[8].Value, $culture)
                Gap = [double]::Parse($b.Groups[9].Value, $culture)
            })
        }
    }
}

$report = New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim Shot Bar Sensitivity Validation")
$report.Add("Gameplay decision code unchanged; only OF_SHOT_BAR varied.")
$report.Add("")
$report.Add("PER-RUN RESULTS")
foreach ($r in $rows) {
    $report.Add(("{0} seed{1}: score={2}-{3} goals={4} shots={5} on_target={6} duration_ms={7}" -f $r.Bar, $r.Seed, $r.HomeScore, $r.AwayScore, $r.Goals, $r.Shots, $r.OnTarget, $r.DurationMs))
}
$report.Add("")
$report.Add("ARM TOTALS (3 matched seeds)")
foreach ($bar in $bars) {
    $arm = @($rows | Where-Object Bar -eq $bar)
    $armBands = @($bandRows | Where-Object Bar -eq $bar)
    $goals = ($arm | Measure-Object Goals -Sum).Sum
    $shots = ($arm | Measure-Object Shots -Sum).Sum
    $onTarget = ($arm | Measure-Object OnTarget -Sum).Sum
    $opportunities = ($armBands | Measure-Object Opportunities -Sum).Sum
    $shoot = ($armBands | Measure-Object Shoot -Sum).Sum
    $pass = ($armBands | Measure-Object Pass -Sum).Sum
    $hold = ($armBands | Measure-Object Hold -Sum).Sum
    $report.Add(("{0}: matches={1} goals={2} shots={3} on_target={4} opportunities={5} shoot={6} pass={7} hold={8} hold_rate={9:P1}" -f $bar, $arm.Count, $goals, $shots, $onTarget, $opportunities, $shoot, $pass, $hold, ($hold / [double][math]::Max(1, $opportunities))))
}
$report.Add("")
$report.Add("DISTANCE-BAND WEIGHTED MEANS")
foreach ($bar in $bars) {
    foreach ($band in @("under_48", "48_88", "88_132", "132_176", "176_240", "240_plus")) {
        $items = @($bandRows | Where-Object { $_.Bar -eq $bar -and $_.Band -eq $band })
        $n = ($items | Measure-Object Opportunities -Sum).Sum
        if ($n -gt 0) {
            $weightedAppetite = (($items | ForEach-Object { $_.Appetite * $_.Opportunities } | Measure-Object -Sum).Sum) / $n
            $weightedThreshold = (($items | ForEach-Object { $_.Threshold * $_.Opportunities } | Measure-Object -Sum).Sum) / $n
            $weightedGap = (($items | ForEach-Object { $_.Gap * $_.Opportunities } | Measure-Object -Sum).Sum) / $n
        } else {
            $weightedAppetite = 0; $weightedThreshold = 0; $weightedGap = 0
        }
        $report.Add(("{0},{1},opportunities={2},appetite={3:F4},threshold={4:F4},gap={5:F4}" -f $bar, $band, $n, $weightedAppetite, $weightedThreshold, $weightedGap))
    }
}
$report.Add("")
$report.Add("VALIDATION=PASS")
$outPath = Join-Path $logDir "shot_bar_sensitivity_validation.txt"
[System.IO.File]::WriteAllLines($outPath, $report, (New-Object System.Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host "Validation report: $outPath"

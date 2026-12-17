$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$bars = @("080", "082")
$seeds = @("01", "02", "03")
$comfortableFraction = 0.45
$reachFloor = 0.70
$reachExponent = 1.6
$unitMeters = 0.125

function Get-Number([string]$Line, [string]$Name) {
    $m = [regex]::Match($Line, "(?:^|\s)$([regex]::Escape($Name))=(-?(?:\d+(?:\.\d*)?|\.\d+))(?=\s|$)")
    if (-not $m.Success) { return $null }
    return [double]::Parse($m.Groups[1].Value, $culture)
}
function Get-Role([string]$Line) {
    $m = [regex]::Match($Line, '(?:^|\s)role=([A-Za-z_]+)(?=\s|$)')
    if ($m.Success) { return $m.Groups[1].Value }
    return "UNKNOWN"
}
function F([double]$Value) { return $Value.ToString("0.000", $culture) }
function Mean([object[]]$Items, [string]$Field) {
    if ($Items.Count -eq 0) { return 0.0 }
    $sum = 0.0
    foreach ($item in $Items) { $sum += [double]$item.$Field }
    return $sum / $Items.Count
}
function Emit-Summary([System.Collections.Generic.List[string]]$Report, [string]$Bar, [string]$Group, [object[]]$Items) {
    $within = @($Items | Where-Object { $_.within_comfortable }).Count
    $mismatch = @($Items | Where-Object { $_.reach_delta_abs -gt 0.005 }).Count
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11}" -f
        $Bar, $Group, $Items.Count, (F (100.0 * $within / [math]::Max(1, $Items.Count))),
        (F (Mean $Items "distance")), (F (Mean $Items "comfortable")),
        (F (Mean $Items "striking_range")), (F (Mean $Items "distance_to_range")),
        (F (Mean $Items "reach")), (F (Mean $Items "reach_reconstructed")),
        (F (Mean $Items "reach_delta_abs")), $mismatch))
}

$report = New-Object System.Collections.Generic.List[string]
$all = @{}
$headsByBar = @{}
$report.Add("FC_Sim Shot Hold Individual Striking Range Audit")
$report.Add("Read-only analysis of existing HoldTrace fields; no game logic, player attributes, or shot thresholds are changed.")
$report.Add("Source formula: striking_range=200+power*190; comfortable=striking_range*0.45; reach=1 inside comfortable, otherwise max(1-((distance-comfortable)/(striking_range-comfortable))^1.6,0.70).")
$report.Add("power uses effective long_shots*0.45 + effective technique*0.30 + normalized strength*0.25. This report reconstructs from comfortable and checks the logged reach; it does not infer raw player attributes.")
$report.Add("All distances are Open Football units; metres = units * 0.125.")
$report.Add("")

foreach ($bar in $bars) {
    $rows = New-Object System.Collections.Generic.List[object]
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
        $traces = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotHoldTrace\].*gap=-?(?:\d+(?:\.\d*)?|\.\d+).*$')
        if ($traces.Count -eq 0) { throw "$file has no appetite-vs-threshold HoldTrace records." }
        foreach ($trace in $traces) {
            $distance = Get-Number $trace.Value "distance"
            $comfortable = Get-Number $trace.Value "comfortable"
            $reach = Get-Number $trace.Value "reach"
            if ($null -eq $distance -or $null -eq $comfortable -or $null -eq $reach) {
                throw "$file contains a HoldTrace without distance, comfortable, or reach."
            }
            if ($comfortable -le 0.0) { throw "$file contains non-positive comfortable range." }
            $strikingRange = $comfortable / $comfortableFraction
            if ($distance -le $comfortable) {
                $expectedReach = 1.0
            } else {
                $denominator = [math]::Max(1.0, $strikingRange - $comfortable)
                $past = ($distance - $comfortable) / $denominator
                $expectedReach = [math]::Max(1.0 - [math]::Pow([math]::Min(1.0, [math]::Max(0.0, $past)), $reachExponent), $reachFloor)
            }
            $band = if ($distance -lt 120.0) { "NEAR_LT_120" } elseif ($distance -le 200.0) { "MID_120_200" } elseif ($distance -le 280.0) { "FAR_200_280" } else { "VERY_FAR_GT_280" }
            $rows.Add([pscustomobject]@{
                bar = $bar
                seed = $seed
                role = Get-Role $trace.Value
                distance = $distance
                comfortable = $comfortable
                striking_range = $strikingRange
                distance_to_range = $distance / $strikingRange
                within_comfortable = ($distance -le $comfortable)
                reach = $reach
                reach_reconstructed = $expectedReach
                reach_delta_abs = [math]::Abs($reach - $expectedReach)
                distance_band = $band
            })
        }
    }
    $uniqueHeads = @($heads | Select-Object -Unique)
    if ($uniqueHeads.Count -ne 1) { throw "Bar $bar logs do not share one source revision: $($uniqueHeads -join ', ')" }
    $headsByBar[$bar] = $uniqueHeads[0]
    $all[$bar] = $rows.ToArray()
    $report.Add(("BAR_0.{0} source_head={1} hold_rows={2}" -f $bar, $uniqueHeads[0], $rows.Count))
}
if ($headsByBar["080"] -ne $headsByBar["082"]) { throw "Bar 0.80 and 0.82 logs are not source-matched." }

$report.Add("")
$report.Add("DISTANCE_BAND_SUMMARY")
$report.Add("bar,distance_band,n,within_comfortable_pct,mean_distance_u,mean_comfortable_u,mean_striking_range_u,mean_distance_to_range,mean_logged_reach,mean_reconstructed_reach,mean_abs_reach_delta,rows_delta_gt_0.005")
foreach ($bar in $bars) {
    foreach ($band in @("NEAR_LT_120", "MID_120_200", "FAR_200_280", "VERY_FAR_GT_280")) {
        $items = @($all[$bar] | Where-Object { $_.distance_band -eq $band })
        Emit-Summary $report $bar $band $items
    }
}
$report.Add("")
$report.Add("ROLE_SUMMARY")
$report.Add("bar,role,n,within_comfortable_pct,mean_distance_u,mean_comfortable_u,mean_striking_range_u,mean_distance_to_range,mean_logged_reach,mean_reconstructed_reach,mean_abs_reach_delta,rows_delta_gt_0.005")
foreach ($bar in $bars) {
    foreach ($role in @($all[$bar] | Select-Object -ExpandProperty role -Unique | Sort-Object)) {
        $items = @($all[$bar] | Where-Object { $_.role -eq $role })
        Emit-Summary $report $bar $role $items
    }
}
$report.Add("")
$report.Add("INTERPRETATION_GUARDRAILS")
$report.Add("This sample includes only appetite-below-threshold HoldTrace records, not all shot evaluations, so it is not the full distribution of player opportunities.")
$report.Add("comfortable reconstructs striking_range because source defines comfortable=striking_range*0.45; it does not reveal the raw effective skills used to create that range.")
$report.Add("A low reach at long distance can be correct under the original formula. A reconstruction mismatch above 0.005 would justify checking source/log version or floating-point/trace assumptions.")
$report.Add("A large share of distance beyond comfortable is not by itself a bug: the formula intentionally fades appetite outside each player's comfortable range.")
$report.Add("Compare same-source 0.80 and 0.82 samples; these are descriptive Hold-only records and do not prove causation.")
$report.Add("ANALYSIS=PASS")
$outPath = Join-Path $logRoot "shot_hold_striking_range_audit.txt"
[IO.File]::WriteAllLines($outPath, $report, (New-Object Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Analysis report: $outPath"

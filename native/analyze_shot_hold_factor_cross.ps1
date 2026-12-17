$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$bars = @("080", "082")
$seeds = @("01", "02", "03")

function Get-Number([string]$Line, [string]$Name) {
    $m = [regex]::Match($Line, "(?:^|\s)$([regex]::Escape($Name))=(-?(?:\d+(?:\.\d*)?|\.\d+))(?=\s|$)")
    if (-not $m.Success) { return $null }
    return [double]::Parse($m.Groups[1].Value, $culture)
}
function F([double]$Value) { return $Value.ToString("0.000", $culture) }
function Mean([object[]]$Items, [string]$Field) {
    if ($Items.Count -eq 0) { return 0.0 }
    $sum = 0.0
    foreach ($item in $Items) { $sum += [double]$item.$Field }
    return $sum / $Items.Count
}
function Emit-Group([System.Collections.Generic.List[string]]$Report, [string]$Bar, [string]$Band, [string]$Factor, [string]$Level, [object[]]$Items) {
    $near = @($Items | Where-Object { $_.gap -ge -0.100 }).Count
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10}" -f $Bar, $Band, $Factor, $Level, $Items.Count, (F (Mean $Items "gap")), (F (Mean $Items "appetite")), (F (Mean $Items "threshold")), (F (Mean $Items "angle_clarity")), (F (Mean $Items "corridor")), (F (100.0 * $near / [math]::Max(1, $Items.Count)))))
}

$report = New-Object System.Collections.Generic.List[string]
$all = @{}
$headsByBar = @{}
$report.Add("FC_Sim Hold Factor Cross Analysis")
$report.Add("Read-only analysis of appetite-below-threshold HoldTrace records; no simulation logic is modified.")
$report.Add("Factor cuts are fixed descriptive splits, not calibrated decision boundaries.")
$report.Add("near_threshold_pct = share of Hold rows with gap >= -0.100.")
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
            $row = [ordered]@{ bar = $bar; seed = $seed }
            foreach ($field in @("distance", "angle_clarity", "angle_quality", "lane", "corridor", "pressure_clarity", "pressure", "cover", "appetite", "threshold", "gap", "xg", "reach", "range_ease", "poise", "boldness", "situational", "desire", "shot_history_factor")) {
                $row[$field] = Get-Number $trace.Value $field
            }
            foreach ($required in @("distance", "angle_clarity", "corridor", "pressure", "appetite", "threshold", "gap")) {
                if ($null -eq $row[$required]) { throw "$file trace missing required field $required." }
            }
            $row["distance_band"] = if ($row.distance -lt 120.0) { "NEAR_000_120" } elseif ($row.distance -le 200.0) { "MID_120_200" } else { "FAR_OVER_200" }
            $rows.Add([pscustomobject]$row)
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
$report.Add("DISTANCE_X_FACTOR_SPLITS")
$report.Add("bar,distance_band,factor,level,n,mean_gap,mean_appetite,mean_threshold,mean_angle_clarity,mean_corridor,near_threshold_pct")
foreach ($bar in $bars) {
    foreach ($band in @("NEAR_000_120", "MID_120_200", "FAR_OVER_200")) {
        $base = @($all[$bar] | Where-Object { $_.distance_band -eq $band })
        foreach ($spec in @(
            @{ Field = "angle_clarity"; Name = "ANGLE_CLARITY"; Cut = 0.25 },
            @{ Field = "corridor"; Name = "CORRIDOR"; Cut = 0.60 },
            @{ Field = "pressure"; Name = "PRESSURE"; Cut = 0.20 },
            @{ Field = "poise"; Name = "POISE"; Cut = 0.80 }
        )) {
            $valid = @($base | Where-Object { $null -ne $_.($spec.Field) })
            $low = @($valid | Where-Object { $_.($spec.Field) -lt $spec.Cut })
            $high = @($valid | Where-Object { $_.($spec.Field) -ge $spec.Cut })
            Emit-Group $report $bar $band $spec.Name ("LOW_LT_" + (F $spec.Cut)) $low
            Emit-Group $report $bar $band $spec.Name ("HIGH_GE_" + (F $spec.Cut)) $high
        }
        $report.Add("")
    }
}
$report.Add("ANGLE_X_CORRIDOR")
$report.Add("bar,distance_band,angle_group,corridor_group,n,mean_gap,mean_appetite,mean_threshold,near_threshold_pct")
foreach ($bar in $bars) {
    foreach ($band in @("NEAR_000_120", "MID_120_200", "FAR_OVER_200")) {
        $base = @($all[$bar] | Where-Object { $_.distance_band -eq $band })
        foreach ($angleGroup in @("LOW", "HIGH")) {
            foreach ($corridorGroup in @("LOW", "HIGH")) {
                $items = @($base | Where-Object {
                    (($angleGroup -eq "LOW" -and $_.angle_clarity -lt 0.25) -or ($angleGroup -eq "HIGH" -and $_.angle_clarity -ge 0.25)) -and
                    (($corridorGroup -eq "LOW" -and $_.corridor -lt 0.60) -or ($corridorGroup -eq "HIGH" -and $_.corridor -ge 0.60))
                })
                $near = @($items | Where-Object { $_.gap -ge -0.100 }).Count
                $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8}" -f $bar, $band, $angleGroup, $corridorGroup, $items.Count, (F (Mean $items "gap")), (F (Mean $items "appetite")), (F (Mean $items "threshold")), (F (100.0 * $near / [math]::Max(1, $items.Count)))))
            }
        }
    }
}
$report.Add("")
$report.Add("INTERPRETATION_GUARDRAILS")
$report.Add("These are conditional descriptive comparisons among Hold records only; they do not estimate shot conversion or prove causality.")
$report.Add("The engine appetite is multiplicative across target_size, angle_quality, corridor, reach, poise, clear_run, and pressure_lift; do not treat factor splits as additive weights.")
$report.Add("Compare 0.80 and 0.82 within the same distance and factor groups; small groups are unstable.")
$report.Add("ANALYSIS=PASS")
$outPath = Join-Path $logRoot "shot_hold_factor_cross_analysis.txt"
[IO.File]::WriteAllLines($outPath, $report, (New-Object Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Analysis report: $outPath"

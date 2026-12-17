$ErrorActionPreference = "Stop"
$culture = [Globalization.CultureInfo]::InvariantCulture
$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "Log"
$seedFiles = @(
    "shot_hold_components_seed01.txt",
    "shot_hold_components_seed02.txt",
    "shot_hold_components_seed03.txt"
)
$fields = @(
    "poise", "poise_sprinting", "poise_body_control", "poise_stretched",
    "poise_stretch_factor", "strength_norm", "agility_norm",
    "first_touch_skill", "composure_skill", "physical_balance",
    "balance_factor", "first_time_cost_input", "first_time_factor",
    "poise_reconstructed", "poise_delta"
)
$bands = @(
    @{ name = "under_48"; min = 0.0; max = 48.0 },
    @{ name = "48_88"; min = 48.0; max = 88.0 },
    @{ name = "88_132"; min = 88.0; max = 132.0 },
    @{ name = "132_176"; min = 132.0; max = 176.0 },
    @{ name = "176_240"; min = 176.0; max = 240.0 },
    @{ name = "240_plus"; min = 240.0; max = [double]::PositiveInfinity }
)
$rows = New-Object System.Collections.Generic.List[object]
$playerProfiles = @{}
$report = New-Object System.Collections.Generic.List[string]
$report.Add("FC_Sim Shot Hold Poise Decomposition Analysis")
$report.Add("Read-only analysis of existing sampled final-Hold traces. No match or decision logic is changed.")
$report.Add("Population is sampled ForwardShotHoldTrace entries with reason=appetite_below_threshold_no_pass; it is not every Hold tick.")
$report.Add("")

foreach ($file in $seedFiles) {
    $path = Join-Path $logRoot $file
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing diagnostic log: $path" }
    $raw = [System.IO.File]::ReadAllText($path)
    foreach ($profileLine in [regex]::Matches($raw, '(?m)^\\[FC_Sim\\]\\[PlayerSkillMap\\] player=(.*?) id=(\\d+) fm_position_group=(\\S+) source_finishing=([\\d.]+) source_long_shots=([\\d.]+) source_dribbling=([\\d.]+) source_positioning=([\\d.]+) source_decisions=([\\d.]+) source_composure=([\\d.]+) source_pace=([\\d.]+)')) {
        $profile = $profileLine
        $playerProfiles[$profile.Groups[2].Value] = [pscustomobject]@{
            name=$profile.Groups[1].Value; group=$profile.Groups[3].Value
            finishing=[double]$profile.Groups[4].Value; long_shots=[double]$profile.Groups[5].Value
            dribbling=[double]$profile.Groups[6].Value; positioning=[double]$profile.Groups[7].Value
            decisions=[double]$profile.Groups[8].Value; composure=[double]$profile.Groups[9].Value
            pace=[double]$profile.Groups[10].Value
        }
    }
    if ($raw -notmatch '(?m)^\[FC_Sim\]\[RunResult\] exit_code=0\s*$') {
        throw "$file did not finish successfully."
    }
    $matches = [regex]::Matches($raw, '(?m)^\[FC_Sim\]\[ForwardShotHoldTrace\].*reason=appetite_below_threshold_no_pass.*$')
    if ($matches.Count -eq 0) { throw "$file has no sampled final appetite Hold traces." }
    $fileRows = 0
    foreach ($match in $matches) {
        $values = @{}
        foreach ($item in [regex]::Matches($match.Value, '([a-z_]+)=(-?(?:\d+(?:\.\d*)?|\.\d+))')) {
            $values[$item.Groups[1].Value] = [double]::Parse($item.Groups[2].Value, $culture)
        }
        foreach ($field in (@("distance") + $fields)) {
            if (-not $values.ContainsKey($field)) { throw "$file has a Poise trace missing $field." }
        }
        $roleMatch = [regex]::Match($match.Value, '\brole=([A-Za-z]+)')
        $playerMatch = [regex]::Match($match.Value, '\bplayer_id=(\d+)')
        if (-not $roleMatch.Success -or -not $playerMatch.Success) { throw "$file has a Hold trace missing role or player_id." }
        $playerId = $playerMatch.Groups[1].Value
        $profile = $playerProfiles[$playerId]
        if ($null -eq $profile) { throw "$file has no PlayerSkillMap profile for player_id=$playerId." }
        $row = [ordered]@{
            seed = $file; role = $roleMatch.Groups[1].Value; player_id = $playerId
            player_name = $profile.name; source_finishing = $profile.finishing
            source_long_shots = $profile.long_shots; source_dribbling = $profile.dribbling
            source_positioning = $profile.positioning; source_decisions = $profile.decisions
            source_composure = $profile.composure; source_pace = $profile.pace
            distance = $values["distance"]
        }
        foreach ($field in $fields) { $row[$field] = $values[$field] }
        $rows.Add([pscustomobject]$row)
        $fileRows++
    }
    $report.Add(("{0}: sampled_final_hold_traces={1}" -f $file, $fileRows))
}

function Get-Percentile([double[]]$Values, [double]$Percentile) {
    if ($Values.Count -eq 0) { return 0.0 }
    [array]::Sort($Values)
    $index = [int][math]::Floor(($Values.Count - 1) * $Percentile)
    return $Values[$index]
}
function Get-Mean([object[]]$Items, [string]$Field) {
    if ($Items.Count -eq 0) { return 0.0 }
    $sum = 0.0
    foreach ($item in $Items) { $sum += [double]$item.$Field }
    return $sum / $Items.Count
}

$report.Add("")
$report.Add(("TOTAL_SAMPLED_FINAL_HOLD_TRACES={0}" -f $rows.Count))
$report.Add("")
$report.Add("OVERALL_POISE_DISTRIBUTION")
$report.Add("field,samples,mean,p50,p90,min,max")
foreach ($field in $fields) {
    $values = [double[]]@($rows | ForEach-Object { [double]$_.$field })
    $measure = $values | Measure-Object -Average -Minimum -Maximum
    $p50 = Get-Percentile $values 0.50
    $p90 = Get-Percentile $values 0.90
    $report.Add(("{0},{1},{2},{3},{4},{5},{6}" -f $field, $values.Count,
        $measure.Average.ToString("0.0000", $culture),
        $p50.ToString("0.0000", $culture), $p90.ToString("0.0000", $culture),
        $measure.Minimum.ToString("0.0000", $culture), $measure.Maximum.ToString("0.0000", $culture)))
}

$report.Add("")
$report.Add("ROLE_POISE_SUMMARY")
$report.Add("role,samples,unique_players,mean_poise,mean_sprinting,mean_stretched,mean_stretch_factor,mean_physical_balance,mean_first_time_factor")
$roleGroups = @($rows | Group-Object role | Sort-Object Name)
foreach ($group in $roleGroups) {
    $items = @($group.Group)
    $players = @($items | Select-Object -ExpandProperty player_id -Unique)
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8}" -f
        $group.Name, $items.Count, $players.Count,
        (Get-Mean $items "poise").ToString("0.0000", $culture),
        (Get-Mean $items "poise_sprinting").ToString("0.0000", $culture),
        (Get-Mean $items "poise_stretched").ToString("0.0000", $culture),
        (Get-Mean $items "poise_stretch_factor").ToString("0.0000", $culture),
        (Get-Mean $items "physical_balance").ToString("0.0000", $culture),
        (Get-Mean $items "first_time_factor").ToString("0.0000", $culture)))
}
$report.Add("")
$report.Add("PLAYER_POISE_SAMPLE_LEADERS")
$report.Add("player_id,player_name,role,samples,finishing,long_shots,dribbling,positioning,decisions,composure,pace,mean_poise,mean_sprinting,mean_stretched,mean_physical_balance,mean_first_time_factor")
$playerGroups = @($rows | Group-Object player_id | Sort-Object @{Expression={$_.Count};Descending=$true}, Name | Select-Object -First 25)
foreach ($group in $playerGroups) {
    $items = @($group.Group)
    $roles = @($items | Select-Object -ExpandProperty role -Unique)
    $first = $items[0]
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11},{12},{13},{14},{15},{16}" -f
        $group.Name, $first.player_name, ($roles -join "+"), $items.Count,
        $first.source_finishing, $first.source_long_shots, $first.source_dribbling,
        $first.source_positioning, $first.source_decisions, $first.source_composure, $first.source_pace,
        (Get-Mean $items "poise").ToString("0.0000", $culture),
        (Get-Mean $items "poise_sprinting").ToString("0.0000", $culture),
        (Get-Mean $items "poise_stretched").ToString("0.0000", $culture),
        (Get-Mean $items "physical_balance").ToString("0.0000", $culture),
        (Get-Mean $items "first_time_factor").ToString("0.0000", $culture)))
}

$report.Add("")
$report.Add("DISTANCE_BAND_POISE_MEANS")
$report.Add("band,samples,mean_poise,mean_sprinting,mean_stretched,mean_stretch_factor,mean_physical_balance,mean_first_time_input,mean_first_time_factor,mean_poise_delta")
foreach ($band in $bands) {
    $items = @($rows | Where-Object { $_.distance -ge $band.min -and $_.distance -lt $band.max })
    if ($items.Count -eq 0) { continue }
    $report.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9}" -f
        $band.name, $items.Count,
        (Get-Mean $items "poise").ToString("0.0000", $culture),
        (Get-Mean $items "poise_sprinting").ToString("0.0000", $culture),
        (Get-Mean $items "poise_stretched").ToString("0.0000", $culture),
        (Get-Mean $items "poise_stretch_factor").ToString("0.0000", $culture),
        (Get-Mean $items "physical_balance").ToString("0.0000", $culture),
        (Get-Mean $items "first_time_cost_input").ToString("0.0000", $culture),
        (Get-Mean $items "first_time_factor").ToString("0.0000", $culture),
        (Get-Mean $items "poise_delta").ToString("0.000000", $culture)))
}

$report.Add("")
$report.Add("IMPACT_COUNTS")
$report.Add(("sprinting_gt_0_50={0}" -f @($rows | Where-Object { $_.poise_sprinting -gt 0.50 }).Count))
$report.Add(("stretched_gt_0_50={0}" -f @($rows | Where-Object { $_.poise_stretched -gt 0.50 }).Count))
$report.Add(("first_time_input_gt_0_50={0}" -f @($rows | Where-Object { $_.first_time_cost_input -gt 0.50 }).Count))
$report.Add(("first_time_input_gt_0_25={0}" -f @($rows | Where-Object { $_.first_time_cost_input -gt 0.25 }).Count))
$report.Add(("poise_reconstruction_abs_delta_gt_0_0001={0}" -f @($rows | Where-Object { [math]::Abs($_.poise_delta) -gt 0.0001 }).Count))
$report.Add("")
$report.Add("INTERPRETATION")
$report.Add("poise_stretched is sprinting multiplied by (1 - body_control); poise_stretch_factor is its exact penalty multiplier.")
$report.Add("first_time_cost_input is the unsettled-reception value; first_time_factor is its exact penalty multiplier.")
$report.Add("physical_balance and balance_factor describe the skill-derived baseline, not a live movement penalty.")
$report.Add("These are sampled final-Hold snapshots, not all opportunities or a causal estimate of extra shots.")
$report.Add("ANALYSIS=PASS")

$outPath = Join-Path $logRoot "shot_hold_poise_decomposition.txt"
[System.IO.File]::WriteAllLines($outPath, $report, (New-Object System.Text.UTF8Encoding($false)))
$report | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Poise decomposition report: $outPath"

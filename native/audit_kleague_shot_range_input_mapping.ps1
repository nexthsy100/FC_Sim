[CmdletBinding()]
param(
    [string]$RepoRoot = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $scriptFile = $MyInvocation.MyCommand.Path
    if (-not [string]::IsNullOrWhiteSpace($scriptFile)) {
        $scriptDirectory = Split-Path -Parent $scriptFile
        $RepoRoot = Split-Path -Parent $scriptDirectory
    } else {
        $RepoRoot = (Get-Location).Path
    }
}
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path

$databasePath = Join-Path $RepoRoot "data\k_league_2027\runtime_players.json"
$nativePath = Join-Path $RepoRoot "native\src\lib.rs"
$rangeSourcePath = Join-Path $RepoRoot "vendor\open-football\src\core\src\match\engine\player\strategies\shared\players\ops\attacking\forward_shot_decision.rs"
$outputPath = Join-Path $RepoRoot "Log\shot_hold_player_range_mapping_audit.txt"

foreach ($path in @($databasePath, $nativePath, $rangeSourcePath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required source file not found: $path"
    }
}

$nativeSource = Get-Content -LiteralPath $nativePath -Raw
$rangeSource = Get-Content -LiteralPath $rangeSourcePath -Raw

$sourceChecks = [ordered]@{
    "FM 1..99 to Open Football 1..20 scale" = $nativeSource.Contains("1.0 + (raw.clamp(1.0, 99.0) as f32 - 1.0) * (19.0 / 98.0)")
    "long_shots source mapping" = $nativeSource.Contains('t.long_shots = fm_skill_from_group(player, "technical", "long_shots");')
    "technique source mapping" = $nativeSource.Contains('t.technique = fm_skill_from_group(player, "technical", "technique");')
    "strength source mapping" = $nativeSource.Contains('p.strength = fm_skill_from_group(player, "physical", "strength");')
    "range uses effective long_shots" = $rangeSource.Contains("sc::n(sc::eff(ctx.player, tech, |p| p.skills.technical.long_shots)) * 0.45")
    "range uses effective technique" = $rangeSource.Contains("sc::n(sc::eff(ctx.player, tech, |p| p.skills.technical.technique)) * 0.30")
    "range uses direct normalized strength" = $rangeSource.Contains("(ctx.player.skills.physical.strength / 20.0).clamp(0.0, 1.0) * 0.25")
    "range base and multiplier" = $rangeSource.Contains("200.0 + power * 190.0")
}

$failedChecks = @($sourceChecks.GetEnumerator() | Where-Object { -not $_.Value })
if ($failedChecks.Count -gt 0) {
    throw ("Source formula check failed: " + (($failedChecks | ForEach-Object { $_.Key }) -join ", "))
}

$document = Get-Content -LiteralPath $databasePath -Raw | ConvertFrom-Json
$players = @($document.players)
if ($players.Count -eq 0) {
    throw "runtime_players.json contains no players."
}

function Convert-FmSkillToOpenFootball([double]$raw) {
    return 1.0 + ([Math]::Max(1.0, [Math]::Min(99.0, $raw)) - 1.0) * (19.0 / 98.0)
}

$records = New-Object System.Collections.ArrayList
$missing = New-Object System.Collections.ArrayList
$invalid = New-Object System.Collections.ArrayList

foreach ($player in $players) {
    $name = [string]$player.name
    $id = [string]$player.player_id
    $position = [string]$player.position
    $source = $player.source_attributes

    if ($null -eq $source -or $null -eq $source.technical -or $null -eq $source.physical) {
        $missing.Add("$name ($id): source_attributes technical/physical missing")
        continue
    }

    $longShotsRaw = $source.technical.long_shots
    $techniqueRaw = $source.technical.technique
    $strengthRaw = $source.physical.strength

    if ($null -eq $longShotsRaw -or $null -eq $techniqueRaw -or $null -eq $strengthRaw) {
        $missing.Add("$name ($id): one or more range inputs missing")
        continue
    }

    foreach ($entry in @(
        @{ Key = "long_shots"; Value = [double]$longShotsRaw },
        @{ Key = "technique"; Value = [double]$techniqueRaw },
        @{ Key = "strength"; Value = [double]$strengthRaw }
    )) {
        if ($entry.Value -lt 1.0 -or $entry.Value -gt 99.0) {
            $invalid.Add("$name ($id): $($entry.Key)=$($entry.Value) outside 1..99")
        }
    }

    $longShotsMapped = Convert-FmSkillToOpenFootball ([double]$longShotsRaw)
    $techniqueMapped = Convert-FmSkillToOpenFootball ([double]$techniqueRaw)
    $strengthMapped = Convert-FmSkillToOpenFootball ([double]$strengthRaw)

    # Baseline only: no match-time fatigue, crowd, settling, form, or injury modifiers.
    # This is a mapping audit, not a reconstruction of a live MatchPlayer's effective skills.
    $power = (
        ($longShotsMapped / 20.0) * 0.45 +
        ($techniqueMapped / 20.0) * 0.30 +
        [Math]::Max(0.0, [Math]::Min(1.0, $strengthMapped / 20.0)) * 0.25
    )
    $range = 200.0 + $power * 190.0
    $comfortable = $range * 0.45

    [void]$records.Add([pscustomobject]@{
        Player = $name
        PlayerId = $id
        Position = $position
        LongShotsRaw = [double]$longShotsRaw
        LongShotsMapped = $longShotsMapped
        TechniqueRaw = [double]$techniqueRaw
        TechniqueMapped = $techniqueMapped
        StrengthRaw = [double]$strengthRaw
        StrengthMapped = $strengthMapped
        BaselineRangeUnits = $range
        BaselineComfortableUnits = $comfortable
    })
}

if ($missing.Count -gt 0 -or $invalid.Count -gt 0) {
    $details = @()
    $details += $missing
    $details += $invalid
    throw ("Player input validation failed:" + [Environment]::NewLine + ($details -join [Environment]::NewLine))
}

function Get-Percentile([double[]]$values, [double]$percentile) {
    if ($values.Count -eq 0) { return 0.0 }
    $sorted = @($values | Sort-Object)
    $index = [int][Math]::Floor(($sorted.Count - 1) * $percentile)
    return [double]$sorted[$index]
}

function Add-SummaryLine([System.Collections.ArrayList]$target, [string]$label, [object[]]$items) {
    $rangeValues = @($items | ForEach-Object { [double]$_.BaselineRangeUnits })
    $comfortableValues = @($items | ForEach-Object { [double]$_.BaselineComfortableUnits })
    $lsValues = @($items | ForEach-Object { [double]$_.LongShotsRaw })
    $techValues = @($items | ForEach-Object { [double]$_.TechniqueRaw })
    $strengthValues = @($items | ForEach-Object { [double]$_.StrengthRaw })

    if ($items.Count -eq 0) { return }
    [void]$target.Add(("{0},n={1},range_min={2:N2},range_p25={3:N2},range_median={4:N2},range_p75={5:N2},range_max={6:N2},comfortable_mean={7:N2},long_shots_raw_mean={8:N2},technique_raw_mean={9:N2},strength_raw_mean={10:N2}" -f
        $label, $items.Count,
        (Get-Percentile $rangeValues 0.0),
        (Get-Percentile $rangeValues 0.25),
        (Get-Percentile $rangeValues 0.50),
        (Get-Percentile $rangeValues 0.75),
        (Get-Percentile $rangeValues 1.0),
        (($comfortableValues | Measure-Object -Average).Average),
        (($lsValues | Measure-Object -Average).Average),
        (($techValues | Measure-Object -Average).Average),
        (($strengthValues | Measure-Object -Average).Average)))
}

$report = New-Object System.Collections.ArrayList
[void]$report.Add("FC_Sim K League Player Shot-Range Input Mapping Audit")
[void]$report.Add("Read-only audit of runtime_players.json, native FM-to-Open-Football mapping, and Open Football StrikingRange source.")
[void]$report.Add("Baseline range is descriptive only: effective-skill match modifiers are not applied to the runtime DB values.")
[void]$report.Add("Formula: mapped_skill=1+(FM_raw-1)*(19/98); power=(long_shots/20*0.45)+(technique/20*0.30)+(strength/20*0.25); range=200+power*190; comfortable=range*0.45.")
[void]$report.Add("Important source distinction: long_shots and technique use EffectiveSkill(technical); strength is read directly from MatchPlayer.skills.physical.strength / 20.")
[void]$report.Add("")
[void]$report.Add(("PLAYER_COUNTS total={0} complete_range_inputs={1} missing={2} invalid={3}" -f $players.Count, $records.Count, $missing.Count, $invalid.Count))
[void]$report.Add("")
[void]$report.Add("SOURCE_CHECKS")
foreach ($check in $sourceChecks.GetEnumerator()) {
    [void]$report.Add(("{0}={1}" -f $check.Key, $(if ($check.Value) { "PASS" } else { "FAIL" })))
}
[void]$report.Add("")
[void]$report.Add("OVERALL_BASELINE")
Add-SummaryLine $report "ALL" @($records)
[void]$report.Add("")
[void]$report.Add("POSITION_BASELINE")
foreach ($position in @("GK", "DF", "MF", "FW", "OTHER")) {
    $subset = @($records | Where-Object {
        if ($position -eq "OTHER") { $_.Position -notin @("GK", "DF", "MF", "FW") }
        else { $_.Position -eq $position }
    })
    Add-SummaryLine $report $position $subset
}
[void]$report.Add("")
[void]$report.Add("PLAYER_DETAIL")
[void]$report.Add("player_id,player,position,long_shots_raw,long_shots_mapped,technique_raw,technique_mapped,strength_raw,strength_mapped,baseline_range_u,baseline_comfortable_u")
foreach ($item in $records | Sort-Object Position, Player) {
    [void]$report.Add(("{0},{1},{2},{3:N2},{4:N4},{5:N2},{6:N4},{7:N2},{8:N4},{9:N2},{10:N2}" -f
        $item.PlayerId, $item.Player, $item.Position,
        $item.LongShotsRaw, $item.LongShotsMapped,
        $item.TechniqueRaw, $item.TechniqueMapped,
        $item.StrengthRaw, $item.StrengthMapped,
        $item.BaselineRangeUnits, $item.BaselineComfortableUnits))
}
[void]$report.Add("")
[void]$report.Add("INTERPRETATION_GUARDRAILS")
[void]$report.Add("This report validates the source mapping and baseline range implied by the static K League database; it does not prove which players appeared in a given match.")
[void]$report.Add("The baseline does not reproduce live EffectiveSkill modifiers (condition, minute/category, crowd arousal, settling, form, or injury handicap) applied to long_shots and technique.")
[void]$report.Add("Strength is intentionally not routed through EffectiveSkill in the inspected StrikingRange source; do not infer a mapping defect from this difference alone.")
[void]$report.Add("No player data, attributes, shot logic, or thresholds are changed.")
[void]$report.Add("AUDIT=PASS")

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $outputPath) | Out-Null
Set-Content -LiteralPath $outputPath -Value $report -Encoding UTF8
Write-Host "PASS: audited $($records.Count) players."
Write-Host "Report: $outputPath"

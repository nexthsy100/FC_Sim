[CmdletBinding()]
param([string]$RepoRoot = "")

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $candidate = (Get-Location).Path
    while (-not [string]::IsNullOrWhiteSpace($candidate)) {
        if ((Test-Path (Join-Path $candidate "project.godot")) -and
            (Test-Path (Join-Path $candidate "data\k_league_2027\runtime_players.json"))) {
            $RepoRoot = $candidate
            break
        }
        $parent = Split-Path -Parent $candidate
        if ($parent -eq $candidate) { break }
        $candidate = $parent
    }
}
if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    throw "Could not locate FC_Sim root. Run from the repository or pass -RepoRoot."
}
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path

$dbPath = Join-Path $RepoRoot "data\k_league_2027\runtime_players.json"
$nativePath = Join-Path $RepoRoot "native\src\lib.rs"
$rangePath = Join-Path $RepoRoot "vendor\open-football\src\core\src\match\engine\player\strategies\shared\players\ops\attacking\forward_shot_decision.rs"
$outPath = Join-Path $RepoRoot "Log\shot_hold_player_attribute_provenance_audit.txt"
foreach ($p in @($dbPath, $nativePath, $rangePath)) {
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "Required file missing: $p" }
}

$db = Get-Content -LiteralPath $dbPath -Raw | ConvertFrom-Json
$players = @($db.players)
if ($players.Count -eq 0) { throw "No runtime players found." }

$native = Get-Content -LiteralPath $nativePath -Raw
$rangeSource = Get-Content -LiteralPath $rangePath -Raw
$checks = [ordered]@{
    "long_shots mapped from source_attributes.technical" = $native.Contains('t.long_shots = fm_skill_from_group(player, "technical", "long_shots");')
    "technique mapped from source_attributes.technical" = $native.Contains('t.technique = fm_skill_from_group(player, "technical", "technique");')
    "strength mapped from source_attributes.physical" = $native.Contains('p.strength = fm_skill_from_group(player, "physical", "strength");')
    "source_attributes used by runtime player builder" = $native.Contains('if row.get("source_attributes").is_some()')
    "striking range uses long_shots effective skill" = $rangeSource.Contains('sc::eff(ctx.player, tech, |p| p.skills.technical.long_shots)')
    "striking range uses technique effective skill" = $rangeSource.Contains('sc::eff(ctx.player, tech, |p| p.skills.technical.technique)')
    "striking range uses direct strength skill" = $rangeSource.Contains('ctx.player.skills.physical.strength / 20.0')
}
$failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value })
if ($failed.Count -gt 0) { throw ("Source mapping checks failed: " + (($failed | ForEach-Object { $_.Key }) -join "; ")) }

$records = @()
$unknown = @()
foreach ($p in $players) {
    $status = [string]$p.attribute_verification_status
    if ([string]::IsNullOrWhiteSpace($status)) { $status = "MISSING_STATUS" }
    switch -Regex ($status) {
        '^PROFILE_OPENED_ATTRIBUTES_READ$' { $class = "DIRECT_PROFILE_READ"; break }
        '^ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES$' { $class = "POSITION_AVERAGE_ESTIMATE"; break }
        '^ESTIMATED_FROM_POSITION_GROUP_MEAN$' { $class = "POSITION_GROUP_MEAN_ESTIMATE"; break }
        default { $class = "UNKNOWN_OR_UNVERIFIED"; $unknown += "$($p.player_id),$($p.name),$status" }
    }

    $sa = $p.source_attributes
    $ls = [double]$sa.technical.long_shots
    $tech = [double]$sa.technical.technique
    $str = [double]$sa.physical.strength
    foreach ($v in @($ls,$tech,$str)) {
        if ($v -lt 1 -or $v -gt 99) { throw "Out-of-range shot input for $($p.player_id): $v" }
    }
    $map = { param([double]$x) 1.0 + ($x - 1.0) * (19.0 / 98.0) }
    $lm = & $map $ls
    $tm = & $map $tech
    $sm = & $map $str
    $power = (($lm / 20.0) * 0.45) + (($tm / 20.0) * 0.30) + (($sm / 20.0) * 0.25)
    $range = 200.0 + ($power * 190.0)

    $records += [pscustomobject]@{
        PlayerId = [string]$p.player_id
        Name = [string]$p.name
        Club = [string]$p.club_id
        Position = [string]$p.position
        Status = $status
        ProvenanceClass = $class
        AttributeSource = [string]$p.attribute_source
        ProfileUrl = [string]$p.fm_profile_url
        LongShots = $ls
        Technique = $tech
        Strength = $str
        BaselineRangeUnits = $range
    }
}

$lines = @()
$lines += "FC_Sim K League Player Attribute Provenance and Shot-Range Impact Audit"
$lines += "Read-only: no database, mapping, gameplay, or shot-decision values changed."
$lines += "Input: data/k_league_2027/runtime_players.json; native/src/lib.rs; Open Football forward_shot_decision.rs"
$lines += ""
$lines += ("TOTAL players={0} distinct_ids={1} unique_status_classes={2}" -f $records.Count, (@($records.PlayerId | Sort-Object -Unique).Count), (@($records.ProvenanceClass | Sort-Object -Unique).Count))
$lines += ""
$lines += "SOURCE_MAPPING_CHECKS"
foreach ($k in $checks.Keys) { $lines += ("{0}={1}" -f $k, $(if ($checks[$k]) { "PASS" } else { "FAIL" })) }
$lines += ""
$lines += "PROVENANCE_COUNTS"
foreach ($g in ($records | Group-Object ProvenanceClass | Sort-Object Name)) {
    $pct = 100.0 * $g.Count / $records.Count
    $lines += ("{0},count={1},pct={2:N1}" -f $g.Name, $g.Count, $pct)
}
$lines += ""
$lines += "POSITION_BY_PROVENANCE"
foreach ($pos in @("GK","DF","MF","FW","OTHER")) {
    $subset = @($records | Where-Object { if ($pos -eq "OTHER") { $_.Position -notin @("GK","DF","MF","FW") } else { $_.Position -eq $pos } })
    foreach ($g in ($subset | Group-Object ProvenanceClass | Sort-Object Name)) {
        $lines += ("{0},{1},count={2}" -f $pos,$g.Name,$g.Count)
    }
}
$lines += ""
$lines += "SHOT_RANGE_BY_PROVENANCE"
foreach ($g in ($records | Group-Object ProvenanceClass | Sort-Object Name)) {
    $vals = @($g.Group | ForEach-Object { [double]$_.BaselineRangeUnits } | Sort-Object)
    $mean = ($vals | Measure-Object -Average).Average
    $median = $vals[[int][Math]::Floor(($vals.Count - 1) / 2)]
    $lines += ("{0},n={1},mean_range={2:N2},median_range={3:N2},min={4:N2},max={5:N2}" -f $g.Name,$g.Count,$mean,$median,$vals[0],$vals[-1])
}
$lines += ""
$lines += "ESTIMATED_OR_UNKNOWN_PLAYERS"
$lines += "player_id,name,club,position,status,attribute_source,profile_url,long_shots,technique,strength,baseline_range_units"
foreach ($r in ($records | Where-Object { $_.ProvenanceClass -ne "DIRECT_PROFILE_READ" } | Sort-Object Club,Position,Name)) {
    $lines += ('"{0}","{1}","{2}","{3}","{4}","{5}","{6}",{7},{8},{9},{10:N2}' -f $r.PlayerId,$r.Name,$r.Club,$r.Position,$r.Status,$r.AttributeSource,$r.ProfileUrl,$r.LongShots,$r.Technique,$r.Strength,$r.BaselineRangeUnits)
}
$lines += ""
$lines += "UNKNOWN_STATUS_COUNT=$($unknown.Count)"
$lines += "INTERPRETATION"
$lines += "A profile URL or squad-list mention does not prove that the three attributes were read from that profile."
$lines += "POSITION_AVERAGE_ESTIMATE and POSITION_GROUP_MEAN_ESTIMATE are not verified individual player attributes."
$lines += "The baseline range comparison is descriptive; it does not prove match-time use or explain shot frequency by itself."
$lines += "Runtime native mapping currently consumes source_attributes without branching on attribute_verification_status."
$lines += "No automatic replacement or exclusion of estimated players is performed."
$lines += "AUDIT=PASS"

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $outPath) | Out-Null
Set-Content -LiteralPath $outPath -Value $lines -Encoding UTF8
Write-Host "Created: $outPath"
Write-Host ("Players: {0}; unknown provenance: {1}" -f $records.Count,$unknown.Count)
Write-Host "AUDIT=PASS"

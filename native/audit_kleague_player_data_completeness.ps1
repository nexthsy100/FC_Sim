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
$outPath = Join-Path $RepoRoot "Log\kleague_player_data_completeness_audit.txt"
if (-not (Test-Path -LiteralPath $dbPath -PathType Leaf)) { throw "Runtime database missing: $dbPath" }

$db = Get-Content -LiteralPath $dbPath -Raw | ConvertFrom-Json
$allPlayers = @($db.players)
$realPlayers = @($allPlayers | Where-Object { $_.is_real_player -ne $false })
$syntheticPlayers = @($allPlayers | Where-Object { $_.is_real_player -eq $false })
if ($realPlayers.Count -ne 693) { throw "Expected 693 real players; found $($realPlayers.Count)." }
if ($syntheticPlayers.Count -ne 22) { throw "Expected 22 synthetic placeholders; found $($syntheticPlayers.Count)." }
if (@($realPlayers.player_id | Sort-Object -Unique).Count -ne $realPlayers.Count) { throw "Duplicate real player IDs detected." }

function Test-FieldPresent {
    param($Player, [string]$Field)
    $value = $Player.$Field
    if ($null -eq $value) { return $false }
    if ($value -is [string] -and [string]::IsNullOrWhiteSpace($value)) { return $false }
    return $true
}

$fields = @(
    [pscustomobject]@{ Key = "official_player_id"; Label = "official_player_id" },
    [pscustomobject]@{ Key = "official_profile_url"; Label = "official_profile_url" },
    [pscustomobject]@{ Key = "birth_date"; Label = "birth_date" },
    [pscustomobject]@{ Key = "height_cm"; Label = "height_cm" },
    [pscustomobject]@{ Key = "weight_kg"; Label = "weight_kg" },
    [pscustomobject]@{ Key = "official_nationality_ko"; Label = "official_nationality_ko" }
)

$rows = @()
foreach ($p in $realPlayers) {
    $missing = @()
    foreach ($f in $fields) {
        if (-not (Test-FieldPresent -Player $p -Field $f.Key)) { $missing += $f.Key }
    }
    $status = [string]$p.attribute_verification_status
    if ($status -eq "PROFILE_OPENED_ATTRIBUTES_READ") {
        $provenance = "DIRECT_PROFILE_READ"
    } elseif ($status -eq "ATTRIBUTES_ESTIMATED_FROM_POSITION_AVERAGES") {
        $provenance = "POSITION_AVERAGE_ESTIMATE"
    } else {
        $provenance = "UNKNOWN_OR_OTHER"
    }
    $rows += [pscustomobject]@{
        PlayerId = [string]$p.player_id
        Name = [string]$p.name
        ClubId = [string]$p.club_id
        Position = [string]$p.position
        Provenance = $provenance
        MissingFields = $missing
        MissingCount = $missing.Count
    }
}

$lines = @()
$lines += "FC_Sim K League Real Player Data Completeness Audit"
$lines += "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
$lines += "Read-only: runtime database and match behavior are not modified."
$lines += "Synthetic placeholders are counted separately and excluded from real-player completeness rates."
$lines += ""
$lines += "TOTALS all=$($allPlayers.Count) real=$($realPlayers.Count) synthetic=$($syntheticPlayers.Count) clubs=$(@($realPlayers.ClubId | Sort-Object -Unique).Count)"
$lines += ""
$lines += "FIELD_COMPLETENESS"
foreach ($f in $fields) {
    $present = @($realPlayers | Where-Object { Test-FieldPresent -Player $_ -Field $f.Key }).Count
    $missing = $realPlayers.Count - $present
    $pct = 100.0 * $present / $realPlayers.Count
    $lines += ("{0},present={1},missing={2},coverage_pct={3:N1}" -f $f.Label,$present,$missing,$pct)
}
$lines += ""
$lines += "ATTRIBUTE_PROVENANCE"
foreach ($g in ($rows | Group-Object Provenance | Sort-Object Name)) {
    $pct = 100.0 * $g.Count / $realPlayers.Count
    $lines += ("{0},count={1},pct={2:N1}" -f $g.Name,$g.Count,$pct)
}
$lines += ""
$lines += "CLUB_COMPLETENESS_AND_PROVENANCE"
$lines += "club_id,real_players,direct_profile_read,position_average_estimate,unknown_or_other,missing_birth_date,missing_height_cm,missing_weight_kg,missing_official_player_id"
foreach ($club in ($rows | Group-Object ClubId | Sort-Object Name)) {
    $items = @($club.Group)
    $lines += ('"{0}",{1},{2},{3},{4},{5},{6},{7},{8}' -f
        $club.Name,$items.Count,
        @($items | Where-Object { $_.Provenance -eq "DIRECT_PROFILE_READ" }).Count,
        @($items | Where-Object { $_.Provenance -eq "POSITION_AVERAGE_ESTIMATE" }).Count,
        @($items | Where-Object { $_.Provenance -eq "UNKNOWN_OR_OTHER" }).Count,
        @($items | Where-Object { $_.MissingFields -contains "birth_date" }).Count,
        @($items | Where-Object { $_.MissingFields -contains "height_cm" }).Count,
        @($items | Where-Object { $_.MissingFields -contains "weight_kg" }).Count,
        @($items | Where-Object { $_.MissingFields -contains "official_player_id" }).Count)
}
$lines += ""
$lines += "REAL_PLAYERS_WITH_MISSING_METADATA"
$lines += "player_id,name,club_id,position,provenance,missing_fields"
foreach ($r in ($rows | Where-Object { $_.MissingCount -gt 0 } | Sort-Object ClubId,Position,Name)) {
    $lines += ('"{0}","{1}","{2}","{3}","{4}","{5}"' -f
        $r.PlayerId,$r.Name,$r.ClubId,$r.Position,$r.Provenance,($r.MissingFields -join ";"))
}
$lines += ""
$lines += "INTERPRETATION"
$lines += "Missing metadata is a data-collection backlog, not proof that the player record is invalid."
$lines += "Estimated attribute provenance is not an individual profile verification."
$lines += "No player is deleted, excluded from a match squad, or assigned invented biographical values."
$lines += "AUDIT=PASS"

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $outPath) | Out-Null
Set-Content -LiteralPath $outPath -Value $lines -Encoding UTF8
Write-Host "Created: $outPath"
Write-Host ("Real players: {0}; synthetic placeholders: {1}" -f $realPlayers.Count,$syntheticPlayers.Count)
Write-Host "AUDIT=PASS"

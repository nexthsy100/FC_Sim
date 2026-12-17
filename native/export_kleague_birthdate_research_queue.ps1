[CmdletBinding()]
param(
    [string]$RepoRoot = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $candidate = (Get-Location).Path
    while (-not [string]::IsNullOrWhiteSpace($candidate)) {
        if ((Test-Path -LiteralPath (Join-Path $candidate "project.godot")) -and
            (Test-Path -LiteralPath (Join-Path $candidate "data\k_league_2027\fm27_korea_league_players.csv"))) {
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

$csvPath = Join-Path $RepoRoot "data\k_league_2027\fm27_korea_league_players.csv"
$logDir = Join-Path $RepoRoot "Log"
$queuePath = Join-Path $logDir "kleague_birthdate_research_queue.csv"
$summaryPath = Join-Path $logDir "kleague_birthdate_research_queue.txt"

if (-not (Test-Path -LiteralPath $csvPath -PathType Leaf)) {
    throw "Master player CSV not found: $csvPath"
}

$players = @(Import-Csv -LiteralPath $csvPath -Encoding UTF8)
if ($players.Count -ne 693) {
    throw "Expected 693 real-player master CSV rows; found $($players.Count). No output written."
}

$requiredColumns = @(
    "player_id", "name", "club_id", "club_name", "positions", "birth_date",
    "official_player_id", "official_profile_url", "official_roster_url",
    "official_metadata_source", "official_metadata_checked_at", "source",
    "verification_status"
)
$headers = @($players[0].PSObject.Properties.Name)
$missingColumns = @($requiredColumns | Where-Object { $_ -notin $headers })
if ($missingColumns.Count -gt 0) {
    throw "Master CSV is missing required columns: $($missingColumns -join ', ')"
}

$duplicateIds = @($players | Group-Object player_id | Where-Object { $_.Count -gt 1 })
if ($duplicateIds.Count -gt 0) {
    throw "Duplicate player_id values found: $(($duplicateIds | ForEach-Object Name) -join ', ')"
}

function Is-Present([object]$Value) {
    return -not [string]::IsNullOrWhiteSpace([string]$Value)
}

function Is-ValidBirthDate([string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    $parsed = [datetime]::MinValue
    $formats = @("yyyy-MM-dd", "yyyy/MM/dd", "yyyy.MM.dd")
    return [datetime]::TryParseExact(
        $Value.Trim(),
        $formats,
        [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None,
        [ref]$parsed
    )
}

$queue = @()
$invalidBirthDates = @()
foreach ($p in $players) {
    $birthDate = [string]$p.birth_date
    if (Is-ValidBirthDate $birthDate) { continue }

    $hasProfile = Is-Present $p.official_profile_url
    $hasOfficialId = Is-Present $p.official_player_id
    $hasRoster = Is-Present $p.official_roster_url

    if (Is-Present $birthDate) {
        $invalidBirthDates += [pscustomobject]@{
            player_id = $p.player_id
            name = $p.name
            birth_date_value = $birthDate
        }
    }

    if ($hasProfile -and $hasOfficialId) {
        $lookupStatus = "OFFICIAL_PROFILE_URL_AND_ID_AVAILABLE"
        $priority = "P1_PROFILE_LOOKUP"
    } elseif ($hasProfile) {
        $lookupStatus = "PROFILE_URL_AVAILABLE_ID_MISSING"
        $priority = "P2_VERIFY_PROFILE_IDENTITY"
    } elseif ($hasRoster) {
        $lookupStatus = "ROSTER_URL_ONLY_PROFILE_LOOKUP_REQUIRED"
        $priority = "P3_FIND_PLAYER_PROFILE"
    } else {
        $lookupStatus = "NO_OFFICIAL_URL_MANUAL_RESEARCH_REQUIRED"
        $priority = "P4_MANUAL_SOURCE_RESEARCH"
    }

    $queue += [pscustomobject]@{
        priority = $priority
        lookup_status = $lookupStatus
        player_id = [string]$p.player_id
        player_name = [string]$p.name
        korean_name = [string]$p.display_name_ko
        club_id = [string]$p.club_id
        club_name = [string]$p.club_name
        positions = [string]$p.positions
        birth_date_current = $birthDate
        official_player_id = [string]$p.official_player_id
        official_profile_url = [string]$p.official_profile_url
        official_roster_url = [string]$p.official_roster_url
        official_metadata_source = [string]$p.official_metadata_source
        official_metadata_checked_at = [string]$p.official_metadata_checked_at
        attribute_source = [string]$p.source
        attribute_verification_status = [string]$p.verification_status
        research_result = ""
        research_source_url = ""
        research_checked_at = ""
        reviewer_note = ""
    }
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$queue | Sort-Object priority, club_name, positions, player_name |
    Export-Csv -LiteralPath $queuePath -NoTypeInformation -Encoding UTF8

$validCount = @($players | Where-Object { Is-ValidBirthDate ([string]$_.birth_date) }).Count
$missingCount = $players.Count - $validCount
$priorityCounts = @($queue | Group-Object priority | Sort-Object Name)
$clubCounts = @($queue | Group-Object club_id | Sort-Object Name)

$lines = @()
$lines += "FC_Sim K League Official Birth-Date Research Queue"
$lines += "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
$lines += "Source: data/k_league_2027/fm27_korea_league_players.csv"
$lines += "Read-only: no player data, runtime database, attributes, or match logic modified."
$lines += ""
$lines += "TOTALS real_players=$($players.Count) valid_birth_dates=$validCount missing_or_invalid_birth_dates=$missingCount"
$lines += "QUEUE_ROWS=$($queue.Count)"
$lines += ""
$lines += "PRIORITY_COUNTS"
foreach ($g in $priorityCounts) {
    $lines += ("{0}={1}" -f $g.Name, $g.Count)
}
$lines += ""
$lines += "MISSING_BY_CLUB"
foreach ($g in $clubCounts) {
    $lines += ("{0}={1}" -f $g.Name, $g.Count)
}
$lines += ""
$lines += "INVALID_NONEMPTY_BIRTH_DATES=$($invalidBirthDates.Count)"
foreach ($item in $invalidBirthDates) {
    $lines += ("INVALID,{0},{1},{2}" -f $item.player_id, $item.name, $item.birth_date_value)
}
$lines += ""
$lines += "QUEUE_CSV=$queuePath"
$lines += "AUDIT=PASS"

Set-Content -LiteralPath $summaryPath -Value $lines -Encoding UTF8
Write-Host "Created: $queuePath"
Write-Host "Created: $summaryPath"
Write-Host ("Real players={0}; valid birth dates={1}; missing/invalid={2}" -f $players.Count, $validCount, $missingCount)
Write-Host "AUDIT=PASS"

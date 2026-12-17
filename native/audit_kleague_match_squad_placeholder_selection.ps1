[CmdletBinding()]
param(
    [string]$RepoRoot = (Get-Location).Path
)

$ErrorActionPreference = "Stop"
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)
$DataDir = Join-Path $RepoRoot "data\k_league_2027"
$LogDir = Join-Path $RepoRoot "Log"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogPath = Join-Path $LogDir "kleague_match_squad_placeholder_selection_audit.txt"

$playersPath = Join-Path $DataDir "runtime_players.json"
$teamsPath = Join-Path $DataDir "runtime_teams.json"
foreach ($path in @($playersPath, $teamsPath)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required runtime database missing: $path"
    }
}

$playerDoc = Get-Content -LiteralPath $playersPath -Raw | ConvertFrom-Json
$teamDoc = Get-Content -LiteralPath $teamsPath -Raw | ConvertFrom-Json
$players = @($playerDoc.players)
$teams = @($teamDoc.teams)

function Get-Ability([object]$Player) {
    if ($null -eq $Player.fm_ca) { return 0.0 }
    try { return [double]$Player.fm_ca } catch { return 0.0 }
}

function Take-BestForGroup([System.Collections.ArrayList]$Roster, [string]$Group) {
    $bestIndex = -1
    $bestAbility = [double]::NegativeInfinity
    for ($i = 0; $i -lt $Roster.Count; $i++) {
        $player = $Roster[$i]
        if ([string]$player.position -ne $Group) { continue }
        $ability = Get-Ability $player
        # Rust Iterator::max_by_key selects the last item when keys are equal.
        if ($ability -ge $bestAbility) {
            $bestAbility = $ability
            $bestIndex = $i
        }
    }
    if ($bestIndex -lt 0) { return $null }
    $picked = $Roster[$bestIndex]
    $Roster.RemoveAt($bestIndex)
    return $picked
}

$slotGroups = @("GK", "DF", "DF", "DF", "DF", "MF", "MF", "MF", "MF", "FW", "FW")
$results = New-Object System.Collections.ArrayList
$totalSelected = 0
$totalSynthetic = 0
$totalXiSynthetic = 0
$totalBenchSynthetic = 0
$errors = New-Object System.Collections.ArrayList

foreach ($team in $teams) {
    $clubId = [string]$team.club_id
    $clubRoster = @($players | Where-Object { [string]$_.club_id -eq $clubId })
    $roster = New-Object System.Collections.ArrayList
    foreach ($player in $clubRoster) { [void]$roster.Add($player) }

    $starting = New-Object System.Collections.ArrayList
    foreach ($group in $slotGroups) {
        $picked = Take-BestForGroup $roster $group
        if ($null -eq $picked -and $roster.Count -gt 0) {
            $bestIndex = -1
            $bestAbility = [double]::NegativeInfinity
            for ($i = 0; $i -lt $roster.Count; $i++) {
                $ability = Get-Ability $roster[$i]
                if ($ability -ge $bestAbility) {
                    $bestAbility = $ability
                    $bestIndex = $i
                }
            }
            if ($bestIndex -ge 0) {
                $picked = $roster[$bestIndex]
                $roster.RemoveAt($bestIndex)
            }
        }
        if ($null -eq $picked) {
            [void]$errors.Add("$clubId could not fill a starting slot")
            continue
        }
        [void]$starting.Add($picked)
    }

    # The Rust implementation uses the first nine remaining runtime rows as substitutes.
    $bench = New-Object System.Collections.ArrayList
    $benchCount = [Math]::Min(9, $roster.Count)
    for ($i = 0; $i -lt $benchCount; $i++) {
        [void]$bench.Add($roster[$i])
    }

    $xiSynthetic = @($starting | Where-Object { $_.is_real_player -eq $false }).Count
    $benchSynthetic = @($bench | Where-Object { $_.is_real_player -eq $false }).Count
    $selectedCount = $starting.Count + $bench.Count
    $syntheticCount = $xiSynthetic + $benchSynthetic
    $totalSelected += $selectedCount
    $totalSynthetic += $syntheticCount
    $totalXiSynthetic += $xiSynthetic
    $totalBenchSynthetic += $benchSynthetic

    $syntheticIds = @(
        @($starting | Where-Object { $_.is_real_player -eq $false }) +
        @($bench | Where-Object { $_.is_real_player -eq $false })
    ) | ForEach-Object { [string]$_.player_id }

    [void]$results.Add([pscustomobject]@{
        ClubId = $clubId
        Team = [string]$team.name
        League = [string]$team.league
        Registered = $clubRoster.Count
        Starters = $starting.Count
        Bench = $bench.Count
        SyntheticXI = $xiSynthetic
        SyntheticBench = $benchSynthetic
        SyntheticSelected = $syntheticCount
        SyntheticPlayerIds = ($syntheticIds -join ";")
    })
}

$realCount = @($players | Where-Object { $_.is_real_player -ne $false }).Count
$syntheticCount = @($players | Where-Object { $_.is_real_player -eq $false }).Count
$checks = @(
    [pscustomobject]@{ Name = "29 clubs present"; Passed = ($teams.Count -eq 29); Detail = "teams=$($teams.Count)" },
    [pscustomobject]@{ Name = "715 runtime players"; Passed = ($players.Count -eq 715); Detail = "players=$($players.Count)" },
    [pscustomobject]@{ Name = "693 real players"; Passed = ($realCount -eq 693); Detail = "real=$realCount" },
    [pscustomobject]@{ Name = "22 synthetic placeholders"; Passed = ($syntheticCount -eq 22); Detail = "synthetic=$syntheticCount" },
    [pscustomobject]@{ Name = "580 match squad slots modeled"; Passed = ($totalSelected -eq 580); Detail = "selected=$totalSelected" },
    [pscustomobject]@{ Name = "Paju has 7 synthetic starting selections"; Passed = (($results | Where-Object { $_.ClubId -eq "PAJU_FRONTIER" }).SyntheticSelected -eq 7 -and ($results | Where-Object { $_.ClubId -eq "PAJU_FRONTIER" }).SyntheticXI -eq 7 -and ($results | Where-Object { $_.ClubId -eq "PAJU_FRONTIER" }).SyntheticBench -eq 0); Detail = "Paju expected 7 XI + 0 bench based on native selection order" },
    [pscustomobject]@{ Name = "No other club selects placeholders"; Passed = (@($results | Where-Object { $_.ClubId -ne "PAJU_FRONTIER" -and $_.SyntheticSelected -gt 0 }).Count -eq 0); Detail = "non-Paju synthetic selections must be 0" },
    [pscustomobject]@{ Name = "All teams fill 11 starters"; Passed = (@($results | Where-Object { $_.Starters -ne 11 }).Count -eq 0); Detail = "teams with non-11 XI=$(@($results | Where-Object { $_.Starters -ne 11 }).Count)" }
)

$lines = New-Object System.Collections.ArrayList
[void]$lines.Add("FC_Sim K League match squad synthetic placeholder selection audit")
[void]$lines.Add("Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
[void]$lines.Add("Method: read-only reproduction of native/src/lib.rs build_kleague_squad selection order")
[void]$lines.Add("Starting XI: GK, DFx4, MFx4, FWx2; best fm_ca within group; fallback best overall")
[void]$lines.Add("Bench: first nine remaining runtime rows, preserving database order")
[void]$lines.Add("")
[void]$lines.Add("TOTALS players=$($players.Count) real=$realCount synthetic=$syntheticCount clubs=$($teams.Count) selected=$totalSelected synthetic_selected=$totalSynthetic synthetic_xi=$totalXiSynthetic synthetic_bench=$totalBenchSynthetic")
[void]$lines.Add("")
[void]$lines.Add("CLUB_ID,TEAM,LEAGUE,REGISTERED,XI,BENCH,SYNTHETIC_XI,SYNTHETIC_BENCH,SYNTHETIC_SELECTED,SYNTHETIC_IDS")
foreach ($row in $results) {
    [void]$lines.Add(("{0},{1},{2},{3},{4},{5},{6},{7},{8},{9}" -f $row.ClubId,$row.Team,$row.League,$row.Registered,$row.Starters,$row.Bench,$row.SyntheticXI,$row.SyntheticBench,$row.SyntheticSelected,$row.SyntheticPlayerIds))
}
[void]$lines.Add("")
foreach ($check in $checks) {
    $status = if ($check.Passed) { "PASS" } else { "FAIL" }
    [void]$lines.Add("CHECK $status $($check.Name): $($check.Detail)")
}
$failed = @($checks | Where-Object { -not $_.Passed }).Count
[void]$lines.Add("RESULT=$(if ($failed -eq 0 -and $errors.Count -eq 0) { 'PASS' } else { 'FAIL' })")
if ($errors.Count -gt 0) {
    foreach ($errorText in $errors) { [void]$lines.Add("ERROR $errorText") }
}

$lines | Set-Content -LiteralPath $LogPath -Encoding UTF8
$lines | ForEach-Object { Write-Output $_ }
if ($failed -gt 0 -or $errors.Count -gt 0) { exit 1 }

[CmdletBinding()]
param(
    [string]$RepoRoot = (Get-Location).Path
)

$ErrorActionPreference = "Stop"
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)
$DataDir = Join-Path $RepoRoot "data\k_league_2027"
$NativeDir = Join-Path $RepoRoot "native"
$LogDir = Join-Path $RepoRoot "Log"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogPath = Join-Path $LogDir "kleague_match_squad_placeholder_selection_audit.txt"

$playersPath = Join-Path $DataDir "runtime_players.json"
$teamsPath = Join-Path $DataDir "runtime_teams.json"
$nativePath = Join-Path $NativeDir "src\lib.rs"
foreach ($path in @($playersPath, $teamsPath, $nativePath)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required match-squad audit input missing: $path"
    }
}

$playerDoc = Get-Content -LiteralPath $playersPath -Raw | ConvertFrom-Json
$teamDoc = Get-Content -LiteralPath $teamsPath -Raw | ConvertFrom-Json
$nativeSource = Get-Content -LiteralPath $nativePath -Raw
$players = @($playerDoc.players)
$teams = @($teamDoc.teams)

$errors = New-Object System.Collections.ArrayList
$checks = New-Object System.Collections.ArrayList
$rosterRows = New-Object System.Collections.ArrayList

$clubIds = @{}
foreach ($team in $teams) {
    $clubId = [string]$team.club_id
    if ([string]::IsNullOrWhiteSpace($clubId) -or $clubIds.ContainsKey($clubId)) {
        [void]$errors.Add("Missing or duplicate club_id in runtime_teams.json: '$clubId'")
    } else {
        $clubIds[$clubId] = $true
    }
}

$invalidFlags = @($players | Where-Object { $_.is_real_player -isnot [bool] })
$duplicatePlayerIds = @($players | Group-Object { [string]$_.player_id } | Where-Object { [string]::IsNullOrWhiteSpace($_.Name) -or $_.Count -gt 1 })
$duplicateNativeIds = @($players | Group-Object { [string]$_.native_id } | Where-Object { [string]::IsNullOrWhiteSpace($_.Name) -or $_.Count -gt 1 })
$orphanPlayers = @($players | Where-Object { -not $clubIds.ContainsKey([string]$_.club_id) })

foreach ($team in $teams) {
    $clubId = [string]$team.club_id
    $roster = @($players | Where-Object { [string]$_.club_id -eq $clubId })
    $realRoster = @($roster | Where-Object { $_.is_real_player -eq $true })
    $syntheticRoster = @($roster | Where-Object { $_.is_real_player -eq $false })
    [void]$rosterRows.Add([pscustomobject]@{
        ClubId = $clubId
        Team = [string]$team.name
        Registered = $roster.Count
        RealPlayers = $realRoster.Count
        SyntheticPlaceholders = $syntheticRoster.Count
        StartingXiEligible = ($realRoster.Count -ge 11)
    })
}

$filterCheck = $nativeSource.Contains('.get("is_real_player").and_then(|v| v.as_bool()) == Some(true)')
$selectorCheck = $nativeSource.Contains("get_enhanced_match_squad")
$startingCheck = $nativeSource.Contains("squad.main_squad.len() != 11")
$duplicateCheck = $nativeSource.Contains("selected_ids.insert(player.id)")

[void]$checks.Add([pscustomobject]@{ Name = "Native roster excludes synthetic placeholders"; Passed = $filterCheck; Detail = "build_kleague_squad requires is_real_player == true before Open Football hydration" })
[void]$checks.Add([pscustomobject]@{ Name = "Open Football owns matchday squad selection"; Passed = $selectorCheck; Detail = "native source calls Team::get_enhanced_match_squad" })
[void]$checks.Add([pscustomobject]@{ Name = "Native path enforces eleven starters"; Passed = $startingCheck; Detail = "selector result must contain exactly 11 main_squad players" })
[void]$checks.Add([pscustomobject]@{ Name = "Native path rejects duplicate selected players"; Passed = $duplicateCheck; Detail = "selected_ids guards XI and substitutes" })
[void]$checks.Add([pscustomobject]@{ Name = "Runtime club database is non-empty"; Passed = ($teams.Count -gt 0); Detail = "clubs=$($teams.Count)" })
[void]$checks.Add([pscustomobject]@{ Name = "Every player has an explicit real/synthetic flag"; Passed = ($invalidFlags.Count -eq 0); Detail = "invalid_flags=$($invalidFlags.Count)" })
[void]$checks.Add([pscustomobject]@{ Name = "Player IDs are unique"; Passed = ($duplicatePlayerIds.Count -eq 0); Detail = "duplicate_or_empty_player_ids=$($duplicatePlayerIds.Count)" })
[void]$checks.Add([pscustomobject]@{ Name = "Native IDs are unique"; Passed = ($duplicateNativeIds.Count -eq 0); Detail = "duplicate_or_empty_native_ids=$($duplicateNativeIds.Count)" })
[void]$checks.Add([pscustomobject]@{ Name = "All player rows reference a runtime club"; Passed = ($orphanPlayers.Count -eq 0); Detail = "orphan_players=$($orphanPlayers.Count)" })
$underStrength = @($rosterRows | Where-Object { -not $_.StartingXiEligible })
[void]$checks.Add([pscustomobject]@{ Name = "Every club has eleven real-player starters available"; Passed = ($underStrength.Count -eq 0); Detail = "clubs_below_11_real_players=$($underStrength.Count)" })

$realCount = @($players | Where-Object { $_.is_real_player -eq $true }).Count
$syntheticCount = @($players | Where-Object { $_.is_real_player -eq $false }).Count
$selectedForHydration = $realCount

$lines = New-Object System.Collections.ArrayList
[void]$lines.Add("FC_Sim K League match-squad source and roster audit")
[void]$lines.Add("Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
[void]$lines.Add("Mode: read-only static source/data audit; no match simulation is started")
[void]$lines.Add("Selection path: build_kleague_squad -> real-player filter -> Open Football Team::get_enhanced_match_squad")
[void]$lines.Add("Synthetic placeholders remain in the source database but are excluded before Open Football player hydration.")
[void]$lines.Add("")
[void]$lines.Add("TOTALS clubs=$($teams.Count) players=$($players.Count) real_players=$realCount synthetic_placeholders=$syntheticCount rows_hydrated_for_selection=$selectedForHydration")
[void]$lines.Add("")
[void]$lines.Add("CLUB_ID,TEAM,REGISTERED,REAL_PLAYERS,SYNTHETIC_PLACEHOLDERS,STARTING_XI_ELIGIBLE")
foreach ($row in $rosterRows) {
    [void]$lines.Add(("{0},{1},{2},{3},{4},{5}" -f $row.ClubId,$row.Team,$row.Registered,$row.RealPlayers,$row.SyntheticPlaceholders,$row.StartingXiEligible))
}
[void]$lines.Add("")
foreach ($check in $checks) {
    $status = if ($check.Passed) { "PASS" } else { "FAIL" }
    [void]$lines.Add("CHECK $status $($check.Name): $($check.Detail)")
}
foreach ($errorText in $errors) {
    [void]$lines.Add("ERROR $errorText")
}
$failed = @($checks | Where-Object { -not $_.Passed }).Count
[void]$lines.Add("RESULT=$(if ($failed -eq 0 -and $errors.Count -eq 0) { 'PASS' } else { 'FAIL' })")

$lines | Set-Content -LiteralPath $LogPath -Encoding UTF8
$lines | ForEach-Object { Write-Output $_ }
if ($failed -gt 0 -or $errors.Count -gt 0) { exit 1 }

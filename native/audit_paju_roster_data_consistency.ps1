[CmdletBinding()]
param(
    [string]$RepoRoot = (Get-Location).Path
)

$ErrorActionPreference = "Stop"
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)
$DataDir = Join-Path $RepoRoot "data\k_league_2027"
$LogDir = Join-Path $RepoRoot "Log"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogPath = Join-Path $LogDir "paju_roster_data_consistency_audit.txt"

$issues = @()
$checks = @()
function Add-Check([string]$Name, [bool]$Passed, [string]$Detail) {
    $script:checks += [pscustomobject]@{ Name = $Name; Passed = $Passed; Detail = $Detail }
    if (-not $Passed) { $script:issues += "$Name : $Detail" }
}

$csvPath = Join-Path $DataDir "fm27_korea_league_players.csv"
$stagingPath = Join-Path $DataDir "fm27_korea_league_squad_staging.json"
$runtimePath = Join-Path $DataDir "runtime_players.json"
$tempPath = Join-Path $DataDir "paju_temporary_players.json"
$archivePath = Join-Path $DataDir "retired_players_archive_ANSAN_GREENERS.json"

foreach ($path in @($csvPath, $stagingPath, $runtimePath, $tempPath, $archivePath)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Required data file missing: $path" }
}

$csv = @(Import-Csv -LiteralPath $csvPath)
$staging = Get-Content -LiteralPath $stagingPath -Raw | ConvertFrom-Json
$runtime = Get-Content -LiteralPath $runtimePath -Raw | ConvertFrom-Json
$temp = Get-Content -LiteralPath $tempPath -Raw | ConvertFrom-Json
$archive = Get-Content -LiteralPath $archivePath -Raw | ConvertFrom-Json

$retiredIds = @(
    "PAJU_FRONTIER_HO_JUN_KIM",
    "PAJU_FRONTIER_JONG_PARK_SUNG",
    "PAJU_FRONTIER_HYEOB_LEE_SANG",
    "PAJU_FRONTIER_DAE_JONG_JU",
    "PAJU_FRONTIER_CHEOL_HYUN_YUN"
)
$csvIds = @($csv | ForEach-Object { [string]$_.player_id })
$stagingPlayers = @($staging.teams | ForEach-Object { $_.players }) 
$stagingIds = @($stagingPlayers | ForEach-Object { [string]$_.player_id })
$runtimePlayers = @($runtime.players)
$runtimeIds = @($runtimePlayers | ForEach-Object { [string]$_.player_id })
$realPlayers = @($runtimePlayers | Where-Object { $_.is_real_player -ne $false })
$syntheticPlayers = @($runtimePlayers | Where-Object { $_.is_real_player -eq $false })
$pajuStaging = @($staging.teams | Where-Object { $_.club_id -eq "PAJU" } | ForEach-Object { $_.players })
$pajuRuntime = @($runtimePlayers | Where-Object { $_.club_id -eq "PAJU_FRONTIER" })
$pajuReal = @($pajuRuntime | Where-Object { $_.is_real_player -ne $false })
$pajuSynthetic = @($pajuRuntime | Where-Object { $_.is_real_player -eq $false })
$tempPlayers = @($temp.players)
$archivePlayers = @($archive.players)
$tempIds = @($tempPlayers | ForEach-Object { [string]$_.player_id })
$archiveIds = @($archivePlayers | ForEach-Object { [string]$_.player_id })

Add-Check "Master CSV active rows" ($csv.Count -eq 669) "rows=$($csv.Count), expected=669"
Add-Check "Staging active rows" ($stagingPlayers.Count -eq 669 -and $staging.summary.player_rows -eq 669) "players=$($stagingPlayers.Count), summary=$($staging.summary.player_rows), expected=669"
Add-Check "Runtime total rows" ($runtimePlayers.Count -eq 687 -and $runtime.summary.player_rows -eq 687) "players=$($runtimePlayers.Count), summary=$($runtime.summary.player_rows), expected=687"
Add-Check "Runtime real player rows" ($realPlayers.Count -eq 669 -and $runtime.summary.real_player_rows -eq 669) "real=$($realPlayers.Count), summary=$($runtime.summary.real_player_rows), expected=669"
Add-Check "Runtime synthetic placeholders" ($syntheticPlayers.Count -eq 18 -and $runtime.summary.synthetic_placeholder_rows -eq 18) "synthetic=$($syntheticPlayers.Count), summary=$($runtime.summary.synthetic_placeholder_rows), expected=18"
Add-Check "Paju staging active roster" ($pajuStaging.Count -eq 17) "players=$($pajuStaging.Count), expected=17"
Add-Check "Paju runtime real roster" ($pajuReal.Count -eq 17) "players=$($pajuReal.Count), expected=17"
Add-Check "Paju runtime temporary slots" ($pajuSynthetic.Count -eq 18) "players=$($pajuSynthetic.Count), expected=18"
Add-Check "Temporary file rows" ($tempPlayers.Count -eq 18 -and $temp.summary.player_rows -eq 18) "players=$($tempPlayers.Count), summary=$($temp.summary.player_rows), expected=18"
Add-Check "Retired archive rows" ($archivePlayers.Count -eq 5) "players=$($archivePlayers.Count), expected=5"

$missingRetiredFromArchive = @($retiredIds | Where-Object { $_ -notin $archiveIds })
$activeRetiredCsv = @($retiredIds | Where-Object { $_ -in $csvIds })
$activeRetiredStaging = @($retiredIds | Where-Object { $_ -in $stagingIds })
$activeRetiredRuntime = @($retiredIds | Where-Object { $_ -in $runtimeIds })
Add-Check "All five retired players archived" ($missingRetiredFromArchive.Count -eq 0) "missing=$($missingRetiredFromArchive -join ',')"
Add-Check "Retired players absent from active CSV" ($activeRetiredCsv.Count -eq 0) "present=$($activeRetiredCsv -join ',')"
Add-Check "Retired players absent from staging" ($activeRetiredStaging.Count -eq 0) "present=$($activeRetiredStaging -join ',')"
Add-Check "Retired players absent from runtime" ($activeRetiredRuntime.Count -eq 0) "present=$($activeRetiredRuntime -join ',')"
Add-Check "Temporary IDs unique" (@($tempIds | Select-Object -Unique).Count -eq $tempIds.Count) "unique=$(@($tempIds | Select-Object -Unique).Count), total=$($tempIds.Count)"
Add-Check "Temporary IDs match runtime" (@($tempIds | Where-Object { $_ -notin $runtimeIds }).Count -eq 0 -and @($syntheticPlayers | Where-Object { $_.player_id -notin $tempIds }).Count -eq 0) "file_ids=$($tempIds.Count), runtime_synthetic=$($syntheticPlayers.Count)"
Add-Check "Temporary players clearly marked" (@($tempPlayers | Where-Object { $_.is_real_player -ne $false -or $_.placeholder_status -ne "AWAITING_INDIVIDUAL_PLAYER_DATA" -or $_.data_source -ne "SYNTHETIC_POSITION_AVERAGE_PLACEHOLDER" }).Count -eq 0) "all placeholders must remain non-real and pending individual data"

$lines = @()
$lines += "PAJU_ROSTER_DATA_CONSISTENCY_AUDIT"
$lines += "repo_root=$RepoRoot"
$lines += "csv_rows=$($csv.Count)"
$lines += "staging_rows=$($stagingPlayers.Count)"
$lines += "runtime_rows=$($runtimePlayers.Count)"
$lines += "runtime_real_rows=$($realPlayers.Count)"
$lines += "runtime_synthetic_rows=$($syntheticPlayers.Count)"
$lines += "paju_staging_rows=$($pajuStaging.Count)"
$lines += "paju_runtime_real_rows=$($pajuReal.Count)"
$lines += "paju_runtime_synthetic_rows=$($pajuSynthetic.Count)"
$lines += "retired_archive_rows=$($archivePlayers.Count)"
$lines += ""
foreach ($check in $checks) {
    $status = if ($check.Passed) { "PASS" } else { "FAIL" }
    $lines += "[$status] $($check.Name) :: $($check.Detail)"
}
$lines += ""
$lines += "RESULT=" + $(if ($issues.Count -eq 0) { "PASS" } else { "FAIL" })
if ($issues.Count -gt 0) {
    $lines += "ISSUES:"
    $lines += $issues
}
$lines | Set-Content -LiteralPath $LogPath -Encoding UTF8
$lines | ForEach-Object { Write-Output $_ }
if ($issues.Count -gt 0) { exit 1 }

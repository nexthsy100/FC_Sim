$ErrorActionPreference = "Stop"
# Cargo writes normal build progress to stderr; do not let PowerShell 7 treat it as a terminating error.
$PSNativeCommandUseErrorActionPreference = $false

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$sourcePath = Join-Path $repoRoot "native\src\lib.rs"
$logDir = Join-Path $repoRoot "Log"
$logPath = Join-Path $logDir "kleague_28_team_squad_audit.txt"
$testMarker = "mod fc_sim_28_team_squad_audit"

if (-not (Test-Path $sourcePath)) {
    throw "Rust source not found: $sourcePath"
}

$source = [System.IO.File]::ReadAllText($sourcePath)
if (-not $source.Contains($testMarker)) {
    throw "The 28-team audit test is missing. Update the test branch before running."
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
Push-Location $repoRoot
try {
    Write-Host "Running all 28 K League club squad-construction checks."
    Write-Host "Expected database: 28 teams (K1=14, K2=14); player totals are read from the runtime DB."
    Write-Host "Log: $logPath"
    Write-Host ""

    # Capture native stdout/stderr separately; Windows PowerShell 5.1 treats native stderr as terminating errors.
    $stdoutPath = "$logPath.stdout.tmp"
    $stderrPath = "$logPath.stderr.tmp"
    Remove-Item $stdoutPath, $stderrPath, $logPath -Force -ErrorAction SilentlyContinue

    $cargo = (Get-Command cargo -ErrorAction Stop).Source
    $process = Start-Process -FilePath $cargo -ArgumentList @(
        "test",
        "--manifest-path", "native\Cargo.toml",
        "--features", "standalone",
        "--lib",
        "all_runtime_kleague_clubs_build_valid_open_football_squads",
        "--", "--nocapture"
    ) -WorkingDirectory $repoRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath

    $testExitCode = $process.ExitCode
    $stdoutText = if (Test-Path $stdoutPath) { [System.IO.File]::ReadAllText($stdoutPath) } else { "" }
    $stderrText = if (Test-Path $stderrPath) { [System.IO.File]::ReadAllText($stderrPath) } else { "" }
    [System.IO.File]::WriteAllText($logPath, $stdoutText + [Environment]::NewLine + $stderrText)
    Get-Content $logPath | ForEach-Object { Write-Host $_ }
    Remove-Item $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue

    if ($testExitCode -ne 0) {
        throw "28-team squad audit failed with exit code $testExitCode. See $logPath"
    }

    $logText = [System.IO.File]::ReadAllText($logPath)
    $summaryPattern = '\[FC_SIM_KLEAGUE_28_TEAM_SQUAD_AUDIT_SUMMARY\] teams=28 players=\d+ goalkeepers=\d+ k1=14 k2=14 squad_builds=28 selected_player_entries=\d+ result=PASS'
    if ($logText -notmatch $summaryPattern) {
        throw "Cargo exited successfully, but the expected 28-team audit summary was not found. Inspect $logPath"
    }

    $teamLines = ([regex]::Matches($logText, '\[FC_SIM_KLEAGUE_28_TEAM_SQUAD\] .* result=PASS')).Count
    if ($teamLines -ne 28) {
        throw "Expected 28 per-team PASS records, found $teamLines. Inspect $logPath"
    }

    Write-Host ""
    Write-Host "LOCAL 28-TEAM OPEN FOOTBALL SQUAD AUDIT: PASS"
    Write-Host "Verified team records: $teamLines"
    Write-Host "Log: $logPath"
}
finally {
    Pop-Location
}

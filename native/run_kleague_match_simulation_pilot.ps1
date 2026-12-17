$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$sourcePath = Join-Path $repoRoot "native\src\lib.rs"
$logDir = Join-Path $repoRoot "Log"
$logPath = Join-Path $logDir "kleague_match_simulation_pilot.txt"
$testMarker = "mod fc_sim_kleague_match_simulation_pilot"

if (-not (Test-Path -LiteralPath $sourcePath)) {
    throw "Rust source not found: $sourcePath"
}
$source = [System.IO.File]::ReadAllText($sourcePath)
if (-not $source.Contains($testMarker)) {
    throw "The K League match simulation pilot test is missing from native\src\lib.rs"
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
Push-Location $repoRoot
try {
    Write-Host "FC_Sim K League real-match simulation pilot"
    Write-Host "Fixtures: Suwon Bluewings vs FC Seoul (K1), Paju Frontier vs Gimpo FC (K2)"
    Write-Host "Engine: existing Open Football FootballEngine / production build_kleague_squad()"
    Write-Host "Log: $logPath"
    Write-Host ""

    $stdoutPath = "$logPath.stdout.tmp"
    $stderrPath = "$logPath.stderr.tmp"
    Remove-Item -LiteralPath $stdoutPath, $stderrPath, $logPath -Force -ErrorAction SilentlyContinue

    $cargo = (Get-Command cargo -ErrorAction Stop).Source
    $process = Start-Process -FilePath $cargo -ArgumentList @("test", "--manifest-path", "native\Cargo.toml", "--features", "standalone", "--lib", "two_real_kleague_fixtures_complete_and_emit_player_statistics", "--", "--nocapture") -WorkingDirectory $repoRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath

    $exitCode = $process.ExitCode
    $stdout = if (Test-Path -LiteralPath $stdoutPath) { [System.IO.File]::ReadAllText($stdoutPath) } else { "" }
    $stderr = if (Test-Path -LiteralPath $stderrPath) { [System.IO.File]::ReadAllText($stderrPath) } else { "" }
    $combined = $stdout + [Environment]::NewLine + $stderr
    [System.IO.File]::WriteAllText($logPath, $combined, (New-Object System.Text.UTF8Encoding($false)))
    Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue

    Get-Content -LiteralPath $logPath | ForEach-Object { Write-Host $_ }

    if ($exitCode -ne 0) {
        throw "Open Football match simulation pilot failed with exit code $exitCode. See $logPath"
    }
    if ($combined -notmatch '\[FC_SIM_KLEAGUE_MATCH_PILOT_SUMMARY\] fixtures=2 .*result=PASS') {
        throw "Cargo exited successfully, but the expected two-fixture PASS summary was not found. See $logPath"
    }

    $fixtureLines = ([regex]::Matches($combined, '\[FC_SIM_KLEAGUE_MATCH_PILOT\] .*result=PASS')).Count
    if ($fixtureLines -ne 2) {
        throw "Expected 2 fixture PASS records, found $fixtureLines. See $logPath"
    }

    Write-Host ""
    Write-Host "LOCAL K LEAGUE MATCH SIMULATION PILOT: PASS"
    Write-Host "Verified fixtures: $fixtureLines"
    Write-Host "Log: $logPath"
}
finally {
    Pop-Location
}

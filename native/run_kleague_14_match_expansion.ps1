$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$sourcePath = Join-Path $repoRoot "native\src\lib.rs"
$logDir = Join-Path $repoRoot "Log"
$logPath = Join-Path $logDir "kleague_14_match_expansion.txt"
$testMarker = "fn fourteen_kleague_fixtures_run_with_player_statistics"

if (-not (Test-Path -LiteralPath $sourcePath)) {
    throw "Rust source not found: $sourcePath"
}
$source = [System.IO.File]::ReadAllText($sourcePath)
if (-not $source.Contains($testMarker)) {
    throw "The 14-match K League expansion test is missing from native\src\lib.rs"
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
Push-Location $repoRoot
try {
    Write-Host "FC_Sim K League 14-match expansion"
    Write-Host "Fixtures: K1 7 + K2 7 (14 different clubs per league sample)"
    Write-Host "Engine: existing Open Football FootballEngine / production build_kleague_squad()"
    Write-Host "No shot probability or match decision tuning is applied."
    Write-Host "Log: $logPath"
    Write-Host ""

    $stdoutPath = "$logPath.stdout.tmp"
    $stderrPath = "$logPath.stderr.tmp"
    Remove-Item -LiteralPath $stdoutPath, $stderrPath, $logPath -Force -ErrorAction SilentlyContinue

    $cargo = (Get-Command cargo -ErrorAction Stop).Source
    $process = Start-Process -FilePath $cargo -ArgumentList @("test", "--manifest-path", "native\Cargo.toml", "--features", "standalone", "--lib", "fourteen_kleague_fixtures_run_with_player_statistics", "--", "--nocapture") -WorkingDirectory $repoRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath

    $exitCode = $process.ExitCode
    $stdout = if (Test-Path -LiteralPath $stdoutPath) { [System.IO.File]::ReadAllText($stdoutPath) } else { "" }
    $stderr = if (Test-Path -LiteralPath $stderrPath) { [System.IO.File]::ReadAllText($stderrPath) } else { "" }
    $combined = $stdout + [Environment]::NewLine + $stderr
    [System.IO.File]::WriteAllText($logPath, $combined, (New-Object System.Text.UTF8Encoding($false)))
    Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue

    Get-Content -LiteralPath $logPath | ForEach-Object { Write-Host $_ }

    if ($exitCode -ne 0) {
        throw "Open Football 14-match expansion failed with exit code $exitCode. See $logPath"
    }
    if ($combined -notmatch '\[FC_SIM_KLEAGUE_14_MATCH_SUMMARY\] fixtures=14 k1=7 k2=7 .*result=PASS') {
        throw "Cargo exited successfully, but the expected 14-fixture PASS summary was not found. See $logPath"
    }

    $fixtureLines = ([regex]::Matches($combined, '\[FC_SIM_KLEAGUE_14_MATCH\] .*result=PASS')).Count
    if ($fixtureLines -ne 14) {
        throw "Expected 14 fixture PASS records, found $fixtureLines. See $logPath"
    }

    Write-Host ""
    Write-Host "LOCAL K LEAGUE 14-MATCH EXPANSION: PASS"
    Write-Host "Verified fixtures: $fixtureLines"
    Write-Host "Log: $logPath"
}
finally {
    Pop-Location
}

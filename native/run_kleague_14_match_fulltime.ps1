$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$sourcePath = Join-Path $repoRoot "native\src\lib.rs"
$logDir = Join-Path $repoRoot "Log"
$logPath = Join-Path $logDir "kleague_14_match_fulltime.txt"
$testMarker = "fn fourteen_kleague_fixtures_run_with_player_statistics"
$minimumDurationMs = 5400000
$baselineShotBar = "0.80"

if (-not (Test-Path -LiteralPath $sourcePath)) {
    throw "Rust source not found: $sourcePath"
}
$source = [System.IO.File]::ReadAllText($sourcePath)
if (-not $source.Contains($testMarker)) {
    throw "The 14-match K League test is missing from native\src\lib.rs"
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
Push-Location $repoRoot
$oldShotBar = $env:OF_SHOT_BAR
$oldSettle = $env:OF_SHOT_SETTLE_MS
try {
    $env:OF_SHOT_BAR = $baselineShotBar
    Remove-Item Env:OF_SHOT_SETTLE_MS -ErrorAction SilentlyContinue

    Write-Host "FC_Sim K League 14-match FULL-TIME validation"
    Write-Host "Fixtures: K1 7 + K2 7"
    Write-Host "Build: Cargo RELEASE (Open Football 45 + 45 minute match clock)"
    Write-Host "Minimum verified duration per fixture: $minimumDurationMs ms"
    Write-Host "Shot bar: $baselineShotBar (same as earlier release baseline)"
    Write-Host "No shot probability, goalkeeper, or match decision tuning is applied."
    Write-Host "Log: $logPath"
    Write-Host ""

    $stdoutPath = "$logPath.stdout.tmp"
    $stderrPath = "$logPath.stderr.tmp"
    Remove-Item -LiteralPath $stdoutPath, $stderrPath, $logPath -Force -ErrorAction SilentlyContinue

    $cargo = (Get-Command cargo -ErrorAction Stop).Source
    $process = Start-Process -FilePath $cargo -ArgumentList @("test", "--release", "--manifest-path", "native\Cargo.toml", "--features", "standalone", "--lib", "fourteen_kleague_fixtures_run_with_player_statistics", "--", "--nocapture") -WorkingDirectory $repoRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath

    $exitCode = $process.ExitCode
    $stdout = if (Test-Path -LiteralPath $stdoutPath) { [System.IO.File]::ReadAllText($stdoutPath) } else { "" }
    $stderr = if (Test-Path -LiteralPath $stderrPath) { [System.IO.File]::ReadAllText($stderrPath) } else { "" }
    $combined = $stdout + [Environment]::NewLine + $stderr
    [System.IO.File]::WriteAllText($logPath, $combined, (New-Object System.Text.UTF8Encoding($false)))
    Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue

    Get-Content -LiteralPath $logPath | ForEach-Object { Write-Host $_ }

    if ($exitCode -ne 0) {
        throw "Open Football 14-match full-time validation failed with exit code $exitCode. See $logPath"
    }
    if ($combined -notmatch '\[FC_SIM_KLEAGUE_14_MATCH_SUMMARY\] fixtures=14 k1=7 k2=7 .*result=PASS') {
        throw "Cargo exited successfully, but the expected 14-fixture PASS summary was not found. See $logPath"
    }

    $fixtureLines = [regex]::Matches($combined, '(?m)^\[FC_SIM_KLEAGUE_14_MATCH\] .*result=PASS$')
    if ($fixtureLines.Count -ne 14) {
        throw "Expected 14 fixture PASS records, found $($fixtureLines.Count). See $logPath"
    }

    foreach ($marker in @("FC_SIM_SHOT_DECISION_DIAG", "FC_SIM_SHOT_CALLSITE_DIAG", "FC_SIM_SHOT_CALLSITE_OPPORTUNITY_DIAG", "FC_SIM_SHOT_DISTANCE_DIAG", "FC_SIM_SHOT_FACTOR_DIAG", "FC_SIM_SHOT_OPPORTUNITY_DIAG", "FC_SIM_SHOT_POSITION_DIAG", "FC_SIM_SHOT_POSSESSION_DIAG", "FC_SIM_SHOT_EMIT_TAG_DIAG", "FC_SIM_SHOT_APPROVAL_TAG_DIAG")) {
        $diagnosticLines = [regex]::Matches($combined, "(?m)^\[$marker\] fixture=")
        if ($diagnosticLines.Count -ne 14) {
            throw "Expected 14 per-fixture $marker records, found $($diagnosticLines.Count). See $logPath"
        }
    }

    $durations = @()
    foreach ($match in $fixtureLines) {
        if ($match.Value -notmatch 'duration_ms=(\d+)') {
            throw "Fixture duration missing: $($match.Value)"
        }
        $duration = [int64]$Matches[1]
        if ($duration -lt $minimumDurationMs) {
            throw "Fixture did not run a full 90-minute match: duration_ms=$duration. See $logPath"
        }
        $durations += $duration
    }

    $averageDuration = [math]::Round(($durations | Measure-Object -Average).Average, 0)
    Write-Host ""
    Write-Host "LOCAL K LEAGUE 14-MATCH FULL-TIME VALIDATION: PASS"
    Write-Host "Verified fixtures: $($fixtureLines.Count)"
    Write-Host "Average match duration: $averageDuration ms"
    Write-Host "Log: $logPath"
}
finally {
    if ($null -eq $oldShotBar) { Remove-Item Env:OF_SHOT_BAR -ErrorAction SilentlyContinue } else { $env:OF_SHOT_BAR = $oldShotBar }
    if ($null -eq $oldSettle) { Remove-Item Env:OF_SHOT_SETTLE_MS -ErrorAction SilentlyContinue } else { $env:OF_SHOT_SETTLE_MS = $oldSettle }
    Pop-Location
}

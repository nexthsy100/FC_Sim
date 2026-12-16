param(
    [Parameter(Mandatory=$true)][string]$LogPath,
    [Parameter(Mandatory=$true)][string]$ShotBar,
    [Parameter(Mandatory=$true)][string]$Label,
    [string]$Seed = "",
    [string]$HomeTeamId = "SUWON_BLUEWINGS",
    [string]$AwayTeamId = "FC_SEOUL",
    [string]$FixtureId = "fc-sim-home-advantage-2027"
)

$ErrorActionPreference = "Stop"
$nativeDir = $PSScriptRoot
$repoRoot = Split-Path -Parent $nativeDir
$logFull = Join-Path $repoRoot $LogPath
$stdoutPath = "$logFull.stdout.tmp"
$stderrPath = "$logFull.stderr.tmp"
$started = Get-Date
$watch = [System.Diagnostics.Stopwatch]::StartNew()

Write-Host ""
Write-Host "============================================================"
Write-Host "[ShotCalibration] $Label"
Write-Host "[ShotCalibration] Start: $($started.ToString('yyyy-MM-dd HH:mm:ss'))"
Write-Host "[ShotCalibration] OF_SHOT_BAR=$ShotBar"
Write-Host "[ShotCalibration] Match: Release, 90 minutes, home=$HomeTeamId away=$AwayTeamId fixture=$FixtureId seed=$Seed"
Write-Host "[ShotCalibration] Status updates every 10 seconds; no percentage is available from the engine."
Write-Host "============================================================"

$env:OF_SHOT_SETTLE_MS = $null
if ($ShotBar -eq "default") { $env:OF_SHOT_BAR = $null } else { $env:OF_SHOT_BAR = $ShotBar }

$cargoCommand = Get-Command "cargo.exe" -ErrorAction SilentlyContinue
if (-not $cargoCommand) { $cargoCommand = Get-Command "cargo" -ErrorAction SilentlyContinue }
$cargoPath = $null
if ($cargoCommand) { $cargoPath = $cargoCommand.Source }
if (-not $cargoPath) {
    $fallbackCandidates = @(
        (Join-Path $env:USERPROFILE ".cargo\\bin\\cargo.exe"),
        "C:\\Users\\nexthsyHOME\\.cargo\\bin\\cargo.exe"
    )
    foreach ($candidate in $fallbackCandidates) {
        if (Test-Path $candidate) { $cargoPath = $candidate; break }
    }
}
if (-not $cargoPath -or -not (Test-Path $cargoPath)) {
    throw "cargo.exe를 찾을 수 없습니다. Rust 설치 및 PATH를 확인하세요. 현재 USERPROFILE=$env:USERPROFILE"
}
Write-Host "[ShotCalibration] Cargo: $cargoPath"

# Apply idempotent, diagnostic-only patches to the pinned Open Football submodule.
& (Join-Path $nativeDir "apply_home_advantage_channel_diag.ps1")
if (-not $?) { throw "Home-advantage channel diagnostic patch failed." }

Write-Host "[ShotCalibration] Home controls: global_flat=$env:OF_HOME_FLAT skill_override=$env:OF_HOME_AROUSAL tactics_flat=$env:OF_HOME_TACTICS_FLAT referee_flat=$env:OF_HOME_REFEREE_FLAT"
$arguments = @("run", "--release", "--features", "standalone", "--bin", "open_football_standalone", "--", $HomeTeamId, $AwayTeamId, $FixtureId)
    if ($Seed -ne "") { $arguments += $Seed }

try {
    # Use System.Diagnostics.Process directly. Start-Process's returned Process
    # object did not reliably expose ExitCode in this environment.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $cargoPath
    $psi.WorkingDirectory = $nativeDir
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.Arguments = (($arguments | ForEach-Object {
        '"' + ([string]$_).Replace('"', '\"') + '"'
    }) -join ' ')

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    if (-not $process.Start()) {
        throw "Failed to start Cargo process."
    }

    # Drain both redirected streams asynchronously to avoid pipe-buffer deadlocks.
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()

    while (-not $process.WaitForExit(10000)) {
        $elapsedTime = [TimeSpan]::FromSeconds($watch.Elapsed.TotalSeconds)
        $elapsedText = $elapsedTime.ToString("hh\:mm\:ss")
        Write-Host ("[{0}] 실행 중... 경과 시간 {1}" -f $Label, $elapsedText)
    }

    # Ensure asynchronous stream readers have completed before collecting output.
    $process.WaitForExit()
    $stdoutText = $stdoutTask.GetAwaiter().GetResult()
    $stderrText = $stderrTask.GetAwaiter().GetResult()
    $exitCode = [int]$process.ExitCode

    Set-Content -Path $stdoutPath -Value $stdoutText -Encoding UTF8
    Set-Content -Path $stderrPath -Value $stderrText -Encoding UTF8
    @($stdoutText -split "`r?`n") + @($stderrText -split "`r?`n") |
        Set-Content -Path $logFull -Encoding UTF8
    Add-Content -Path $logFull -Value ("[FC_Sim][RunResult] exit_code={0} label={1}" -f $exitCode, $Label) -Encoding UTF8
    Remove-Item $stdoutPath,$stderrPath -Force -ErrorAction SilentlyContinue
    $watch.Stop()
    $finished = Get-Date
    Write-Host "[ShotCalibration] $Label finished: $($finished.ToString('yyyy-MM-dd HH:mm:ss'))"
    $totalElapsed = [TimeSpan]::FromSeconds($watch.Elapsed.TotalSeconds)
    Write-Host ("[ShotCalibration] Elapsed: {0}" -f $totalElapsed.ToString("hh\:mm\:ss"))
    Write-Host "[ShotCalibration] Exit code: $exitCode"
    if ($exitCode -ne 0) { Write-Host "[ShotCalibration] FAILED. Log: $logFull"; exit $exitCode }
    Write-Host "[ShotCalibration] Log saved: $logFull"

} finally {
    $env:OF_SHOT_BAR = $null
    $env:OF_SHOT_SETTLE_MS = $null
}

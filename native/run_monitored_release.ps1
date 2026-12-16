param(
    [Parameter(Mandatory=$true)][string]$LogPath,
    [Parameter(Mandatory=$true)][string]$ShotBar,
    [Parameter(Mandatory=$true)][string]$Label,
    [string]$Seed = "",
    [string]$HomeTeamId = "SUWON_BLUEWINGS",
    [string]$AwayTeamId = "FC_SEOUL",
    [string]$FixtureId = "fc-sim-home-advantage-2027",
    [int]$ProgressIndex = 0,
    [int]$TotalMatches = 0,
    [string]$ArmName = ""
)

$ErrorActionPreference = "Stop"
$nativeDir = $PSScriptRoot
$repoRoot = Split-Path -Parent $nativeDir
$logFull = Join-Path $repoRoot $LogPath
$stdoutPath = "$logFull.stdout.txt"
$stderrPath = "$logFull.stderr.txt"
$started = Get-Date
$watch = [System.Diagnostics.Stopwatch]::StartNew()

Write-Host ""
Write-Host "============================================================"
Write-Host "[ShotCalibration] $Label"
Write-Host "[ShotCalibration] Start: $($started.ToString('yyyy-MM-dd HH:mm:ss'))"
Write-Host "[ShotCalibration] OF_SHOT_BAR=$ShotBar"
Write-Host "[ShotCalibration] Match: Release, 90 minutes, home=$HomeTeamId away=$AwayTeamId fixture=$FixtureId seed=$Seed"
if ($TotalMatches -gt 0 -and $ProgressIndex -gt 0) {
    Write-Host ("[전체 진행률] {0}/{1}경기 시작 ({2:N1}%) | 조건={3}" -f $ProgressIndex, $TotalMatches, (($ProgressIndex - 1) / $TotalMatches * 100), $ArmName)
    $progressStatePath = Join-Path (Split-Path -Parent $logFull) "home_advantage_decomp_progress_state.txt"
    $priorDurations = @()
    if (Test-Path $progressStatePath) {
        $priorDurations = @(Get-Content $progressStatePath -ErrorAction SilentlyContinue | ForEach-Object { $v = 0.0; if ([double]::TryParse($_, [ref]$v)) { $v } })
    }
    if ($priorDurations.Count -gt 0) {
        $avgSeconds = ($priorDurations | Measure-Object -Average).Average
        $remainingSeconds = ($TotalMatches - $ProgressIndex + 1) * $avgSeconds
        Write-Host ("[예상 완료] 이전 {0}경기 평균 기준 약 {1}" -f $priorDurations.Count, ([TimeSpan]::FromSeconds($remainingSeconds).ToString("d\\:hh\\:mm\\:ss")))
    } else {
        Write-Host "[예상 완료] 첫 경기 실행 중: 소요 시간 표본을 수집한 뒤 예상 시간을 표시합니다."
    }
}
Write-Host "[ShotCalibration] Status updates every 10 seconds; engine-level percentage is unavailable."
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
    $process = Start-Process -FilePath $cargoPath -ArgumentList $arguments -WorkingDirectory $nativeDir -PassThru -NoNewWindow -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    $lastShown = ""
    while (-not $process.HasExited) {
        Start-Sleep -Seconds 10
        $process.Refresh()
        $elapsedTime = [TimeSpan]::FromSeconds($watch.Elapsed.TotalSeconds)
        $latest = ""
        if (Test-Path $stdoutPath) { $latest = Get-Content $stdoutPath -Tail 1 -ErrorAction SilentlyContinue }
        if (-not $latest -and (Test-Path $stderrPath)) { $latest = Get-Content $stderrPath -Tail 1 -ErrorAction SilentlyContinue }
        if ($latest -and $latest -ne $lastShown) { Write-Host "[최근 출력] $latest"; $lastShown = $latest }
        $elapsedText = $elapsedTime.ToString("hh\:mm\:ss")
        if ($TotalMatches -gt 0 -and $ProgressIndex -gt 0 -and $priorDurations.Count -gt 0) {
            $avgSeconds = ($priorDurations | Measure-Object -Average).Average
            $remainingSeconds = [Math]::Max(0, ($TotalMatches - $ProgressIndex) * $avgSeconds + ($avgSeconds - $watch.Elapsed.TotalSeconds))
            $etaText = ([TimeSpan]::FromSeconds($remainingSeconds).ToString("d\\:hh\\:mm\\:ss"))
            Write-Host ("[전체 진행률] {0}/{1}경기 ({2:N1}%) | {3} 실행 중 | 경과 {4} | 예상 남은 시간 약 {5}" -f $ProgressIndex, $TotalMatches, (($ProgressIndex - 1) / $TotalMatches * 100), $Label, $elapsedText, $etaText)
        } else {
            Write-Host ("[{0}] 실행 중... 경과 시간 {1}" -f $Label, $elapsedText)
        }
    }
    $process.WaitForExit()
    $exitCode = $process.ExitCode
    $outLines = if (Test-Path $stdoutPath) { Get-Content $stdoutPath } else { @() }
    $errLines = if (Test-Path $stderrPath) { Get-Content $stderrPath } else { @() }
    @($outLines) + @($errLines) | Set-Content -Path $logFull -Encoding UTF8
    # Keep raw stdout/stderr files beside the combined log for post-run diagnosis.
    $watch.Stop()
    if ($TotalMatches -gt 0 -and $ProgressIndex -gt 0 -and $exitCode -eq 0) {
        $progressStatePath = Join-Path (Split-Path -Parent $logFull) "home_advantage_decomp_progress_state.txt"
        [System.IO.File]::AppendAllText($progressStatePath, ([string]$watch.Elapsed.TotalSeconds + [Environment]::NewLine))
    }
    $finished = Get-Date
    Write-Host "[ShotCalibration] $Label finished: $($finished.ToString('yyyy-MM-dd HH:mm:ss'))"
    $totalElapsed = [TimeSpan]::FromSeconds($watch.Elapsed.TotalSeconds)
    Write-Host ("[ShotCalibration] Elapsed: {0}" -f $totalElapsed.ToString("hh\:mm\:ss"))
    Write-Host "[ShotCalibration] Exit code: $exitCode"
    if ($exitCode -ne 0) { Write-Host "[ShotCalibration] FAILED. Log: $logFull"; exit $exitCode }
    Write-Host "[ShotCalibration] Log saved: $logFull"
    if ($TotalMatches -gt 0 -and $ProgressIndex -gt 0) {
        Write-Host ("[전체 진행률] {0}/{1}경기 완료 ({2:N1}%)" -f $ProgressIndex, $TotalMatches, ($ProgressIndex / $TotalMatches * 100))
        if ($ProgressIndex -eq $TotalMatches) { Write-Host "[전체 완료] 21경기 로그 생성 작업이 모두 끝났습니다." }
    }
} finally {
    $env:OF_SHOT_BAR = $null
    $env:OF_SHOT_SETTLE_MS = $null
}

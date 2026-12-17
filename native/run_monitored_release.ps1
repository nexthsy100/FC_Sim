[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$LogPath,
    [Parameter(Mandatory = $true)][string]$ShotBar,
    [Parameter(Mandatory = $true)][string]$Label,
    [string]$Seed = "",
    [string]$HomeTeamId = "SUWON_BLUEWINGS",
    [string]$AwayTeamId = "FC_SEOUL",
    [string]$FixtureId = "fc-sim-home-advantage-decomp-2027",
    [int]$ProgressIndex = 0,
    [int]$TotalMatches = 0,
    [string]$ArmName = "",
    [switch]$SkipHomeAdvantageDiagPatch
)
$ErrorActionPreference = "Stop"
$nativeDir = $PSScriptRoot
$repoRoot = Split-Path -Parent $nativeDir
$logFull = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $LogPath))
$logDir = Split-Path -Parent $logFull
[System.IO.Directory]::CreateDirectory($logDir) | Out-Null
$stdoutPath = "$logFull.stdout.txt"
$stderrPath = "$logFull.stderr.txt"
$progressState = Join-Path $repoRoot "Log\home_advantage_decomp_progress_state.txt"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function Set-Or-RestoreEnvironmentValue {
    param([string]$Name, [string]$Value)
    if ($null -eq $Value) { [Environment]::SetEnvironmentVariable($Name, $null, "Process") }
    else { [Environment]::SetEnvironmentVariable($Name, $Value, "Process") }
}
$oldShotBar = $env:OF_SHOT_BAR
$oldSettle = $env:OF_SHOT_SETTLE_MS
$exitCode = 1
$stdout = ""
$stderr = ""
$timer = [System.Diagnostics.Stopwatch]::StartNew()
$process = $null
$sourceFingerprint = @()
try {
    Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue
    Write-Host ""
    Write-Host "============================================================"
    Write-Host "[$Label] 시작"
    if ($ArmName) { Write-Host "Arm: $ArmName" }
    if ($Seed) { Write-Host "Seed: $Seed" }
    if ($ProgressIndex -gt 0 -and $TotalMatches -gt 0) {
        $completedBefore = [math]::Max(0, $ProgressIndex - 1)
        $pctBefore = [math]::Round(($completedBefore / [double]$TotalMatches) * 100, 1)
        Write-Host ("전체 진행률: {0}/{1} 완료 ({2}%)" -f $completedBefore, $TotalMatches, $pctBefore)
        Write-Host ("현재 작업: {0}/{1} 실행 준비 중" -f $ProgressIndex, $TotalMatches)
        if (Test-Path -LiteralPath $progressState) {
            $samples = @(Get-Content -LiteralPath $progressState -ErrorAction SilentlyContinue | ForEach-Object {
                $v = 0.0
                if ([double]::TryParse($_, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { $v }
            })
            if ($samples.Count -gt 0) {
                $avg = ($samples | Measure-Object -Average).Average
                $remaining = [math]::Max(0, $TotalMatches - $ProgressIndex)
                Write-Host ("예상 남은 시간: {0}" -f [TimeSpan]::FromSeconds($avg * $remaining).ToString("d\.hh\:mm\:ss"))
            } else { Write-Host "예상 남은 시간: 첫 경기 완료 후 계산" }
        } else { Write-Host "예상 남은 시간: 첫 경기 완료 후 계산" }
    }
    $env:OF_SHOT_BAR = $ShotBar
    Remove-Item Env:OF_SHOT_SETTLE_MS -ErrorAction SilentlyContinue
    $cargo = Get-Command cargo -ErrorAction SilentlyContinue
    if ($cargo) { $cargoPath = $cargo.Source }
    else {
        $candidate = Join-Path $env:USERPROFILE ".cargo\bin\cargo.exe"
        if (-not (Test-Path -LiteralPath $candidate)) { throw "cargo.exe를 찾을 수 없습니다. PATH 또는 $candidate 를 확인하세요." }
        $cargoPath = $candidate
    }
    if (-not $SkipHomeAdvantageDiagPatch) {
        $patchScript = Join-Path $nativeDir "apply_home_advantage_channel_diag.ps1"
        if (-not (Test-Path -LiteralPath $patchScript)) { throw "진단 패치 스크립트가 없습니다: $patchScript" }
        Write-Host "[1/2] 홈 어드밴티지 채널 진단 패치 확인..."
        & $patchScript
        if (-not $?) { throw "apply_home_advantage_channel_diag.ps1 실행 실패" }
    } else {
        Write-Host "[1/2] 홈 어드밴티지 진단 패치 생략 (슈팅 바 민감도 실험)"
    }

    # Fingerprint the exact vendored engine sources after all diagnostic patch
    # scripts have run and immediately before Cargo compiles this match.
    $fingerprintFiles = @(
        "vendor/open-football/src/core/src/match/engine/flow/context/score_reaction.rs",
        "vendor/open-football/src/core/src/match/engine/engine/tick/shape.rs",
        "vendor/open-football/src/core/src/match/engine/teamplay/coach/stance.rs",
        "vendor/open-football/src/core/src/match/engine/officiating/referee.rs",
        "vendor/open-football/src/core/src/match/engine/engine/run/lifecycle.rs",
        "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/skill/effective_skill.rs",
        "vendor/open-football/src/core/src/match/engine/player/events/players.rs",
        "vendor/open-football/src/core/src/match/engine/player/strategies/shared/players/ops/attacking/forward_shot_decision.rs",
        "vendor/open-football/src/core/src/match/engine/player/strategies/goalkeepers/states/takeball/mod.rs"
    )
    $repoHead = (& git -C $repoRoot rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw "Could not capture repository HEAD for run fingerprint." }
    $sourceFingerprint += "[FC_Sim][SourceFingerprint] repo_head=$repoHead"
    $sourceFingerprint += "[FC_Sim][SourceFingerprint] shot_bar=$ShotBar seed=$Seed"
    foreach ($relativePath in $fingerprintFiles) {
        $fullPath = Join-Path $repoRoot ($relativePath -replace "/", "\\")
        if (-not (Test-Path -LiteralPath $fullPath)) { throw "Fingerprint source file missing: $relativePath" }
        $sourceHash = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLowerInvariant()
        $sourceFingerprint += "[FC_Sim][SourceFingerprint] file=$relativePath sha256=$sourceHash"
    }
    $sourceStatus = (& git -C $repoRoot status --short -- $fingerprintFiles 2>&1) -join "; "
    if ([string]::IsNullOrWhiteSpace($sourceStatus)) { $sourceStatus = "CLEAN" }
    $sourceFingerprint += "[FC_Sim][SourceFingerprint] target_worktree_status=$sourceStatus"
    $sourceFingerprint | ForEach-Object { Write-Host $_ }

    $arguments = @("run", "--release", "--features", "standalone", "--bin", "open_football_standalone", "--", $HomeTeamId, $AwayTeamId, $FixtureId)
    if ($Seed) { $arguments += $Seed }
    $quotedArguments = foreach ($arg in $arguments) {
        if ($arg -match '[\s"]') { '"' + ($arg -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
        else { $arg }
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $cargoPath
    $psi.WorkingDirectory = $nativeDir
    $psi.Arguments = $quotedArguments -join " "
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    Write-Host "[2/2] Cargo release 실행..."
    Write-Host ("명령: cargo {0}" -f ($arguments -join " "))
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    if (-not $process.Start()) { throw "Cargo 프로세스를 시작하지 못했습니다." }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    while (-not $process.WaitForExit(10000)) {
        if ($ProgressIndex -gt 0 -and $TotalMatches -gt 0) {
            $donePct = [math]::Round((([math]::Max(0, $ProgressIndex - 1)) / [double]$TotalMatches) * 100, 1)
            Write-Host ("[진행 중] 전체 {0}/{1} 완료 ({2}%) | 현재 {3}/{1} 실행 중 | 경과 {4}" -f ([math]::Max(0, $ProgressIndex - 1)), $TotalMatches, $donePct, $ProgressIndex, $timer.Elapsed.ToString("hh\:mm\:ss"))
        } else {
            Write-Host ("실행 중... 경과 {0}" -f $timer.Elapsed.ToString("hh\:mm\:ss"))
        }
    }
    $process.WaitForExit()
    $stdout = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    $exitCode = $process.ExitCode
}
catch {
    $stderr += [Environment]::NewLine + "[MONITOR ERROR] " + $_.Exception.Message + [Environment]::NewLine
    Write-Host ("[ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
    if ($process -and -not $process.HasExited) { try { $process.Kill(); $process.WaitForExit() } catch {} }
    $exitCode = 1
}
finally {
    $timer.Stop()
    if ($process) { $process.Dispose() }
    [System.IO.File]::WriteAllText($stdoutPath, $stdout, $utf8NoBom)
    [System.IO.File]::WriteAllText($stderrPath, $stderr, $utf8NoBom)
    $nl = [Environment]::NewLine
    $combined = "[MONITOR] $Label" + $nl + "[MONITOR] elapsed_seconds=$([math]::Round($timer.Elapsed.TotalSeconds, 3))" + $nl
    if ($sourceFingerprint.Count -gt 0) {
        $combined += $nl + "========== SOURCE FINGERPRINT (PRE-BUILD) ==========" + $nl
        $combined += ($sourceFingerprint -join $nl) + $nl
    }
    $combined += $nl + "========== STDOUT ==========" + $nl + $stdout
    $combined += $nl + "========== STDERR ==========" + $nl + $stderr
    $combined += $nl + "[FC_Sim][RunResult] exit_code=$exitCode" + $nl
    [System.IO.File]::WriteAllText($logFull, $combined, $utf8NoBom)
    if ($exitCode -eq 0) {
        $seconds = $timer.Elapsed.TotalSeconds.ToString("0.###", [Globalization.CultureInfo]::InvariantCulture)
        [System.IO.Directory]::CreateDirectory((Split-Path -Parent $progressState)) | Out-Null
        [System.IO.File]::AppendAllText($progressState, $seconds + $nl, $utf8NoBom)
    }
    Set-Or-RestoreEnvironmentValue "OF_SHOT_BAR" $oldShotBar
    Set-Or-RestoreEnvironmentValue "OF_SHOT_SETTLE_MS" $oldSettle
    Write-Host ("완료: {0}초 / exit_code={1}" -f [math]::Round($timer.Elapsed.TotalSeconds, 2), $exitCode)
    if ($ProgressIndex -gt 0 -and $TotalMatches -gt 0 -and $exitCode -eq 0) {
        $completedNow = [math]::Min($ProgressIndex, $TotalMatches)
        $pctNow = [math]::Round(($completedNow / [double]$TotalMatches) * 100, 1)
        Write-Host ("[완료 진행률] {0}/{1} 경기 ({2}%)" -f $completedNow, $TotalMatches, $pctNow)
    } elseif ($ProgressIndex -gt 0 -and $TotalMatches -gt 0) {
        $completedNow = [math]::Max(0, $ProgressIndex - 1)
        $pctNow = [math]::Round(($completedNow / [double]$TotalMatches) * 100, 1)
        Write-Host ("[중단 진행률] {0}/{1} 경기 완료 ({2}%) - 현재 경기 실패" -f $completedNow, $TotalMatches, $pctNow)
    }
    Write-Host "로그: $logFull"
    Write-Host "STDOUT: $stdoutPath"
    Write-Host "STDERR: $stderrPath"
}
exit $exitCode

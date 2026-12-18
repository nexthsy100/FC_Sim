param(
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)
$ErrorActionPreference = 'Stop'
Set-Location $ProjectRoot
$logDir = Join-Path $ProjectRoot 'Log'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'dismissed_player_exclusion_verify.txt'
$outFile = Join-Path $logDir 'dismissed_player_exclusion_stdout.tmp'
$errFile = Join-Path $logDir 'dismissed_player_exclusion_stderr.tmp'

function Write-Log([string]$Message) {
    $Message | Tee-Object -FilePath $log -Append
}
function Show-Progress([int]$Percent, [string]$Activity, [string]$Status) {
    $Percent = [Math]::Min(100, [Math]::Max(0, $Percent))
    Write-Progress -Activity $Activity -Status "$Percent% - $Status" -PercentComplete $Percent
    Write-Host ("[{0,3}%] {1}" -f $Percent, $Status) -ForegroundColor Cyan
}
function Invoke-Stage([int]$Stage, [int]$StartPercent, [int]$EndPercent, [string]$Title, [string]$Arguments) {
    Remove-Item $outFile,$errFile -Force -ErrorAction SilentlyContinue
    Write-Log ""
    Write-Log "===== [$Stage/2] $Title : START ====="
    Show-Progress $StartPercent $Title '시작'
    $p = Start-Process -FilePath 'cargo.exe' -ArgumentList $Arguments -WorkingDirectory $ProjectRoot -PassThru -NoNewWindow -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $outSeen = 0
    $errSeen = 0
    $started = Get-Date
    $lastShown = -1
    while (-not $p.HasExited) {
        Start-Sleep -Seconds 1
        $p.Refresh()
        foreach ($item in @(@{Path=$outFile;Seen=[ref]$outSeen},@{Path=$errFile;Seen=[ref]$errSeen})) {
            if (Test-Path $item.Path) {
                $lines = @(Get-Content -LiteralPath $item.Path -ErrorAction SilentlyContinue)
                while ($item.Seen.Value -lt $lines.Count) {
                    Write-Host $lines[$item.Seen.Value]
                    Add-Content -LiteralPath $log -Value $lines[$item.Seen.Value]
                    $item.Seen.Value++
                }
            }
        }
        $elapsed = ((Get-Date) - $started).TotalSeconds
        # Estimated progress: advances while Cargo is active, capped at 95% of this stage.
        $stagePercent = [Math]::Min(95, [int]($elapsed / 300 * 95))
        $overall = $StartPercent + [int](($EndPercent - $StartPercent) * $stagePercent / 100)
        if ($overall -ne $lastShown) {
            Show-Progress $overall $Title 'Cargo 작업 진행 중 (시간 기반 추정치)'
            $lastShown = $overall
        }
    }
    # WaitForExit may leave the Process object's cached properties stale.
    # Refresh explicitly before reading ExitCode; otherwise a successful Cargo
    # process can be misreported with an empty exit code.
    $p.WaitForExit()
    $p.Refresh()
    $exitCode = $p.ExitCode
    foreach ($file in @($outFile,$errFile)) {
        if (Test-Path $file) {
            $lines = @(Get-Content -LiteralPath $file -ErrorAction SilentlyContinue)
            $seen = if ($file -eq $outFile) { $outSeen } else { $errSeen }
            for ($i=$seen; $i -lt $lines.Count; $i++) {
                Write-Host $lines[$i]
                Add-Content -LiteralPath $log -Value $lines[$i]
            }
        }
    }
    if ($null -eq $exitCode) {
        Write-Log "===== [$Stage/2] FAIL (exit code unavailable) ====="
        throw "$Title 실패: Cargo 종료 코드를 확인할 수 없습니다."
    }
    if ([int]$exitCode -ne 0) {
        Write-Log "===== [$Stage/2] FAIL (exit code $exitCode) ====="
        throw "$Title 실패 (종료 코드: $exitCode)"
    }
    Write-Log "===== [$Stage/2] PASS ====="
    Show-Progress $EndPercent $Title '완료'
}

"===== Dismissed Player Exclusion Verification =====" | Set-Content -LiteralPath $log
Write-Log "Project: $ProjectRoot"
Write-Log "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Log "진행률은 Cargo 내부 진행률이 아닌 실행 시간 기반 추정치이며, 실제 성공/실패는 종료 코드로 판정합니다."
Write-Log "경기 시뮬레이션은 실행하지 않습니다."
try {
    Show-Progress 0 '검증 준비' '초기화'
    Invoke-Stage 1 0 50 '집중 회귀 테스트' 'test --manifest-path vendor/open-football/Cargo.toml -p core dismissed_players_are_excluded_from_roster_join_and_spatial_grid'
    Invoke-Stage 2 50 95 'FC_Sim 네이티브 통합 컴파일' 'check --manifest-path native/Cargo.toml'
    Write-Log 'RESULT: PASS'
    Show-Progress 100 '검증 완료' '모든 검증 성공'
    Write-Host ''
    Write-Host '검증 성공: 두 단계가 모두 통과했습니다.' -ForegroundColor Green
    Write-Host "로그 파일: $log" -ForegroundColor Green
    exit 0
}
catch {
    Write-Log "RESULT: FAIL - $($_.Exception.Message)"
    Write-Progress -Activity '검증 실패' -Completed
    Write-Host ''
    Write-Host "검증 실패: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "로그 파일: $log" -ForegroundColor Yellow
    exit 1
}
finally {
    Remove-Item $outFile,$errFile -Force -ErrorAction SilentlyContinue
}

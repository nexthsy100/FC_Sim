# Live console + file logging wrapper for the 21-match home-advantage run.
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

$logDir = Join-Path $repoRoot "Log"
if (-not (Test-Path $logDir)) {
    New-Item -ItemType Directory -Path $logDir | Out-Null
}
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$logPath = Join-Path $logDir ("home_advantage_decomposition_live_{0}.txt" -f $stamp)

Write-Host "[LIVE] 홈 어드밴티지 검증 시작"
Write-Host "[LIVE] CMD 화면과 로그 파일에 동시에 출력합니다."
Write-Host "[LIVE] 로그 파일: $logPath"
Write-Host ""

& $env:ComSpec /d /c "call native\run_home_advantage_decomposition_release.bat" 2>&1 |
    Tee-Object -FilePath $logPath

$runExitCode = $LASTEXITCODE
Write-Host ""
if ($runExitCode -eq 0) {
    Write-Host "[LIVE] 전체 작업이 정상 종료되었습니다. 종료 코드: 0"
} else {
    Write-Host "[LIVE] 작업이 오류로 종료되었습니다. 종료 코드: $runExitCode"
}
Write-Host "[LIVE] 실행 로그: $logPath"
exit $runExitCode

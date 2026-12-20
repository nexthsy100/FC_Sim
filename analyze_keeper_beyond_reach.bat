@echo off
setlocal
cd /d "%~dp0"
echo [진행률 0%%] 골키퍼 BeyondReach 기존 로그 분석 시작
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0native\analyze_keeper_beyond_reach.ps1"
if errorlevel 1 (
    echo [실패] 골키퍼 BeyondReach 로그 분석 실패
    exit /b 1
)
echo [진행률 100%%] 분석 완료
exit /b 0

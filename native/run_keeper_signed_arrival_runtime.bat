@echo off
setlocal EnableExtensions
cd /d "%~dp0\.."
if errorlevel 1 exit /b 1
if not exist "Log" mkdir "Log"
echo [진행률 0%%] 골키퍼 signed-arrival 단일 경기 검증 시작
powershell -NoProfile -ExecutionPolicy Bypass -File "native\run_keeper_signed_arrival_runtime.ps1"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  echo [진행률 중단] 검증 실패 - Log\keeper_signed_arrival_runtime_latest.txt 확인
  exit /b %RC%
)
echo 로그: Log\keeper_signed_arrival_runtime_latest.txt
echo 보고서: Log\keeper_signed_arrival_runtime_report.txt
exit /b 0

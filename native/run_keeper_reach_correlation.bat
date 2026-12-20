@echo off
setlocal EnableExtensions
cd /d "%~dp0\.."
if errorlevel 1 exit /b 1
if not exist "Log" mkdir "Log"

echo [진행률 0%%] 골키퍼 beyond-reach 상관관계 검증 준비
if not exist "native\target\release\open_football_standalone.exe" (
  echo [진행률 중단] Release 실행 파일이 없습니다. 먼저 기존 빌드 검증을 실행하세요.
  exit /b 2
)
echo [진행률 20%%] 기존 검증 완료된 Release 엔진으로 대표 경기 1회 실행
echo [진행률 30%%] 골키퍼 signed-arrival 및 KeeperBeyondReach 이벤트 수집
powershell -NoProfile -ExecutionPolicy Bypass -File "native\run_keeper_signed_arrival_runtime.ps1"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  echo [진행률 중단] 실행 또는 로그 분석 실패
  exit /b %RC%
)
echo [진행률 100%%] beyond-reach 상관관계 로그 생성 완료
echo 로그: Log\keeper_signed_arrival_runtime_latest.txt
echo 보고서: Log\keeper_signed_arrival_runtime_report.txt
exit /b 0

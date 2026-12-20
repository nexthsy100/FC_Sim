@echo off
setlocal EnableExtensions
cd /d "%~dp0\\.."
if errorlevel 1 exit /b 1
if not exist "Log" mkdir "Log"

echo [진행률 0%%] 골키퍼 signed-arrival 추적 검증 준비
echo [진행률 10%%] 수정된 Open Football 엔진 Release 빌드
cargo build --release --manifest-path "native\\Cargo.toml" --features standalone --bin open_football_standalone > "Log\\keeper_signed_arrival_build.txt" 2>&1
set "BUILD_RC=%ERRORLEVEL%"
if not "%BUILD_RC%"=="0" (
  echo [진행률 중단] Release 빌드 실패 - Log\\keeper_signed_arrival_build.txt 확인
  type "Log\\keeper_signed_arrival_build.txt"
  exit /b %BUILD_RC%
)
echo [진행률 40%%] Release 빌드 완료
echo [진행률 50%%] 대표 경기 1회 실행 및 signed-arrival 추적
powershell -NoProfile -ExecutionPolicy Bypass -File "native\\run_keeper_signed_arrival_runtime.ps1"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  echo [진행률 중단] 런타임 검증 실패 - Log\\keeper_signed_arrival_runtime_latest.txt 확인
  exit /b %RC%
)
echo [진행률 100%%] 검증 실행 완료
echo 로그: Log\\keeper_signed_arrival_runtime_latest.txt
echo 보고서: Log\\keeper_signed_arrival_runtime_report.txt
echo 빌드 로그: Log\\keeper_signed_arrival_build.txt
exit /b 0

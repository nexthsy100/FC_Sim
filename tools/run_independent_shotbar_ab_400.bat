@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim 400 Match Shot-Bar A/B

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
cd /d "%ROOT%" || goto :fail_root

echo [0%%] FC_SIM_INDEPENDENT_SHOTBAR_AB
echo ROOT=%ROOT%

for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" (
  echo [FAIL] 현재 브랜치가 balance/match-balance가 아닙니다.
  echo [INFO] main 또는 다른 브랜치에서는 실행하지 않습니다.
  goto :fail
)

where cargo >nul 2>&1
if errorlevel 1 (
  echo [FAIL] cargo 명령을 찾을 수 없습니다.
  goto :fail
)

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "RUN_ID=%%I"
set "OUT=Log\independent_shotbar_ab_%RUN_ID%"
mkdir "%OUT%" 2>nul
if not exist "%OUT%" (
  echo [FAIL] 로그 폴더를 만들지 못했습니다.
  goto :fail
)

set "RAW=%OUT%\full_console.txt"
set "DETAIL=%OUT%\match_details.txt"
set "MATCHES=%OUT%\match_records.txt"
set "A=%OUT%\group_0820.txt"
set "B=%OUT%\group_0900.txt"
set "SUMMARY=%OUT%\summary.txt"
set "ERROR=%OUT%\error.txt"

echo [10%%] CHECK_SOURCE_AND_PREPARE_LOGS
echo [20%%] RUNNING_400_MATCH_SIMULATION
echo [INFO] 상세 출력은 CMD에 뿌리지 않고 TXT로 저장합니다.
echo [INFO] 실행 중 CMD에는 상세 엔진 로그가 표시되지 않습니다.
echo [INFO] RAW_LOG=%RAW%

cargo test --release --manifest-path native/Cargo.toml --lib -- --ignored --exact fc_sim_halftime_balance_ab::run_200_independent_matches_0820_vs_0900 --nocapture --test-threads=1 > "%RAW%" 2>&1
set "RC=%ERRORLEVEL%"

echo [80%%] EXTRACT_TXT_REPORTS
findstr /l /c:"[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_" "%RAW%" > "%DETAIL%"
findstr /l /c:"[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_MATCH]" "%RAW%" > "%MATCHES%"
findstr /c:"group=A082" "%MATCHES%" > "%A%"
findstr /c:"group=B090" "%MATCHES%" > "%B%"
findstr /l /c:"[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_SUMMARY]" "%RAW%" > "%SUMMARY%"

if not "%RC%"=="0" (
  >"%ERROR%" echo STAGE=RUN_400_INDEPENDENT_LIVE_MATCHES
  >>"%ERROR%" echo EXIT_CODE=%RC%
  >>"%ERROR%" echo CAUSE=Rust test command failed. See full_console.txt for complete output.
  echo [FAIL] STAGE=RUN_400_INDEPENDENT_LIVE_MATCHES
  echo [FAIL] EXIT_CODE=%RC%
  echo [FAIL] 전체 원인 로그: %RAW%
  echo [FAIL] 마지막 로그 40줄:
  powershell -NoProfile -Command "Get-Content -LiteralPath '%RAW%' -Tail 40"
  echo [100%%] FAILED
  echo LOG_DIR=%OUT%
  exit /b %RC%
)

for /f %%I in ('find /c /v "" ^< "%A%"') do set "COUNT_A=%%I"
for /f %%I in ('find /c /v "" ^< "%B%"') do set "COUNT_B=%%I"
for /f %%I in ('find /c /v "" ^< "%SUMMARY%"') do set "COUNT_SUM=%%I"

if not "%COUNT_A%"=="200" (
  echo [FAIL] A082 경기 기록 수가 200이 아닙니다: %COUNT_A%
  goto :count_fail
)
if not "%COUNT_B%"=="200" (
  echo [FAIL] B090 경기 기록 수가 200이 아닙니다: %COUNT_B%
  goto :count_fail
)
if not "%COUNT_SUM%"=="2" (
  echo [FAIL] 요약 기록 수가 2가 아닙니다: %COUNT_SUM%
  goto :count_fail
)

echo [90%%] VERIFY_400_MATCH_RECORDS
echo [100%%] PASS - A082=200, B090=200, TOTAL=400
echo.
echo [SAVED TXT FILES]
echo FULL   : %RAW%
echo DETAIL : %DETAIL%
echo MATCHES: %MATCHES%
echo A082   : %A%
echo B090   : %B%
echo SUMMARY: %SUMMARY%
echo.
type "%SUMMARY%"
exit /b 0

:count_fail
>"%ERROR%" echo STAGE=VERIFY_400_MATCH_RECORDS
>>"%ERROR%" echo EXIT_CODE=1
>>"%ERROR%" echo CAUSE=Expected A082=200, B090=200, SUMMARY=2. Actual A082=%COUNT_A%, B090=%COUNT_B%, SUMMARY=%COUNT_SUM%.
echo [FAIL] STAGE=VERIFY_400_MATCH_RECORDS
echo [FAIL] EXIT_CODE=1
echo [FAIL] 원인: %ERROR%
echo [FAIL] 전체 로그 마지막 40줄:
powershell -NoProfile -Command "Get-Content -LiteralPath '%RAW%' -Tail 40"
echo LOG_DIR=%OUT%
exit /b 1

:fail_root
echo [FAIL] 프로젝트 루트 폴더에 접근할 수 없습니다.
:fail
echo STAGE=PRECHECK
echo EXIT_CODE=1
exit /b 1

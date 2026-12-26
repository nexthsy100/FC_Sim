@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim 10+10 Shotbar Comparison

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
cd /d "%ROOT%" || goto :fail_root

echo [0%%] FC_SIM_INDEPENDENT_SHOTBAR_10X10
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

set "RAW=%OUT%\shot_only.txt"
set "PLAYER_SHOTS=%OUT%\player_shots.txt"
set "TEAM_SHOTS=%OUT%\team_shots.txt"
set "RECONCILIATION=%OUT%\reconciliation.txt"
set "HOLD_REASONS=%OUT%\hold_reasons.txt"
set "DISTANCE_BANDS=%OUT%\distance_bands.txt"
set "OPPORTUNITY_BANDS=%OUT%\opportunity_bands.txt"
set "HOLD_TRACES=%OUT%\hold_traces.txt"
set "MATCHES=%OUT%\match_records.txt"
set "A=%OUT%\group_0820.txt"
set "B=%OUT%\group_0920.txt"
set "SUMMARY=%OUT%\summary.txt"
set "ERROR=%OUT%\error.txt"

echo [10%%] CHECK_SOURCE_AND_PREPARE_LOGS
echo [20%%] RUNNING_20_MATCH_COMPARISON
echo [INFO] 0.820 10경기와 0.920 10경기를 실행합니다. 동일한 10개 시드를 사용합니다.
echo [INFO] 실행 중 CMD에는 상세 엔진 로그가 표시되지 않습니다.
echo [INFO] SHOT_LOG=%RAW%

powershell -NoProfile -Command "$ErrorActionPreference='Continue'; & cargo test --quiet --release --manifest-path native/Cargo.toml --lib -- --ignored --exact fc_sim_halftime_balance_ab::run_10_matches_shotbar_0820_vs_0920 --nocapture --test-threads=1 2>&1 | ForEach-Object { $s=[string]$_; if ($s -match '^\[FC_SIM_PLAYER_SHOT\]|^\[FC_SIM_SHOT_|^\[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_(MATCH|SUMMARY)\]|^test result:|^error:|panicked at|FAILED|error\[E[0-9]+\]|^\s*--> |^\s*\||^\s*=\s*(note|help|warning|error):|^For more information') { $s } }; exit $LASTEXITCODE" > "%RAW%" 2>&1
set "RC=%ERRORLEVEL%"

echo [80%%] EXTRACT_TXT_REPORTS
findstr /l /c:"[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_MATCH]" "%RAW%" > "%MATCHES%"
findstr /l /c:"[FC_SIM_PLAYER_SHOT]" "%RAW%" > "%PLAYER_SHOTS%"
findstr /l /c:"[FC_SIM_SHOT_TEAM_TOTAL]" "%RAW%" > "%TEAM_SHOTS%"
findstr /l /c:"[FC_SIM_SHOT_RECONCILIATION]" "%RAW%" > "%RECONCILIATION%"
findstr /l /c:"[FC_SIM_SHOT_HOLD_REASONS]" "%RAW%" > "%HOLD_REASONS%"
findstr /l /c:"[FC_SIM_SHOT_DISTANCE_BAND]" "%RAW%" > "%DISTANCE_BANDS%"
findstr /l /c:"[FC_SIM_SHOT_OPPORTUNITY_BAND]" "%RAW%" > "%OPPORTUNITY_BANDS%"
findstr /l /c:"[FC_SIM_SHOT_HOLD_TRACE]" "%RAW%" > "%HOLD_TRACES%"
findstr /c:"group=A082" "%MATCHES%" > "%A%"
findstr /c:"group=B092" "%MATCHES%" > "%B%"
findstr /l /c:"[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_SUMMARY]" "%RAW%" > "%SUMMARY%"

if not "%RC%"=="0" (
  >"%ERROR%" echo STAGE=RUN_1_LIVE_MATCH
  >>"%ERROR%" echo EXIT_CODE=%RC%
  >>"%ERROR%" echo CAUSE=Rust test command failed. shot_only.txt retains compiler diagnostics and source context.
  echo [FAIL] STAGE=RUN_1_LIVE_MATCH
  echo [FAIL] EXIT_CODE=%RC%
  echo [FAIL] 필터링된 로그: %RAW%
  echo [FAIL] 마지막 로그 40줄:
  powershell -NoProfile -Command "Get-Content -LiteralPath '%RAW%' -Tail 40"
  echo [100%%] FAILED
  echo LOG_DIR=%OUT%
  exit /b %RC%
)

for /f %%I in ('find /c /v "" ^< "%A%"') do set "COUNT_A=%%I"
for /f %%I in ('find /c /v "" ^< "%B%"') do set "COUNT_B=%%I"
for /f %%I in ('find /c /v "" ^< "%SUMMARY%"') do set "COUNT_SUM=%%I"
for /f %%I in ('find /c /v "" ^< "%PLAYER_SHOTS%"') do set "COUNT_PLAYER=%%I"
for /f %%I in ('find /c /v "" ^< "%TEAM_SHOTS%"') do set "COUNT_TEAM=%%I"
for /f %%I in ('find /c /v "" ^< "%RECONCILIATION%"') do set "COUNT_RECON=%%I"
for /f %%I in ('find /c /v "" ^< "%HOLD_REASONS%"') do set "COUNT_HOLD=%%I"
for /f %%I in ('find /c /v "" ^< "%DISTANCE_BANDS%"') do set "COUNT_DISTANCE=%%I"

if not "%COUNT_A%"=="10" (
  echo [FAIL] A082 경기 기록 수가 10이 아닙니다: %COUNT_A%
  goto :count_fail
)
if not "%COUNT_B%"=="10" (
  echo [FAIL] B092 경기 기록 수가 10이 아닙니다: %COUNT_B%
  goto :count_fail
)
if not "%COUNT_SUM%"=="2" (
  echo [FAIL] 요약 기록 수가 2가 아닙니다: %COUNT_SUM%
  goto :count_fail
)
if "%COUNT_PLAYER%"=="0" (
  echo [FAIL] 선수별 슈팅 기록이 없습니다.
  goto :count_fail
)
if not "%COUNT_RECON%"=="20" (
  echo [FAIL] 경기별 슈팅 진단 대조 기록이 20개가 아닙니다: %COUNT_RECON%
  goto :count_fail
)
if not "%COUNT_TEAM%"=="40" (
  echo [FAIL] 팀별 슈팅 합계가 40개가 아닙니다: %COUNT_TEAM%
  goto :count_fail
)
if not "%COUNT_HOLD%"=="40" (
  echo [FAIL] 전후반 슈팅 보류 사유 기록이 40개가 아닙니다: %COUNT_HOLD%
  goto :count_fail
)
if not "%COUNT_DISTANCE%"=="240" (
  echo [FAIL] 전후반 거리 구간 기록이 240개가 아닙니다: %COUNT_DISTANCE%
  goto :count_fail
)

echo [90%%] VERIFY_20_MATCH_RECORD
echo [100%%] PASS - A082=10, B092=10, TOTAL=20, PLAYER_SHOT_ROWS=%COUNT_PLAYER%, TEAM_ROWS=%COUNT_TEAM%, RECONCILIATION_ROWS=%COUNT_RECON%, HOLD_REASON_ROWS=%COUNT_HOLD%, DISTANCE_ROWS=%COUNT_DISTANCE%
echo.
echo [SAVED TXT FILES]
echo SHOT LOG: %RAW%
echo PLAYERS : %PLAYER_SHOTS%
echo TEAMS   : %TEAM_SHOTS%
echo RECON   : %RECONCILIATION%
echo HOLDS   : %HOLD_REASONS%
echo DISTANCE: %DISTANCE_BANDS%
echo OPPORTUNITY: %OPPORTUNITY_BANDS%
echo HOLD TRACE: %HOLD_TRACES%
echo MATCHES: %MATCHES%
echo A082   : %A%
echo B092   : %B%
echo SUMMARY: %SUMMARY%
echo.
type "%SUMMARY%"
exit /b 0

:count_fail
>"%ERROR%" echo STAGE=VERIFY_1_MATCH_RECORD
>>"%ERROR%" echo EXIT_CODE=1
>>"%ERROR%" echo CAUSE=Expected A082=10, B092=10, SUMMARY=2, PLAYER_SHOT_ROWS greater than 0, TEAM_ROWS=40, RECONCILIATION_ROWS=20, HOLD_REASON_ROWS=40, DISTANCE_ROWS=240. Actual A082=%COUNT_A%, B092=%COUNT_B%, SUMMARY=%COUNT_SUM%, PLAYER_SHOT_ROWS=%COUNT_PLAYER%, TEAM_ROWS=%COUNT_TEAM%, RECONCILIATION_ROWS=%COUNT_RECON%, HOLD_REASON_ROWS=%COUNT_HOLD%, DISTANCE_ROWS=%COUNT_DISTANCE%.
echo [FAIL] STAGE=VERIFY_1_MATCH_RECORD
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

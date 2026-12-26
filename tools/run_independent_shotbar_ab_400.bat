@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim 10+10 Shotbar Comparison

set "ROOT=%~dp0.."
for %%R in ("%ROOT%") do set "ROOT=%%~fR"
cd /d "%ROOT%"
if errorlevel 1 goto :fail_root

echo [0%%] FC_SIM_INDEPENDENT_SHOTBAR_10X10
echo ROOT=%ROOT%

for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" (
  echo [FAIL] Wrong branch. Required: balance/match-balance
  goto :fail
)

where cargo >nul 2>&1
if errorlevel 1 (
  echo [FAIL] cargo command not found.
  goto :fail
)

if not exist "Log" mkdir "Log"
for /f "delims=" %%T in ('powershell.exe -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "RUN_ID=%%T"
if not defined RUN_ID (
  echo [FAIL] Could not create run timestamp.
  goto :fail
)

set "OUT=Log\independent_shotbar_ab_%RUN_ID%"
mkdir "%OUT%" 2>nul
if not exist "%OUT%" goto :fail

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

echo [10%%] PRECHECK_OK
echo [20%%] RUNNING_20_MATCH_COMPARISON
echo [INFO] Running 10 matches at 0.820 and 10 at 0.920.
echo [INFO] Full Cargo output is saved to %RAW%

cargo test --quiet --release --manifest-path native/Cargo.toml --lib -- --ignored --exact fc_sim_halftime_balance_ab::run_10_matches_shotbar_0820_vs_0920 --nocapture --test-threads=1 > "%RAW%" 2>&1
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
  >>"%ERROR%" echo CAUSE=Cargo test failed. See shot_only.txt.
  echo [FAIL] Cargo test failed. EXIT_CODE=%RC%
  echo [INFO] Last 40 lines:
  powershell.exe -NoProfile -Command "Get-Content -LiteralPath '%RAW%' -Tail 40"
  echo LOG_DIR=%OUT%
  exit /b %RC%
)

for /f %%N in ('find /c /v "" ^< "%A%"') do set "COUNT_A=%%N"
for /f %%N in ('find /c /v "" ^< "%B%"') do set "COUNT_B=%%N"
for /f %%N in ('find /c /v "" ^< "%SUMMARY%"') do set "COUNT_SUM=%%N"
for /f %%N in ('find /c /v "" ^< "%PLAYER_SHOTS%"') do set "COUNT_PLAYER=%%N"
for /f %%N in ('find /c /v "" ^< "%TEAM_SHOTS%"') do set "COUNT_TEAM=%%N"
for /f %%N in ('find /c /v "" ^< "%RECONCILIATION%"') do set "COUNT_RECON=%%N"
for /f %%N in ('find /c /v "" ^< "%HOLD_REASONS%"') do set "COUNT_HOLD=%%N"
for /f %%N in ('find /c /v "" ^< "%DISTANCE_BANDS%"') do set "COUNT_DISTANCE=%%N"

if not "%COUNT_A%"=="10" goto :count_fail
if not "%COUNT_B%"=="10" goto :count_fail
if not "%COUNT_SUM%"=="2" goto :count_fail
if "%COUNT_PLAYER%"=="0" goto :count_fail
if not "%COUNT_RECON%"=="20" goto :count_fail
if not "%COUNT_TEAM%"=="40" goto :count_fail
if not "%COUNT_HOLD%"=="40" goto :count_fail
if not "%COUNT_DISTANCE%"=="240" goto :count_fail

echo [100%%] PASS - A082=10 B092=10 TOTAL=20
echo PLAYER_SHOT_ROWS=%COUNT_PLAYER% TEAM_ROWS=%COUNT_TEAM% RECON_ROWS=%COUNT_RECON%
echo HOLD_ROWS=%COUNT_HOLD% DISTANCE_ROWS=%COUNT_DISTANCE%
echo LOG_DIR=%OUT%
type "%SUMMARY%"
exit /b 0

:count_fail
>"%ERROR%" echo STAGE=VERIFY_20_MATCH_RECORD
>>"%ERROR%" echo EXIT_CODE=1
>>"%ERROR%" echo CAUSE=A082=%COUNT_A%, B092=%COUNT_B%, SUMMARY=%COUNT_SUM%, PLAYER=%COUNT_PLAYER%, TEAM=%COUNT_TEAM%, RECON=%COUNT_RECON%, HOLD=%COUNT_HOLD%, DISTANCE=%COUNT_DISTANCE%
echo [FAIL] STAGE=VERIFY_20_MATCH_RECORD
type "%ERROR%"
echo LOG_DIR=%OUT%
exit /b 1

:fail_root
echo [FAIL] Cannot access project root.
:fail
echo STAGE=PRECHECK
echo EXIT_CODE=1
exit /b 1

@echo off
setlocal EnableExtensions EnableDelayedExpansion

rem Stage 3 combined run: three independent 10-fixture batches (30 total).
rem Each child run writes to its own unique Log folder and keeps its own audit evidence.
set "FC_SIM_BATCH_MODE=1"

echo ============================================================
echo FC_Sim Shot Outcome Stage 3 - combined validation
echo BATCH_1_FIXTURE_OFFSET=0
echo BATCH_2_FIXTURE_OFFSET=10
echo BATCH_3_FIXTURE_OFFSET=20
echo TOTAL_FIXTURES=30
echo ============================================================

call tools\run_shot_outcome_live_validation.bat 0
if errorlevel 1 (
  echo [FAIL] FIXTURES_0_TO_9
  echo EXIT_CODE=!ERRORLEVEL!
  exit /b !ERRORLEVEL!
)

call tools\run_shot_outcome_live_validation.bat 10
if errorlevel 1 (
  echo [FAIL] FIXTURES_10_TO_19
  echo EXIT_CODE=!ERRORLEVEL!
  exit /b !ERRORLEVEL!
)

call tools\run_shot_outcome_live_validation.bat 20
if errorlevel 1 (
  echo [FAIL] FIXTURES_20_TO_29
  echo EXIT_CODE=!ERRORLEVEL!
  exit /b !ERRORLEVEL!
)

echo.
echo ============================================================
echo [PASS] ALL_THREE_10_MATCH_BATCHES_COMPLETED
echo TOTAL_FIXTURES=30
echo Review all three Log\shot_outcome_live_validation_* folders.
echo EXIT_CODE=0
echo ============================================================
exit /b 0

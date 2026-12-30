@echo off
setlocal EnableExtensions EnableDelayedExpansion

rem Stage 3 combined run: first 10 fixtures, then the next 10.
rem Each child run writes to its own unique Log folder and keeps its own audit evidence.
set "FC_SIM_BATCH_MODE=1"

echo ============================================================
echo FC_Sim Shot Outcome Stage 3 - combined validation
echo BATCH_1_FIXTURE_OFFSET=0
echo BATCH_2_FIXTURE_OFFSET=10
echo ============================================================

call tools\run_shot_outcome_live_validation.bat 0
if errorlevel 1 (
  echo [FAIL] FIRST_10_FIXTURES
  echo EXIT_CODE=!ERRORLEVEL!
  exit /b !ERRORLEVEL!
)

call tools\run_shot_outcome_live_validation.bat 10
if errorlevel 1 (
  echo [FAIL] SECOND_10_FIXTURES
  echo EXIT_CODE=!ERRORLEVEL!
  exit /b !ERRORLEVEL!
)

echo.
echo ============================================================
echo [PASS] BOTH_10_MATCH_BATCHES_COMPLETED
echo TOTAL_FIXTURES=20
echo Review both Log\shot_outcome_live_validation_* folders.
echo EXIT_CODE=0
echo ============================================================
exit /b 0

@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "LOG=%CD%\Log\goal_kick_handover_verify.txt"
set "TEST_LOG=%CD%\Log\goal_kick_handover_test.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1
if exist "%TEST_LOG%" del "%TEST_LOG%" >nul 2>&1

echo [0%%] Goal-kick real-match handover verification
echo [INFO] PROJECT=%CD%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo [INFO] SCOPE=full FootballEngine tick through keeper handover and release
echo [INFO] RELEASE_DLL_REBUILD=NOT_REQUIRED
echo [INFO] GODOT_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=UNIT_TEST_ONLY

echo.
echo ============================================================
echo [50%%] STAGE=GOAL_KICK_REAL_MATCH_HANDOVER
echo ============================================================
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core a_goal_kick_is_his_until_he_plays_it > "%TEST_LOG%" 2>&1
set "TEST_RC=%ERRORLEVEL%"
if not "%TEST_RC%"=="0" goto test_failed

findstr /C:"a_goal_kick_is_his_until_he_plays_it ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto marker_failed

(
  echo FC_SIM GOAL KICK REAL-MATCH HANDOVER VERIFICATION
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo TEST_EXIT_CODE=%TEST_RC%
  echo RESULT=PASS
  echo RELEASE_DLL_REBUILD=NOT_REQUIRED
  echo GODOT_LAUNCH=NOT_REQUIRED
  echo MATCH_SIMULATION=UNIT_TEST_ONLY
  echo.
  type "%TEST_LOG%"
) > "%LOG%"

echo.
echo [100%%] PASS: GOAL_KICK_REAL_MATCH_HANDOVER_VERIFIED
echo [PASS] Full match tick hands the goal kick to its keeper
echo [PASS] Keeper's own touch preserves the unplayed marker
echo [PASS] Releasing the kick clears the marker
echo [INFO] RELEASE_DLL_REBUILD=NOT_REQUIRED
echo [INFO] GODOT_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=UNIT_TEST_ONLY
echo LOG=%LOG%
echo TEST_LOG=%TEST_LOG%
exit /b 0

:test_failed
set "FAIL_RC=%TEST_RC%"
echo FAILED STAGE: GOAL_KICK_REAL_MATCH_HANDOVER
echo EXIT_CODE: %TEST_RC%
echo CAUSE: Full match-tick goal-kick handover test failed.
goto show_failure

:marker_failed
set "FAIL_RC=1"
echo FAILED STAGE: TEST_RESULT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected PASS marker is missing.
goto show_failure

:show_failure
echo LOG: %TEST_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%TEST_LOG%' -Tail 120"
exit /b %FAIL_RC%

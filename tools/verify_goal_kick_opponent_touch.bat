@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "LOG=%CD%\Log\goal_kick_opponent_touch_verify.txt"
set "TEST_LOG=%CD%\Log\goal_kick_opponent_touch_test.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1
if exist "%TEST_LOG%" del "%TEST_LOG%" >nul 2>&1

echo [0%%] Goal-kick opponent-touch rule verification
echo [INFO] PROJECT=%CD%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo [INFO] SCOPE=record_touch clears goal_kick_taker when another player touches
echo [INFO] RELEASE_DLL_REBUILD=NOT_REQUIRED
echo [INFO] GODOT_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED

echo.
echo ============================================================
echo [50%%] STAGE=GOAL_KICK_OPPONENT_TOUCH_TEST
echo ============================================================
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core anybody_elses_touch_ends_the_goal_kick > "%TEST_LOG%" 2>&1
set "TEST_RC=%ERRORLEVEL%"
if not "%TEST_RC%"=="0" goto test_failed

findstr /C:"anybody_elses_touch_ends_the_goal_kick ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto marker_failed

(
  echo FC_SIM GOAL KICK OPPONENT TOUCH VERIFICATION
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo TEST_EXIT_CODE=%TEST_RC%
  echo RESULT=PASS
  echo RELEASE_DLL_REBUILD=NOT_REQUIRED
  echo GODOT_LAUNCH=NOT_REQUIRED
  echo MATCH_SIMULATION=NOT_EXECUTED
  echo.
  type "%TEST_LOG%"
) > "%LOG%"

echo.
echo [100%%] PASS: GOAL_KICK_OPPONENT_TOUCH_RULE_VERIFIED
echo [PASS] Another player's touch clears goal_kick_taker
echo [INFO] This focused test does not simulate the keeper's approach or run-up.
echo [INFO] Full restart hand-over remains covered by separate integration tests.
echo [INFO] RELEASE_DLL_REBUILD=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
echo LOG=%LOG%
echo TEST_LOG=%TEST_LOG%
exit /b 0

:test_failed
set "FAIL_RC=%TEST_RC%"
echo FAILED STAGE: GOAL_KICK_OPPONENT_TOUCH_TEST
echo EXIT_CODE: %TEST_RC%
echo CAUSE: The opponent-touch rule test failed.
goto show_failure

:marker_failed
set "FAIL_RC=1"
echo FAILED STAGE: TEST_RESULT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected PASS marker is missing.
goto show_failure

:show_failure
echo LOG: %TEST_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%TEST_LOG%' -Tail 100"
exit /b %FAIL_RC%

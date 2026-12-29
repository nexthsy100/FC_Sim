@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "LOG=%CD%\Log\goal_kick_handover_verify.txt"
set "TEST_LOG=%CD%\Log\goal_kick_handover_test.txt"
set "AREA_LOG=%CD%\Log\goal_kick_area_retreat_test.txt"
set "BOUND_LOG=%CD%\Log\goal_kick_immediate_placement_test.txt"
set "RELEASE_LOG=%CD%\Log\goal_kick_release_test.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1
if exist "%TEST_LOG%" del "%TEST_LOG%" >nul 2>&1
if exist "%AREA_LOG%" del "%AREA_LOG%" >nul 2>&1
if exist "%BOUND_LOG%" del "%BOUND_LOG%" >nul 2>&1
if exist "%RELEASE_LOG%" del "%RELEASE_LOG%" >nul 2>&1

echo [0%%] Goal-kick real-match handover verification
echo [INFO] PROJECT=%CD%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo [INFO] SCOPE=goal-kick area retreat, real FootballEngine handover and release
echo [INFO] RELEASE_DLL_REBUILD=REQUIRED_AFTER_TESTS
echo [INFO] GODOT_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=UNIT_TEST_ONLY

echo.
echo ============================================================
echo [30%%] STAGE=GOAL_KICK_AREA_RETREAT
echo ============================================================
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core a_goal_kick_shape_is_formed_after_retreat_stations > "%AREA_LOG%" 2>&1
set "AREA_RC=%ERRORLEVEL%"
if not "%AREA_RC%"=="0" goto area_test_failed

findstr /C:"a_goal_kick_shape_is_formed_after_retreat_stations ... ok" "%AREA_LOG%" >nul
if errorlevel 1 goto area_marker_failed

echo.
echo ============================================================
echo [50%%] STAGE=GOAL_KICK_IMMEDIATE_PLACEMENT
echo ============================================================
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core a_shot_that_goes_wide_is_staged_at_the_goal_kick_spot > "%BOUND_LOG%" 2>&1
set "BOUND_RC=%ERRORLEVEL%"
if not "%BOUND_RC%"=="0" goto bound_test_failed
findstr /C:"a_shot_that_goes_wide_is_staged_at_the_goal_kick_spot ... ok" "%BOUND_LOG%" >nul
if errorlevel 1 goto bound_marker_failed

echo.
echo ============================================================
echo [70%%] STAGE=GOAL_KICK_REAL_MATCH_HANDOVER
echo ============================================================
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core a_goal_kick_is_his_until_he_plays_it > "%TEST_LOG%" 2>&1
set "TEST_RC=%ERRORLEVEL%"
if not "%TEST_RC%"=="0" goto test_failed

findstr /C:"a_goal_kick_is_his_until_he_plays_it ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto marker_failed

echo.
echo ============================================================
echo [90%%] STAGE=GOAL_KICK_LIVE_RELEASE
echo ============================================================
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core the_keeper_waits_over_his_goal_kick_and_kicks_it_off_the_grass > "%RELEASE_LOG%" 2>&1
set "RELEASE_RC=%ERRORLEVEL%"
if not "%RELEASE_RC%"=="0" goto release_test_failed
findstr /C:"the_keeper_waits_over_his_goal_kick_and_kicks_it_off_the_grass ... ok" "%RELEASE_LOG%" >nul
if errorlevel 1 goto release_marker_failed

(
  echo FC_SIM GOAL KICK REAL-MATCH HANDOVER VERIFICATION
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo AREA_TEST_EXIT_CODE=%AREA_RC%
  echo SETUP_CEILING_TEST_EXIT_CODE=%BOUND_RC%
  echo HANDOVER_TEST_EXIT_CODE=%TEST_RC%
  echo RELEASE_TEST_EXIT_CODE=%RELEASE_RC%
  echo RESULT=PASS
  echo.
  echo ===== GOAL KICK AREA RETREAT TEST =====
  type "%AREA_LOG%"
  echo.
  echo ===== GOAL-KICK SETUP CEILING TEST =====
  type "%BOUND_LOG%"
  echo.
  echo ===== REAL-MATCH HANDOVER TEST =====
  echo RELEASE_DLL_REBUILD=REQUIRED_AFTER_TESTS
  echo GODOT_LAUNCH=NOT_REQUIRED
  echo MATCH_SIMULATION=UNIT_TEST_ONLY
  echo.
  type "%TEST_LOG%"
  echo.
  echo ===== LIVE GOAL KICK RELEASE TEST =====
  type "%RELEASE_LOG%"
) > "%LOG%"

echo.
echo [100%%] PASS: GOAL_KICK_REAL_MATCH_HANDOVER_VERIFIED
echo [PASS] Opponents are moved outside the goal-kick penalty area
echo [PASS] Goal-kick retreat stations produce a legally formed restart
echo [PASS] Goal-kick ball and keeper are queued at the legal restart spot
echo [PASS] Full match tick hands the goal kick to its keeper
echo [PASS] Keeper's own touch preserves the unplayed marker
echo [PASS] Releasing the kick clears the marker
echo [PASS] Keeper takes and releases the goal kick off the grass
echo [INFO] RELEASE_DLL_REBUILD=REQUIRED_AFTER_TESTS
echo [INFO] GODOT_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=UNIT_TEST_ONLY
echo LOG=%LOG%
echo TEST_LOG=%TEST_LOG%
echo AREA_LOG=%AREA_LOG%
echo BOUND_LOG=%BOUND_LOG%
echo RELEASE_LOG=%RELEASE_LOG%
exit /b 0

:area_test_failed
set "FAIL_RC=%AREA_RC%"
echo FAILED STAGE: GOAL_KICK_AREA_RETREAT
echo EXIT_CODE: %AREA_RC%
echo CAUSE: Goal-kick penalty-area retreat test failed.
echo LOG: %AREA_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%AREA_LOG%' -Tail 120"
exit /b %FAIL_RC%

:area_marker_failed
set "FAIL_RC=1"
echo FAILED STAGE: GOAL_KICK_AREA_RETREAT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected goal-kick area-retreat PASS marker is missing.
echo LOG: %AREA_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%AREA_LOG%' -Tail 120"
exit /b %FAIL_RC%

:bound_test_failed
set "FAIL_RC=%BOUND_RC%"
echo FAILED STAGE: GOAL_KICK_IMMEDIATE_PLACEMENT
echo EXIT_CODE: %BOUND_RC%
echo CAUSE: Goal-kick immediate placement test failed.
echo LOG: %BOUND_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%BOUND_LOG%' -Tail 120"
exit /b %FAIL_RC%

:bound_marker_failed
set "FAIL_RC=1"
echo FAILED STAGE: GOAL_KICK_IMMEDIATE_PLACEMENT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected immediate-placement PASS marker is missing.
echo LOG: %BOUND_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%BOUND_LOG%' -Tail 120"
exit /b %FAIL_RC%

:release_test_failed
set "FAIL_RC=%RELEASE_RC%"
echo FAILED STAGE: GOAL_KICK_LIVE_RELEASE
echo EXIT_CODE: %RELEASE_RC%
echo CAUSE: Keeper did not complete the live goal-kick release test.
echo LOG: %RELEASE_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%RELEASE_LOG%' -Tail 120"
exit /b %FAIL_RC%

:release_marker_failed
set "FAIL_RC=1"
echo FAILED STAGE: GOAL_KICK_LIVE_RELEASE_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected live goal-kick release PASS marker is missing.
echo LOG: %RELEASE_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%RELEASE_LOG%' -Tail 120"
exit /b %FAIL_RC%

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

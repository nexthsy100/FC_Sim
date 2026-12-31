@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=PROJECT_ROOT EXIT_CODE=1 CAUSE=Cannot enter project root.
    exit /b 1
)
if not exist "Log" mkdir "Log"

set "CURRENT_BRANCH="
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="upgrade/open-football-2.0.0" (
    echo [FAIL] STAGE=BRANCH_CHECK EXIT_CODE=2 CAUSE=Expected upgrade/open-football-2.0.0, found %CURRENT_BRANCH%.
    exit /b 2
)

set "LOG=Log\dead_ball_immediate_staging_verify.txt"
set "GOAL_LOG=Log\dead_ball_goal_kick_test.txt"
set "CORNER_LOG=Log\dead_ball_corner_test.txt"
set "THROW_LOG=Log\dead_ball_throw_in_test.txt"
set "FREE_LOG=Log\dead_ball_free_kick_test.txt"
set "PENALTY_LOG=Log\dead_ball_penalty_test.txt"
for %%F in ("%LOG%" "%GOAL_LOG%" "%CORNER_LOG%" "%THROW_LOG%" "%FREE_LOG%" "%PENALTY_LOG%") do if exist "%%~F" del "%%~F" >nul 2>&1

echo [0/6] Immediate dead-ball staging verification
echo [INFO] BRANCH=%CURRENT_BRANCH%
echo [INFO] SCOPE=goal kick, corner, throw-in, free kick and penalty staging
echo [INFO] MATCH_SIMULATION=FOCUSED_UNIT_TESTS_ONLY
> "%LOG%" echo FC_SIM IMMEDIATE DEAD-BALL STAGING VERIFICATION
>> "%LOG%" echo BRANCH=%CURRENT_BRANCH%
>> "%LOG%" echo STARTED=%DATE% %TIME%

echo.
echo [1/5] Goal kick immediate placement
cargo test --locked --manifest-path "vendor\open-football\Cargo.toml" -p core --lib a_shot_that_goes_wide_is_staged_at_the_goal_kick_spot -- --test-threads=1 > "%GOAL_LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto goal_failed
findstr /C:"a_shot_that_goes_wide_is_staged_at_the_goal_kick_spot ... ok" "%GOAL_LOG%" >nul
if errorlevel 1 goto goal_marker_failed
>> "%LOG%" echo GOAL_KICK=PASS

echo [2/5] Corner immediate placement
cargo test --locked --manifest-path "vendor\open-football\Cargo.toml" -p core --lib awarding_a_corner_places_the_ball_and_shape_immediately -- --test-threads=1 > "%CORNER_LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto corner_failed
findstr /C:"awarding_a_corner_places_the_ball_and_shape_immediately ... ok" "%CORNER_LOG%" >nul
if errorlevel 1 goto corner_marker_failed
>> "%LOG%" echo CORNER=PASS

echo [3/5] Throw-in immediate placement
cargo test --locked --manifest-path "vendor\open-football\Cargo.toml" -p core --lib the_throw_in_taker_and_team_are_staged_immediately -- --test-threads=1 > "%THROW_LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto throw_failed
findstr /C:"the_throw_in_taker_and_team_are_staged_immediately ... ok" "%THROW_LOG%" >nul
if errorlevel 1 goto throw_marker_failed
>> "%LOG%" echo THROW_IN=PASS

echo [4/5] Free-kick stations remain staged
cargo test --locked --manifest-path "vendor\open-football\Cargo.toml" -p core --lib stations_are_kept_while_the_free_kick_waits -- --test-threads=1 > "%FREE_LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto free_failed
findstr /C:"stations_are_kept_while_the_free_kick_waits ... ok" "%FREE_LOG%" >nul
if errorlevel 1 goto free_marker_failed
>> "%LOG%" echo FREE_KICK=PASS

echo [5/5] Penalty stations remain staged
cargo test --locked --manifest-path "vendor\open-football\Cargo.toml" -p core --lib penalty_stations_stay_snapped_through_light_tick_movement -- --test-threads=1 > "%PENALTY_LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto penalty_failed
findstr /C:"penalty_stations_stay_snapped_through_light_tick_movement ... ok" "%PENALTY_LOG%" >nul
if errorlevel 1 goto penalty_marker_failed
>> "%LOG%" echo PENALTY=PASS

>> "%LOG%" echo RESULT=PASS
>> "%LOG%" echo FINISHED=%DATE% %TIME%
echo.
echo [PASS] IMMEDIATE_DEAD_BALL_STAGING_VERIFIED
echo [PASS] Goal kick, corner and throw-in use direct placement
echo [PASS] Free-kick and penalty stations remain staged
echo [INFO] No full match simulation was run.
echo LOG=%CD%\%LOG%
echo GOAL_LOG=%CD%\%GOAL_LOG%
echo CORNER_LOG=%CD%\%CORNER_LOG%
echo THROW_LOG=%CD%\%THROW_LOG%
echo FREE_LOG=%CD%\%FREE_LOG%
echo PENALTY_LOG=%CD%\%PENALTY_LOG%
exit /b 0

:goal_failed
set "FAIL_LOG=%GOAL_LOG%"
goto failed
:goal_marker_failed
set "FAIL_LOG=%GOAL_LOG%"
set "RC=1"
goto failed
:corner_failed
set "FAIL_LOG=%CORNER_LOG%"
goto failed
:corner_marker_failed
set "FAIL_LOG=%CORNER_LOG%"
set "RC=1"
goto failed
:throw_failed
set "FAIL_LOG=%THROW_LOG%"
goto failed
:throw_marker_failed
set "FAIL_LOG=%THROW_LOG%"
set "RC=1"
goto failed
:free_failed
set "FAIL_LOG=%FREE_LOG%"
goto failed
:free_marker_failed
set "FAIL_LOG=%FREE_LOG%"
set "RC=1"
goto failed
:penalty_failed
set "FAIL_LOG=%PENALTY_LOG%"
goto failed
:penalty_marker_failed
set "FAIL_LOG=%PENALTY_LOG%"
set "RC=1"
:failed
>> "%LOG%" echo RESULT=FAIL
>> "%LOG%" echo FAIL_EXIT_CODE=%RC%
>> "%LOG%" echo FAIL_LOG=%FAIL_LOG%
echo [FAIL] STAGE=FOCUSED_RESTART_TEST EXIT_CODE=%RC%
echo [CAUSE] Immediate dead-ball staging test failed or PASS marker was missing.
echo [LOG] %FAIL_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%FAIL_LOG%' -Tail 100"
echo [SUMMARY] %LOG%
exit /b %RC%

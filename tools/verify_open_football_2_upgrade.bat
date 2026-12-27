@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Open Football 2.0.0 Upgrade Verification

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "CORE=%ROOT%\vendor\open-football\src\core\Cargo.toml"
set "LOG_DIR=%ROOT%\Log"
set "LOG=%LOG_DIR%\open_football_2_upgrade_verify.txt"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE=Not started"

cd /d "%ROOT%" || (
 set "STAGE=ENTER_PROJECT"
 set "CAUSE=Could not enter project root."
 goto :failed
)
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
> "%LOG%" echo [FC_Sim] Open Football 2.0.0 upgrade verification
>> "%LOG%" echo [INFO] No full match simulation; bounded lifecycle unit test runs at most two ticks.
>> "%LOG%" echo [INFO] Expected branch=upgrade/open-football-2.0.0

echo [0%%] OPEN_FOOTBALL_2_UPGRADE_VERIFY
echo ROOT=%ROOT%
echo LOG=%LOG%

set "STAGE=CHECK_BRANCH"
echo [10%%] CHECK_BRANCH
for /f %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="upgrade/open-football-2.0.0" (
 set "CAUSE=Expected upgrade/open-football-2.0.0; found %CURRENT_BRANCH%."
 goto :failed
)

set "STAGE=CHECK_TOOLCHAIN"
echo [15%%] CHECK_TOOLCHAIN
where cargo >nul 2>&1
if errorlevel 1 (
 set "CAUSE=Rust Cargo was not found in PATH."
 goto :failed
)
if not exist "%GODOT_EXE%" (
 set "CAUSE=Godot 4.7.2 not found: %GODOT_EXE%"
 goto :failed
)
>> "%LOG%" echo [INFO] GODOT_EXE=%GODOT_EXE%

set "STAGE=FC_USER_ACTION_TESTS"
echo [25%%] FC_USER_ACTION_TESTS
cargo test --locked --manifest-path "%CORE%" --lib fc_user_action_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Open Football 2.0.0 FC user-action tests or core compilation failed."
 goto :failed
)

set "STAGE=LIFECYCLE_BOUNDED_ADVANCE_TESTS"
echo [29%%] LIFECYCLE_BOUNDED_ADVANCE_TESTS
cargo test --locked --manifest-path "%CORE%" --lib bounded_advance_preserves_period_state_across_calls >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Bounded LiveMatchSession advance did not preserve period state across calls."
 goto :failed
)

set "STAGE=GOAL_SIGHT_CORRIDOR_DIAG_TESTS"
echo [32%%] GOAL_SIGHT_CORRIDOR_DIAG_TESTS
cargo test --locked --manifest-path "%CORE%" --lib --features match-logs goal_sight_corridor_diag_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Diagnostic-only GoalSight corridor census regression test or core compilation failed."
 goto :failed
)

set "STAGE=STALE_OWNER_RELEASE_TESTS"
echo [36%%] STALE_OWNER_RELEASE_TESTS
cargo test --locked --manifest-path "%CORE%" --lib stale_owner_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=FC_Sim stale-owner release regression test or core compilation failed."
 goto :failed
)

set "STAGE=KEEPER_BEYOND_REACH_DIAG_CONTRACT"
echo [38%%] KEEPER_BEYOND_REACH_DIAG_CONTRACT
set "SAVE_DIAG=%ROOT%\vendor\open-football\src\core\src\match\engine\ball\ball\contest\save.rs"
findstr /C:"tick={} shooter_id={}" "%SAVE_DIAG%" >nul
if errorlevel 1 (
 set "CAUSE=KeeperBeyondReach diagnostic does not emit the shot tick and shooter identity fields."
 goto :failed
)
findstr /C:"self.last_shot_struck_tick" "%SAVE_DIAG%" >nul
if errorlevel 1 (
 set "CAUSE=KeeperBeyondReach diagnostic is not connected to Ball::last_shot_struck_tick."
 goto :failed
)
findstr /C:".last_shot_shooter_id" "%SAVE_DIAG%" >nul
if errorlevel 1 (
 set "CAUSE=KeeperBeyondReach diagnostic is not connected to Ball::last_shot_shooter_id."
 goto :failed
)
findstr /C:"tick=unavailable shooter_id=unavailable" "%SAVE_DIAG%" >nul
if not errorlevel 1 (
 set "CAUSE=KeeperBeyondReach diagnostic still contains the lossy unavailable placeholder."
 goto :failed
)
>> "%LOG%" echo [PASS] KeeperBeyondReach logs Ball::last_shot_struck_tick and Ball::last_shot_shooter_id.

set "STAGE=SHOT_FATE_RESTART_STATE_CONTRACT"
echo [39%%] SHOT_FATE_RESTART_STATE_CONTRACT
set "BALL_TICK=%ROOT%\vendor\open-football\src\core\src\match\engine\ball\ball\tick.rs"
findstr /C:"self.awaiting_restart.is_some()" "%BALL_TICK%" >nul
if errorlevel 1 (
 set "CAUSE=ShotFate does not use the armed AwaitedRestart state to classify out-of-play."
 goto :failed
)
findstr /C:"pass_origin_restart != PassOriginRestart::OpenPlay" "%BALL_TICK%" >nul
if not errorlevel 1 (
 set "CAUSE=ShotFate incorrectly treats persistent pass_origin_restart metadata as an out-of-play signal."
 goto :failed
)
>> "%LOG%" echo [PASS] ShotFate uses the armed AwaitedRestart state; persistent restart-origin metadata is not used as an out-of-play flag.

set "STAGE=FOCUSED_TESTS_AND_NATIVE_RELEASE_BUILD"
echo [40%%] FOCUSED_TESTS_AND_NATIVE_RELEASE_BUILD
call "tools\build_native_release.bat" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Focused core/native tests or Native Release build failed. See native_release_build.txt and this log."
 goto :failed
)

set "STAGE=GODOT_EDITOR_PROJECT_SCAN"
echo [80%%] GODOT_EDITOR_PROJECT_SCAN
set "PARSE_LOG=%LOG_DIR%\godot_open_football_2_project_scan.txt"
"%GODOT_EXE%" --headless --editor --path "%ROOT%" --quit > "%PARSE_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Godot 4.7.2 headless editor project scan failed."
 goto :failed
)
findstr /I /C:"SCRIPT ERROR" /C:"Parse Error" /C:"Failed to load script" "%PARSE_LOG%" >nul
if not errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Godot project scan reported a script parse/load error."
 goto :failed
)

set "STAGE=NATIVE_DLL_RUNTIME"
echo [95%%] NATIVE_DLL_RUNTIME
call "tools\verify_native_dll_runtime.bat" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Native DLL runtime load verification failed."
 goto :failed
)

echo [100%%] PASS: Open Football 2.0.0 tests, native Release build, Godot scan and DLL load
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo [INFO] No full match simulation was run.
exit /b 0

:failed
echo.
echo [FAIL] FC_SIM_OPEN_FOOTBALL_2_UPGRADE_VERIFY
echo STAGE=%STAGE%
echo EXIT_CODE=%EXIT_CODE%
echo CAUSE=%CAUSE%
echo LOG=%LOG%
if exist "%LOG%" (
 echo ----- VERIFY LOG TAIL -----
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
 echo ----- END VERIFY LOG TAIL -----
)
if /I "%STAGE%"=="GODOT_EDITOR_PROJECT_SCAN" if exist "%PARSE_LOG%" (
 echo ----- GODOT PROJECT SCAN LOG TAIL -----
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%PARSE_LOG%' -Tail 60"
 echo ----- END GODOT PROJECT SCAN LOG TAIL -----
)
exit /b %EXIT_CODE%

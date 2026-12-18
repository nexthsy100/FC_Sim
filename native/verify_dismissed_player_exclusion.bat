@echo off
setlocal EnableExtensions
cd /d "%~dp0.."

if not exist "vendor\open-football\Cargo.toml" (
    echo [ERROR] Open Football workspace was not found.
    pause
    exit /b 1
)
if not exist "native\Cargo.toml" (
    echo [ERROR] FC_Sim native manifest was not found.
    pause
    exit /b 1
)
if not exist "Log" mkdir "Log"
set "LOG=Log\dismissed_player_exclusion_verify.txt"

> "%LOG%" echo ===== Dismissed Player Exclusion Verification =====
>> "%LOG%" echo Project: %CD%
>> "%LOG%" echo Date: %DATE% %TIME%
>> "%LOG%" echo Scope: focused core regression test and native integration compile
>> "%LOG%" echo Workspace-wide formatting check is excluded because unrelated existing files are not rustfmt-clean.
>> "%LOG%" echo No match simulation is run.
>> "%LOG%" echo.

echo.
echo ============================================================
echo  Dismissed Player Exclusion Verification
echo ============================================================
echo  [1/2] Focused regression test - RUNNING
echo        Compiling and running the focused regression test...
echo        Full Cargo output will be displayed when this stage finishes.
echo.
>> "%LOG%" echo [1/2] Focused regression test
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core dismissed_players_are_excluded_from_roster_join_and_spatial_grid >> "%LOG%" 2>&1
set "STAGE_EXIT=%ERRORLEVEL%"
type "%LOG%"
if not "%STAGE_EXIT%"=="0" goto failed

echo.
echo [1/2] Focused regression test - PASS
echo.
echo ============================================================
echo  [2/2] FC_Sim native integration compile - RUNNING
echo        Checking native integration dependencies...
echo.
>> "%LOG%" echo.
>> "%LOG%" echo [2/2] FC_Sim native integration compile
cargo check --manifest-path "native\Cargo.toml" >> "%LOG%" 2>&1
set "STAGE_EXIT=%ERRORLEVEL%"
type "%LOG%"
if not "%STAGE_EXIT%"=="0" goto failed

>> "%LOG%" echo.
>> "%LOG%" echo RESULT: PASS
echo.
echo ============================================================
echo  RESULT: PASS
echo ============================================================
echo Both verification stages completed successfully.
echo Result: "%CD%\%LOG%"
echo Upload Log\dismissed_player_exclusion_verify.txt for review.
pause
exit /b 0

:failed
>> "%LOG%" echo.
>> "%LOG%" echo RESULT: FAIL
echo.
echo ============================================================
echo  RESULT: FAIL
echo ============================================================
echo Verification stopped at the failed stage. Check the log:
echo "%CD%\%LOG%"
pause
exit /b 1

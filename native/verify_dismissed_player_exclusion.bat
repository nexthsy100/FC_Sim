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
>> "%LOG%" echo Scope: formatting, focused core regression test, native integration compile
>> "%LOG%" echo No match simulation is run.
>> "%LOG%" echo.

echo [1/3] Rust formatting check...
cargo fmt --manifest-path "vendor\open-football\Cargo.toml" --all -- --check >> "%LOG%" 2>&1
if errorlevel 1 goto failed

echo [2/3] Focused dismissed-player regression test...
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core dismissed_players_are_excluded_from_roster_join_and_spatial_grid >> "%LOG%" 2>&1
if errorlevel 1 goto failed

echo [3/3] FC_Sim native integration compile...
cargo check --manifest-path "native\Cargo.toml" >> "%LOG%" 2>&1
if errorlevel 1 goto failed

>> "%LOG%" echo.
>> "%LOG%" echo RESULT: PASS
echo.
echo Verification passed.
echo Result: "%CD%\%LOG%"
echo Upload Log\dismissed_player_exclusion_verify.txt for review.
pause
exit /b 0

:failed
>> "%LOG%" echo.
>> "%LOG%" echo RESULT: FAIL
echo.
echo Verification failed. Check the log:
echo "%CD%\%LOG%"
pause
exit /b 1

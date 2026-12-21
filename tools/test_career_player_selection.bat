@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\career_player_selection_test.txt"
> "%LOG%" echo [FC_Sim] Career player selection regression test
>> "%LOG%" echo [INFO] Unit test only. No match simulation is executed.

echo [0%%] Career player selection regression test
echo [25%%] STAGE=CAREER_PLAYER_SELECTION_UNIT_TEST
echo [INFO] Testing career-only force-selection flag scope; no match simulation.
cargo test --manifest-path "native/Cargo.toml" career_player_force_selection_flag_is_scoped_to_career_rows -- --exact --nocapture >> "%LOG%" 2>&1
if errorlevel 1 (
    set "RC=!ERRORLEVEL!"
    call :fail CAREER_PLAYER_SELECTION_UNIT_TEST !RC!
    exit /b !RC!
)
>> "%LOG%" echo CAREER_PLAYER_SELECTION_UNIT_TEST_OK
echo [100%%] CAREER_PLAYER_SELECTION_UNIT_TEST_OK
echo LOG=%LOG%
exit /b 0

:fail
set "FAIL_STAGE=%~1"
set "FAIL_CODE=%~2"
>> "%LOG%" echo [FAIL] STAGE=!FAIL_STAGE! EXIT_CODE=!FAIL_CODE!
echo.
echo ========================================
echo FAILED STAGE: !FAIL_STAGE!
echo EXIT_CODE: !FAIL_CODE!
echo CAUSE: Targeted Rust unit test failed. See compiler/test output below.
echo ----- LOG TAIL (last 40 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 40"
echo ========================================
exit /b !FAIL_CODE!

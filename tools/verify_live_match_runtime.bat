@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\live_match_runtime_verify.txt"
> "%LOG%" echo [FC_Sim] Live match runtime compile verification
>> "%LOG%" echo [INFO] Match simulation is NOT executed by this script.

echo [0%%] Live match runtime compile verification
echo [25%%] STAGE=CORE_CARGO_CHECK
echo [INFO] Compiling Open Football core only; no match simulation.
cargo check --manifest-path "vendor/open-football/Cargo.toml" -p core >> "%LOG%" 2>&1
if errorlevel 1 (
    set "RC=!ERRORLEVEL!"
    call :fail CORE_CARGO_CHECK !RC!
    exit /b !RC!
)
>> "%LOG%" echo [OK] CORE_CARGO_CHECK
echo [50%%] CORE_CARGO_CHECK_OK

echo [75%%] STAGE=NATIVE_CARGO_CHECK
echo [INFO] Compiling FC_Sim native bridge; no match simulation.
cargo check --manifest-path "native/Cargo.toml" >> "%LOG%" 2>&1
if errorlevel 1 (
    set "RC=!ERRORLEVEL!"
    call :fail NATIVE_CARGO_CHECK !RC!
    exit /b !RC!
)
>> "%LOG%" echo [OK] NATIVE_CARGO_CHECK

>> "%LOG%" echo LIVE_MATCH_RUNTIME_COMPILE_CHECK_OK
echo [100%%] LIVE_MATCH_RUNTIME_COMPILE_CHECK_OK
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
echo CAUSE: Rust compile/check failed. See compiler output below.
echo ----- LOG TAIL (last 35 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 35"
echo ========================================
exit /b !FAIL_CODE!

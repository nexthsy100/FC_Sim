@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=PROJECT_ROOT EXIT_CODE=1 CAUSE=Cannot enter project root.
    exit /b 1
)

set "STAGE=BRANCH_CHECK"
set "LOG=Log\corner_delivery_smoke.txt"
if not exist "Log" mkdir "Log"
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" (
    set "EXIT_CODE=2"
    set "CAUSE=Expected branch balance/match-balance but found %CURRENT_BRANCH%."
    goto :fail
)

> "%LOG%" echo ===== FC_Sim Corner Delivery Smoke =====
>> "%LOG%" echo Branch: %CURRENT_BRANCH%
>> "%LOG%" echo Started: %DATE% %TIME%
>> "%LOG%" echo Command: cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --lib a_corner_is_kicked_by_its_taker_and_delivered_into_the_box -- --test-threads=1

echo [1/3] Branch check: PASS (%CURRENT_BRANCH%)
echo [2/3] Running short corner delivery smoke test. Details: %LOG%
set "STAGE=CORNER_DELIVERY_SMOKE"
cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --lib a_corner_is_kicked_by_its_taker_and_delivered_into_the_box -- --test-threads=1 >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
>> "%LOG%" echo.
>> "%LOG%" echo CARGO_EXIT_CODE=%EXIT_CODE%
if not "%EXIT_CODE%"=="0" (
    set "CAUSE=Cargo corner delivery smoke test returned nonzero."
    goto :fail
)

set "STAGE=RESULT_CHECK"
findstr /c:"test result: ok. 1 passed; 0 failed;" "%LOG%" >nul
if errorlevel 1 (
    set "EXIT_CODE=3"
    set "CAUSE=Expected one passing test summary was not found."
    goto :fail
)

echo [3/3] Corner delivery smoke: PASS (24 deterministic samples)
echo Log: %CD%\%LOG%
exit /b 0

:fail
echo.
echo ===== VERIFICATION FAILED =====
echo STAGE=%STAGE%
echo EXIT_CODE=%EXIT_CODE%
echo CAUSE=%CAUSE%
echo ----- LOG TAIL (last 40 lines) -----
if exist "%LOG%" powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
echo ----- END LOG TAIL -----
echo Full log: %CD%\%LOG%
exit /b %EXIT_CODE%

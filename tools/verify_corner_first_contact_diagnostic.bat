@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=PROJECT_ROOT EXIT_CODE=1 CAUSE=Cannot enter project root.
    exit /b 1
)

set "STAGE=BRANCH_CHECK"
set "LOG=Log\corner_first_contact_diagnostic.txt"
set "DIAG=Log\corner_approach_diagnostic_summary.txt"
if not exist "Log" mkdir "Log"
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" (
    set "EXIT_CODE=2"
    set "CAUSE=Expected branch balance/match-balance but found %CURRENT_BRANCH%."
    goto :fail
)

> "%LOG%" echo ===== FC_Sim Corner First Contact Diagnostic =====
>> "%LOG%" echo Branch: %CURRENT_BRANCH%
>> "%LOG%" echo Started: %DATE% %TIME%
>> "%LOG%" echo Command: set FC_CORNER_DIAGNOSTIC_FILE=%DIAG% ^& cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --lib corner_first_contact_timing_diagnostic -- --test-threads=1

echo [1/3] Branch check: PASS (%CURRENT_BRANCH%)
echo [2/3] Running 24-sample approach diagnostic. Cargo output: %LOG%
set "STAGE=CORNER_FIRST_CONTACT_DIAGNOSTIC"
if exist "%DIAG%" del "%DIAG%" >nul 2>&1
set "FC_CORNER_DIAGNOSTIC_FILE=%CD%\%DIAG%"
cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --lib corner_first_contact_timing_diagnostic -- --test-threads=1 >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
>> "%LOG%" echo.
>> "%LOG%" echo CARGO_EXIT_CODE=%EXIT_CODE%
if not "%EXIT_CODE%"=="0" (
    set "CAUSE=Cargo first-contact diagnostic returned nonzero."
    goto :fail
)

set "STAGE=RESULT_CHECK"
if not exist "%DIAG%" (
    set "EXIT_CODE=5"
    set "CAUSE=Compact diagnostic summary file was not created."
    goto :fail
)
type "%DIAG%" >> "%LOG%"
findstr /c:"CORNER_FIRST_CONTACT samples=24" "%DIAG%" >nul
if errorlevel 1 (
    set "EXIT_CODE=3"
    set "CAUSE=Diagnostic summary for 24 samples was not found."
    goto :fail
)
findstr /c:"CORNER_APPROACH tick=240" "%DIAG%" >nul
if errorlevel 1 (
    set "EXIT_CODE=6"
    set "CAUSE=Final 240-tick approach checkpoint was not found."
    goto :fail
)
findstr /c:"test result: ok. 1 passed; 0 failed;" "%LOG%" >nul
if errorlevel 1 (
    set "EXIT_CODE=4"
    set "CAUSE=Expected one passing test summary was not found."
    goto :fail
)

echo [3/3] First-contact and approach diagnostic: PASS (24 samples; 9 checkpoints)
echo Summary: %CD%\%DIAG%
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

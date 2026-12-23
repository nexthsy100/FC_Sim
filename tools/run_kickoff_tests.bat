@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Kickoff Restart Regression

set "PROJECT=%~dp0.."
for %%I in ("%PROJECT%") do set "PROJECT=%%~fI"
set "LOG_DIR=%PROJECT%\Log"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE=Not started"

cd /d "%PROJECT%"
if errorlevel 1 (
  set "STAGE=ENTER_PROJECT"
  set "CAUSE=Could not resolve the repository root from this script location"
  goto :failed
)

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
if not exist "%LOG_DIR%" (
  set "STAGE=CREATE_LOG_DIRECTORY"
  set "CAUSE=Could not create the Log directory"
  goto :failed
)

echo [0%%] FC_Sim kickoff regression
echo [INFO] PROJECT=%PROJECT%

echo [10%%] STAGE=CHECK_CARGO
set "STAGE=CHECK_CARGO"
where cargo >nul 2>&1
if errorlevel 1 (
  set "CAUSE=Rust Cargo was not found in PATH"
  goto :failed
)

echo [20%%] STAGE=CREATE_UNIQUE_LOG
set "STAGE=CREATE_UNIQUE_LOG"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "RUN_ID=%%I"
if not defined RUN_ID (
  set "CAUSE=Could not generate a unique log timestamp"
  goto :failed
)
set "LOG=%LOG_DIR%\kickoff_tests_%RUN_ID%.txt"
> "%LOG%" echo FC_Sim Kickoff Restart Regression
>> "%LOG%" echo Started: %DATE% %TIME%
>> "%LOG%" echo Branch expected: balance/match-balance
>> "%LOG%" echo Command: cargo test --release --locked --manifest-path "vendor\open-football\Cargo.toml" -p core --lib kickoff_tests -- --nocapture --test-threads=1
if errorlevel 1 (
  set "CAUSE=Could not initialize the dedicated log file"
  goto :failed
)

echo [30%%] STAGE=RUN_KICKOFF_TESTS
set "STAGE=RUN_KICKOFF_TESTS"
echo [INFO] Running kickoff_tests. Full output is saved to a unique log.
cargo test --release --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core --lib kickoff_tests -- --nocapture --test-threads=1 >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Kickoff regression tests failed; inspect the dedicated log"
  goto :failed
)

echo [85%%] STAGE=VERIFY_RESULT
set "STAGE=VERIFY_RESULT"
findstr /R /C:"test result: ok\. [0-9][0-9]* passed; 0 failed;" "%LOG%" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=Cargo returned success but a passing test summary was not found"
  goto :failed
)

echo [100%%] PASS: kickoff regression tests completed
echo [INFO] RESULT:
findstr /C:"test result:" /C:"test kickoff_tests" "%LOG%"
echo [INFO] LOG=%LOG%
exit /b 0

:failed
echo.
echo [ERROR] STAGE=!STAGE!
echo [ERROR] EXIT_CODE=!EXIT_CODE!
echo [ERROR] CAUSE=!CAUSE!
echo [ERROR] LOG=!LOG%
if defined LOG if exist "!LOG!" (
  echo [ERROR] LOG_TAIL:
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '!LOG!' -Tail 80"
)
exit /b !EXIT_CODE!

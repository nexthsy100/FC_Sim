@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Corner Census Diagnostic

set "PROJECT=%~dp0.."
for %%I in ("%PROJECT%") do set "PROJECT=%%~fI"
set "LOG_DIR=%PROJECT%\Log"
set "LOG=%LOG_DIR%\corner_census.txt"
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

echo [0%%] FC_Sim corner census diagnostic
echo [INFO] PROJECT=%PROJECT%
echo [INFO] LOG=%LOG%

echo [10%%] STAGE=CHECK_CARGO
set "STAGE=CHECK_CARGO"
where cargo >nul 2>&1
if errorlevel 1 (
  set "CAUSE=Rust Cargo was not found in PATH"
  goto :failed
)

echo [20%%] STAGE=PREPARE_LOG
set "STAGE=PREPARE_LOG"
> "%LOG%" echo FC_Sim Corner Census Diagnostic
>> "%LOG%" echo Started: %DATE% %TIME%
>> "%LOG%" echo Command: cargo test --release --locked --manifest-path "vendor\open-football\Cargo.toml" -p core --lib corner_census -- --ignored --nocapture --test-threads=1
if errorlevel 1 (
  set "CAUSE=Could not initialize the diagnostic log file"
  goto :failed
)

echo [30%%] STAGE=RUN_CORNER_CENSUS
set "STAGE=RUN_CORNER_CENSUS"
echo [INFO] Running 1,000 deterministic corner samples. Full output is redirected to the dedicated log.
cargo test --release --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core --lib corner_census -- --ignored --nocapture --test-threads=1 >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Corner census test failed; inspect the dedicated log"
  goto :failed
)

echo [85%%] STAGE=VERIFY_RESULT
set "STAGE=VERIFY_RESULT"
findstr /C:"test result: ok. 1 passed; 0 failed;" "%LOG%" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=Cargo returned success but the expected one-test success summary was not found"
  goto :failed
)

echo [100%%] PASS: corner census completed
echo [INFO] RESULT:
findstr /C:"corners" /C:"shot" /C:"keeper first" /C:"test result:" "%LOG%"
echo [INFO] LOG=%LOG%
exit /b 0

:failed
echo.
echo [ERROR] STAGE=!STAGE!
echo [ERROR] EXIT_CODE=!EXIT_CODE!
echo [ERROR] CAUSE=!CAUSE!
echo [ERROR] LOG=%LOG%
if exist "%LOG%" (
  echo [ERROR] LOG_TAIL:
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 80"
)
exit /b !EXIT_CODE!

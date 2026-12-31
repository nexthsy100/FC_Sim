@echo off
setlocal EnableExtensions EnableDelayedExpansion
set "PROJECT=%~dp0.."
for %%I in ("%PROJECT%") do set "PROJECT=%%~fI"
set "LOG_DIR=%PROJECT%\Log"
set "LOG_FILE=%LOG_DIR%\match_clock_consumer_audit.txt"
set "STAGE=INIT"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
echo [INFO] MATCH CLOCK CONSUMER AUDIT
echo [INFO] PROJECT=%PROJECT%
echo [INFO] LOG=%LOG_FILE%

set "STAGE=CHECK_SOURCE"
echo [PROGRESS] 20%% - Checking Open Football source
if not exist "%PROJECT%\vendor\open-football\src\core\src" (
  set "EXIT_CODE=2"
  set "CAUSE=Open Football core source directory not found"
  goto :fail
)

set "STAGE=RUN_AUDIT"
echo [PROGRESS] 50%% - Scanning Rust timing constants
powershell -NoProfile -ExecutionPolicy Bypass -File "%PROJECT%\tools\audit_match_clock_consumers.ps1" -ProjectRoot "%PROJECT%" -OutputFile "%LOG_FILE%"
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  set "CAUSE=PowerShell source scan failed"
  goto :fail
)

set "STAGE=REPORT"
echo [PROGRESS] 85%% - Printing audit findings
type "%LOG_FILE%"
if errorlevel 1 (
  set "EXIT_CODE=%ERRORLEVEL%"
  set "CAUSE=Unable to print audit log"
  goto :fail
)

echo [PROGRESS] 100%% - Audit completed
echo [INFO] AUDIT_LOG=%LOG_FILE%
exit /b 0

:fail
echo [ERROR] STAGE=%STAGE%
echo [ERROR] EXIT_CODE=%EXIT_CODE%
echo [ERROR] CAUSE=%CAUSE%
if exist "%LOG_FILE%" (
  echo [ERROR] LOG_TAIL:
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG_FILE%' -Tail 60"
)
exit /b %EXIT_CODE%

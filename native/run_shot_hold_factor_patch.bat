@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim - Shot Hold Factor Diagnostic Patch

cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAILED] Cannot enter FC_Sim project directory.
    pause
    exit /b 1
)

if not exist "Log" mkdir "Log"
set "LOG_FILE=Log\20261216_shot_hold_factor_patch.txt"

echo ============================================================
echo [START] Shot Hold Factor Diagnostic Patch
echo [START TIME] %DATE% %TIME%
echo [PROJECT] %CD%
echo [LOG] %CD%\%LOG_FILE%
echo ============================================================
echo.

if not exist "native\apply_shot_hold_factor_diagnostics.ps1" (
    echo [FAILED] Required PowerShell script was not found.
    echo Expected: native\apply_shot_hold_factor_diagnostics.ps1
    pause
    exit /b 2
)

echo [1/3] Starting diagnostic patch. Live output follows.
echo.

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference='Stop';" ^
  "$log=(Join-Path (Get-Location) '%LOG_FILE%');" ^
  "try {" ^
  "  & '.\native\apply_shot_hold_factor_diagnostics.ps1' *>&1 | Tee-Object -FilePath $log;" ^
  "  if (-not $?) { throw 'PowerShell diagnostic patch returned an error.' }" ^
  "  Write-Host ''; Write-Host '[SUCCESS] PATCH COMPLETED'; exit 0" ^
  "} catch {" ^
  "  Write-Host ('[FAILED] ' + $_.Exception.Message); exit 1" ^
  "}"

set "PATCH_EXIT=%ERRORLEVEL%"
echo.
echo ============================================================
echo [END TIME] %DATE% %TIME%
if "%PATCH_EXIT%"=="0" (
    echo [SUCCESS] PATCH COMPLETED
) else (
    echo [FAILED] PATCH EXIT CODE: %PATCH_EXIT%
)
echo [LOG FILE] %CD%\%LOG_FILE%
echo ============================================================
echo.
pause
exit /b %PATCH_EXIT%

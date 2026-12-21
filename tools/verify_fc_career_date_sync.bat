@echo off
setlocal EnableExtensions
cd /d "%~dp0.."

if not defined GODOT_EXE set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "LOG_DIR=%CD%\Log"
set "LOG_FILE=%LOG_DIR%\fc_career_date_sync_verify_fresh.txt"
set "STAGE=INITIALIZE"

echo ========================================
echo FC_Sim career date synchronization verification
echo [0%%] INITIALIZE
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match simulation.
if not exist "%GODOT_EXE%" (
  set "EXIT_CODE=2"
  set "CAUSE=Godot 4.7.2 executable not found."
  goto :failed
)
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
del "%LOG_FILE%" >nul 2>&1

set "STAGE=GODOT_DATE_SYNC_CONTRACT_VERIFY"
echo [25%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_fc_career_date_sync.gd" > "%LOG_FILE%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  set "CAUSE=Career home or schedule date synchronization contract failed."
  goto :failed
)

echo [100%%] FC_CAREER_DATE_SYNC_VERIFY_OK
echo LOG=%LOG_FILE%
exit /b 0

:failed
echo.
echo ========================================
echo FAILED STAGE: %STAGE%
echo EXIT_CODE: %EXIT_CODE%
echo CAUSE: %CAUSE%
echo LOG: %LOG_FILE%
if exist "%LOG_FILE%" (
  echo ----- LOG TAIL (last 50 lines) -----
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG_FILE%' -Tail 50"
)
exit /b %EXIT_CODE%

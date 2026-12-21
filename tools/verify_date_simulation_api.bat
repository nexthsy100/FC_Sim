@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
set "LOG_DIR=%CD%\Log"
set "LOG=%LOG_DIR%\date_simulation_api_verify_fresh.txt"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "USER_DATA=%TEMP%\FC_Sim_DateSimulationVerify"
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
echo [0%%] Date simulation API verification
echo [15%%] STAGE=ISOLATED_USER_DATA_SETUP
if exist "%USER_DATA%" rmdir /s /q "%USER_DATA%"
mkdir "%USER_DATA%" 2>nul
if not exist "%GODOT_EXE%" (
  set "FAIL_STAGE=GODOT_DISCOVERY"
  set "FAIL_CAUSE=Godot 4.7.2 executable not found at D:\godot\Godot_v472.exe."
  set "FAIL_CODE=2"
  goto :fail
)
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match simulation, no career date advancement.
echo [40%%] STAGE=GODOT_HEADLESS_DATE_SIMULATION_VERIFY
"%GODOT_EXE%" --headless --path "%CD%" --user-data-dir "%USER_DATA%" --script "res://tools/verify_date_simulation_api.gd" > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  set "FAIL_STAGE=GODOT_HEADLESS_DATE_SIMULATION_VERIFY"
  set "FAIL_CAUSE=Native batch API or schedule date simulation scene verification failed."
  set "FAIL_CODE=%RC%"
  goto :fail
)
echo [80%%] STAGE=SUCCESS_MARKER_CHECK
findstr /C:"DATE_SIMULATION_API_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 (
  set "FAIL_STAGE=SUCCESS_MARKER_CHECK"
  set "FAIL_CAUSE=DATE_SIMULATION_API_VERIFY_OK marker missing."
  set "FAIL_CODE=1"
  goto :fail
)
echo [100%%] DATE_SIMULATION_API_VERIFY_OK
echo LOG=%LOG%
exit /b 0

:fail
echo FAILED STAGE: %FAIL_STAGE%
echo EXIT_CODE: %FAIL_CODE%
echo CAUSE: %FAIL_CAUSE%
echo LOG: %LOG%
if exist "%LOG%" (
  echo ----- LOG TAIL (last 60 lines) -----
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
)
exit /b %FAIL_CODE%

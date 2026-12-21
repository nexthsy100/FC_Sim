@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
set "LOG_DIR=%CD%\Log"
set "LOG=%LOG_DIR%\personal_records_scene_verify_fresh.txt"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "USER_DATA=%TEMP%\FC_Sim_PersonalRecordsVerify"
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
echo [0%%] Personal Records scene verification
echo [20%%] STAGE=ISOLATED_USER_DATA_SETUP
if exist "%USER_DATA%" rmdir /s /q "%USER_DATA%"
mkdir "%USER_DATA%" 2>nul
if not exist "%GODOT_EXE%" (
  set "FAIL_STAGE=GODOT_DISCOVERY"
  set "FAIL_CAUSE=Godot 4.7.2 executable not found at configured path."
  set "FAIL_CODE=2"
  goto :fail
)
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] USER_DATA=%USER_DATA%
echo [40%%] STAGE=GODOT_HEADLESS_PERSONAL_RECORDS_VERIFY
"%GODOT_EXE%" --headless --path "%CD%" --user-data-dir "%USER_DATA%" --script "res://tools/verify_personal_records_scene.gd" > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  set "FAIL_STAGE=GODOT_HEADLESS_PERSONAL_RECORDS_VERIFY"
  set "FAIL_CAUSE=Godot failed to load or verify the editable personal records scene."
  set "FAIL_CODE=%RC%"
  goto :fail
)
echo [80%%] STAGE=SUCCESS_MARKER_CHECK
findstr /C:"PERSONAL_RECORDS_SCENE_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 (
  set "FAIL_STAGE=SUCCESS_MARKER_CHECK"
  set "FAIL_CAUSE=PERSONAL_RECORDS_SCENE_VERIFY_OK marker missing from Godot output."
  set "FAIL_CODE=1"
  goto :fail
)
echo [100%%] PERSONAL_RECORDS_SCENE_VERIFY_OK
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

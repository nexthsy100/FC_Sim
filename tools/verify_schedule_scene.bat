@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
set "LOG_DIR=%CD%\Log"
set "LOG=%LOG_DIR%\schedule_scene_verify_fresh.txt"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "USER_DATA=%TEMP%\FC_Sim_ScheduleVerify"
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
echo [0%%] Career Schedule scene verification
echo [20%%] STAGE=ISOLATED_USER_DATA_SETUP
if exist "%USER_DATA%" rmdir /s /q "%USER_DATA%"
mkdir "%USER_DATA%" 2>nul
if not exist "%GODOT_EXE%" goto godot_missing
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] USER_DATA=%USER_DATA%
echo [40%%] STAGE=GODOT_HEADLESS_SCHEDULE_VERIFY
"%GODOT_EXE%" --headless --path "%CD%" --user-data-dir "%USER_DATA%" --script "res://tools/verify_schedule_scene.gd" > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto godot_failed
echo [80%%] STAGE=SUCCESS_MARKER_CHECK
findstr /C:"SCHEDULE_SCENE_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 goto marker_failed
echo [100%%] SCHEDULE_SCENE_VERIFY_OK
echo LOG=%LOG%
exit /b 0

:godot_missing
echo FAILED STAGE: GODOT_DISCOVERY
echo EXIT_CODE: 2
echo CAUSE: Godot 4.7.2 executable not found at configured path.
exit /b 2

:godot_failed
echo FAILED STAGE: GODOT_HEADLESS_SCHEDULE_VERIFY
echo EXIT_CODE: %RC%
echo CAUSE: Godot failed to load or verify the editable Schedule scene.
echo LOG: %LOG%
call :show_tail
exit /b %RC%

:marker_failed
echo FAILED STAGE: SUCCESS_MARKER_CHECK
echo EXIT_CODE: 1
echo CAUSE: SCHEDULE_SCENE_VERIFY_OK marker missing from Godot output.
echo LOG: %LOG%
call :show_tail
exit /b 1

:show_tail
if exist "%LOG%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 0

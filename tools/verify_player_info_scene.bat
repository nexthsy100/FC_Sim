@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\player_info_scene_verify_fresh.txt"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
echo [0%%] Player Info scene verification
if not exist "%GODOT_EXE%" goto godot_missing
echo [20%%] STAGE=GODOT_HEADLESS_PLAYER_INFO_VERIFY
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match simulation or training session.
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_player_info_scene.gd" > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto godot_failed
findstr /C:"PLAYER_INFO_SCENE_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 goto marker_failed
echo [100%%] PLAYER_INFO_SCENE_VERIFY_OK
echo LOG=%LOG%
exit /b 0

:godot_missing
echo FAILED STAGE: GODOT_DISCOVERY
echo EXIT_CODE: 2
echo CAUSE: Godot 4.7.2 executable not found.
exit /b 2

:godot_failed
echo FAILED STAGE: GODOT_HEADLESS_PLAYER_INFO_VERIFY
echo EXIT_CODE: %RC%
echo CAUSE: Player Info scene verification failed.
echo LOG: %LOG%
call :show_tail
exit /b %RC%

:marker_failed
echo FAILED STAGE: VERIFY_RESULT
echo EXIT_CODE: 1
echo CAUSE: Success marker missing.
echo LOG: %LOG%
call :show_tail
exit /b 1

:show_tail
if exist "%LOG%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 0

@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\player_body_attribute_pipeline_verify.txt"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
echo [0%%] Player body attribute pipeline verification
if not exist "%GODOT_EXE%" goto godot_missing
echo [15%%] STAGE=GODOT_HEADLESS_PIPELINE_VERIFY
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
echo [INFO] TRAINING_SESSION=NOT_EXECUTED
echo [INFO] PERSISTENT_PLAYER_STATE_MUTATION=NOT_INTENDED
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_player_body_attribute_pipeline.gd" > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto godot_failed
findstr /C:"RESULT=PASS" "%LOG%" >nul
if errorlevel 1 goto marker_failed
echo [100%%] PLAYER_BODY_ATTRIBUTE_PIPELINE_VERIFY_OK
echo LOG=%LOG%
exit /b 0

:godot_missing
echo FAILED STAGE: GODOT_DISCOVERY
echo EXIT_CODE: 2
echo CAUSE: Godot 4.7.2 executable not found: %GODOT_EXE%
exit /b 2

:godot_failed
echo FAILED STAGE: GODOT_HEADLESS_PIPELINE_VERIFY
echo EXIT_CODE: %RC%
echo CAUSE: Player body attribute pipeline verification failed.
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
if exist "%LOG%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 80"
exit /b 0

@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\player_creation_scene_verify_fresh.txt"
set "RAW_LOG=%LOG%.raw"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] Player Creation scene verification
>> "%LOG%" echo [INFO] Read-only scene/runtime checks. No profile is created. No training or match simulation.
echo [0%%] Player Creation scene verification
if not defined GODOT_EXE (
    set "RC=2"
    call :fail GODOT_DISCOVERY !RC! "Godot executable not found. Set GODOT_EXE."
    exit /b !RC!
)
if not exist "%GODOT_EXE%" (
    set "RC=2"
    call :fail GODOT_PATH_CHECK !RC! "Godot executable does not exist: %GODOT_EXE%"
    exit /b !RC!
)
echo [20%%] STAGE=GODOT_HEADLESS_PLAYER_CREATION_VERIFY
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No profile creation, training session, or match simulation.
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_player_creation_scene.gd" > "%RAW_LOG%" 2>&1
set "RC=!ERRORLEVEL!"
>> "%LOG%" echo [RUN_AT] %DATE% %TIME%
if exist "%RAW_LOG%" type "%RAW_LOG%" >> "%LOG%"
del "%RAW_LOG%" >nul 2>&1
if not "!RC!"=="0" (
    call :fail GODOT_HEADLESS_PLAYER_CREATION_VERIFY !RC! "Player Creation scene failed resource, parse, or runtime checks."
    exit /b !RC!
)
findstr /C:"PLAYER_CREATION_SCENE_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail SUCCESS_MARKER_CHECK !RC! "Godot exited without PLAYER_CREATION_SCENE_VERIFY_OK."
    exit /b !RC!
)
echo [100%%] PLAYER_CREATION_SCENE_VERIFY_OK
echo LOG=%LOG%
exit /b 0

:fail
set "FAIL_STAGE=%~1"
set "FAIL_CODE=%~2"
set "FAIL_CAUSE=%~3"
>> "%LOG%" echo [FAIL] STAGE=!FAIL_STAGE! EXIT_CODE=!FAIL_CODE! CAUSE=!FAIL_CAUSE!
echo.
echo ========================================
echo FAILED STAGE: !FAIL_STAGE!
echo EXIT_CODE: !FAIL_CODE!
echo CAUSE: !FAIL_CAUSE!
echo LOG: %LOG%
echo ----- LOG TAIL (last 60 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
echo ========================================
exit /b !FAIL_CODE!

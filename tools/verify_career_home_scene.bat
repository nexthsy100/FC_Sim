@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\career_home_scene_verify_fresh.txt"
set "RAW_LOG=%LOG%.raw"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"
> "%LOG%" echo [FC_Sim] Career Home scene verification
>> "%LOG%" echo [INFO] Uses isolated user data. No career profile is saved. No training or match simulation.
echo [0%%] Career Home scene verification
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
echo [20%%] STAGE=ISOLATED_USER_DATA_SETUP
set "VERIFY_USER_DATA=%TEMP%\FC_Sim_CareerHomeVerify"
if exist "%VERIFY_USER_DATA%" rmdir /s /q "%VERIFY_USER_DATA%"
mkdir "%VERIFY_USER_DATA%"
echo [40%%] STAGE=GODOT_HEADLESS_CAREER_HOME_VERIFY
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] USER_DATA=%VERIFY_USER_DATA%
"%GODOT_EXE%" --headless --path "%CD%" --user-data-dir "%VERIFY_USER_DATA%" --script "tools/verify_career_home_scene.gd" > "%RAW_LOG%" 2>&1
set "RC=!ERRORLEVEL!"
>> "%LOG%" echo [RUN_AT] %DATE% %TIME%
if exist "%RAW_LOG%" type "%RAW_LOG%" >> "%LOG%"
del "%RAW_LOG%" >nul 2>&1
if not "!RC!"=="0" (
    call :fail GODOT_HEADLESS_CAREER_HOME_VERIFY !RC! "Career Home scene failed resource, parse, or runtime checks."
    exit /b !RC!
)
findstr /C:"CAREER_HOME_SCENE_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail SUCCESS_MARKER_CHECK !RC! "Godot exited without CAREER_HOME_SCENE_VERIFY_OK."
    exit /b !RC!
)
echo [80%%] STAGE=SUCCESS_MARKER_CHECK
echo [100%%] CAREER_HOME_SCENE_VERIFY_OK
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

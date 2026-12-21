@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\fc_visual_theme_verify_fresh.txt"
set "RAW_LOG=%LOG%.raw"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v4.7.2.exe" set "GODOT_EXE=D:\Godot_v4.7.2.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] FC visual theme and career flow verification
>> "%LOG%" echo [INFO] Headless resource/script checks only. No match simulation is executed.
echo [0%%] FC visual theme verification
if not defined GODOT_EXE (
    set "RC=2"
    call :fail GODOT_DISCOVERY !RC! "Godot executable not found. Set GODOT_EXE or install godot.exe on PATH."
    exit /b !RC!
)
if not exist "%GODOT_EXE%" (
    set "RC=2"
    call :fail GODOT_PATH_CHECK !RC! "Godot executable does not exist: %GODOT_EXE%"
    exit /b !RC!
)
echo [20%%] STAGE=GODOT_HEADLESS_VERIFY
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match simulation.
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_fc_visual_theme.gd" > "%RAW_LOG%" 2>&1
set "RC=!ERRORLEVEL!"
> "%LOG%" echo [RUN_AT] %DATE% %TIME%
type "%RAW_LOG%" >> "%LOG%"
del "%RAW_LOG%" >nul 2>&1
if not "!RC!"=="0" (
    call :fail GODOT_HEADLESS_VERIFY !RC! "Godot resource/script verification failed."
    exit /b !RC!
)
findstr /C:"FC_VISUAL_THEME_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail SUCCESS_MARKER_CHECK !RC! "Godot exited without FC_VISUAL_THEME_VERIFY_OK."
    exit /b !RC!
)
echo [100%%] FC_VISUAL_THEME_VERIFY_OK
echo LOG=%LOG%
echo [INFO] To publish this fresh log to GitHub main, run:
echo   git add Log\fc_visual_theme_verify_fresh.txt
echo   git commit -m "Update FC visual theme verification log"
echo   git push origin main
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
echo ----- LOG TAIL (last 40 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 40"
echo ========================================
exit /b !FAIL_CODE!

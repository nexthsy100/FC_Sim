@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\live_native_api_verify.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v4.7.2.exe" set "GODOT_EXE=D:\Godot_v4.7.2.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] Live native extension API verification
>> "%LOG%" echo [INFO] Loads GDExtension and checks method registration only. No match is created or simulated.
echo [0%%] Live native extension API verification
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
if not exist "bin\windows\debug\fc_sim_native.dll" (
    set "RC=2"
    call :fail NATIVE_DLL_CHECK !RC! "Debug native DLL is missing. Run native\build_windows.bat first."
    exit /b !RC!
)
echo [25%%] STAGE=GODOT_EXTENSION_LOAD
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match simulation.
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_live_native_api.gd" > "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    call :fail GODOT_EXTENSION_LOAD !RC! "Godot failed to load the native extension or validate its API."
    exit /b !RC!
)
findstr /C:"LIVE_NATIVE_API_OK" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail SUCCESS_MARKER_CHECK !RC! "Godot exited without LIVE_NATIVE_API_OK."
    exit /b !RC!
)
echo [100%%] LIVE_NATIVE_API_OK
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
echo ----- LOG TAIL (last 50 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
echo ========================================
exit /b !FAIL_CODE!

@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\live_native_api_verify_fresh.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v4.7.2.exe" set "GODOT_EXE=D:\Godot_v4.7.2.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] Live native kickoff identity verification
>> "%LOG%" echo [INFO] Creates and cancels one live session; advances zero match ticks. No match simulation.
>> "%LOG%" echo [INFO] Safe verification mode: all career and schedule persistence redirected to isolated filenames.
set "FC_SIM_SAFE_VERIFY=1"
echo [0%%] Live native kickoff identity verification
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
if not exist "dll\fc_sim_native.dll" (
    set "RC=2"
    call :fail NATIVE_DLL_CHECK !RC! "Shared native Release DLL is missing. Run native\build_windows.bat to build and install dll\fc_sim_native.dll."
    exit /b !RC!
)
if not exist "dll\fc_sim_native.gdextension" (
    set "RC=2"
    call :fail GDEXTENSION_CONFIG_CHECK !RC! "GDExtension config is missing. Run native\build_windows.bat to generate dll\fc_sim_native.gdextension."
    exit /b !RC!
)
echo [25%%] STAGE=GODOT_EXTENSION_LOAD_AND_KICKOFF_CHECK
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match ticks will be advanced.
echo [INFO] FC_SIM_SAFE_VERIFY=1 (isolated user data writes only)
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_live_native_api.gd" > "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    call :fail GODOT_EXTENSION_LOAD_AND_KICKOFF_CHECK !RC! "Godot failed to load the native extension or verify the initial live snapshot."
    exit /b !RC!
)
findstr /C:"LIVE_NATIVE_SAFE_PROFILE_READY" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail SAFE_PROFILE_CHECK !RC! "Verifier did not create its disposable in-memory profile."
    exit /b !RC!
)
findstr /C:"PROFILE_SAVED" "%LOG%" >nul
if not errorlevel 1 (
    set "RC=1"
    call :fail PERSISTENCE_ISOLATION_CHECK !RC! "CareerProfile attempted to save a profile during safe verification."
    exit /b !RC!
)
findstr /C:"LIVE_NATIVE_STARTING_XI_CONFIRMED" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail SUCCESS_MARKER_CHECK !RC! "Godot exited without LIVE_NATIVE_STARTING_XI_CONFIRMED."
    exit /b !RC!
)
echo [100%%] LIVE_NATIVE_STARTING_XI_CONFIRMED
echo [100%%] PERSISTENCE_ISOLATION_OK (no CareerProfile save detected)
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

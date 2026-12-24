@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
set "STAGE=INIT"
set "EXIT_CODE=1"
if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
set "LOG=%CD%\Log\gdextension_editor_isolation_%STAMP%.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"
set "MANIFEST=%CD%\dll\fc_sim_native.gdextension"
set "DISABLED=%CD%\dll\fc_sim_native.gdextension.diagnostic_disabled"

> "%LOG%" echo [FC_Sim] GDExtension editor crash isolation
>> "%LOG%" echo [INFO] This test opens the Godot Editor only. It does NOT start the game or a match.
echo [0%%] PRECHECK
set "STAGE=CHECK_INPUTS"
if not defined GODOT_EXE (
 set "EXIT_CODE=5"
 set "CAUSE=Godot not found. Set GODOT_EXE or install godot.exe on PATH."
 goto :fail
)
if not exist "%GODOT_EXE%" (
 set "EXIT_CODE=5"
 set "CAUSE=Godot executable not found: %GODOT_EXE%"
 goto :fail
)
if not exist "%MANIFEST%" (
 set "EXIT_CODE=6"
 set "CAUSE=GDExtension manifest missing: dll\fc_sim_native.gdextension. Run native\build_windows.bat first."
 goto :fail
)
if exist "%DISABLED%" (
 set "EXIT_CODE=7"
 set "CAUSE=Diagnostic disabled-manifest file already exists. Restore it before running this test."
 goto :fail
)
>> "%LOG%" echo [INFO] godot=%GODOT_EXE%
>> "%LOG%" echo [INFO] branch=
git branch --show-current >> "%LOG%" 2>&1
>> "%LOG%" echo [INFO] commit=
git rev-parse HEAD >> "%LOG%" 2>&1

echo [25%%] TEMPORARILY DISABLING GDExtension AUTOLOAD
set "STAGE=DISABLE_EXTENSION"
move /Y "%MANIFEST%" "%DISABLED%" >> "%LOG%" 2>&1
if errorlevel 1 (
 set "EXIT_CODE=8"
 set "CAUSE=Could not temporarily rename the GDExtension manifest."
 goto :fail
)
>> "%LOG%" echo [INFO] GDEXTENSION_AUTOLOAD=DISABLED_FOR_THIS_EDITOR_TEST

echo.
echo [50%%] OPENING GODOT EDITOR WITHOUT GDEXTENSION
echo Wait for the filesystem scan/import to finish, then close the Editor.
echo If Godot crashes, the launcher will still attempt to restore the manifest.
set "STAGE=EDITOR_WITH_EXTENSION_DISABLED"
"%GODOT_EXE%" --editor --path "%CD%" >> "%LOG%" 2>&1
set "EDITOR_EXIT=!ERRORLEVEL!"
>> "%LOG%" echo [INFO] editor_exit_code=!EDITOR_EXIT!

echo [75%%] RESTORING GDEXTENSION MANIFEST
set "STAGE=RESTORE_EXTENSION"
move /Y "%DISABLED%" "%MANIFEST%" >> "%LOG%" 2>&1
if errorlevel 1 (
 set "EXIT_CODE=9"
 set "CAUSE=Could not restore dll\fc_sim_native.gdextension. Restore it manually from dll\fc_sim_native.gdextension.diagnostic_disabled."
 goto :fail
)
>> "%LOG%" echo [INFO] GDEXTENSION_MANIFEST=RESTORED

if not "!EDITOR_EXIT!"=="0" (
 set "EXIT_CODE=!EDITOR_EXIT!"
 set "STAGE=EDITOR_WITH_EXTENSION_DISABLED"
 set "CAUSE=Godot Editor still crashed or exited non-zero with GDExtension autoload disabled. The extension is not the sole cause."
 goto :fail
)
echo [100%%] ISOLATION TEST PASSED
>> "%LOG%" echo [RESULT] EDITOR_STABLE_WITH_EXTENSION_DISABLED
echo RESULT: Editor stayed open and exited normally with the extension disabled.
echo This points to the GDExtension load/registration path as the crash trigger.
echo LOG=%LOG%
exit /b 0

:fail
>> "%LOG%" echo [FAIL] STAGE=!STAGE! EXIT_CODE=!EXIT_CODE! CAUSE=!CAUSE!
echo.
echo ========================================
echo FAILED STAGE: !STAGE!
echo EXIT_CODE: !EXIT_CODE!
echo CAUSE: !CAUSE!
echo LOG: %LOG%
echo ----- LOG TAIL (last 50 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
echo ========================================
exit /b !EXIT_CODE!

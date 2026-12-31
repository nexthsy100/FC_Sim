@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
set "STAGE=INIT"
set "EXIT_CODE=0"

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
set "LOG=%CD%\Log\editor_without_gdextension_%STAMP%.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

set "MANIFEST=%CD%\dll\fc_sim_native.gdextension"
set "DISABLED=%CD%\dll\fc_sim_native.gdextension.disabled"

> "%LOG%" echo [FC_Sim] Godot editor crash isolation without GDExtension
>> "%LOG%" echo [INFO] This test only opens the editor. It does NOT start the game or a match.
>> "%LOG%" echo [INFO] The GDExtension manifest is restored automatically after the editor exits.

echo [0%%] PRECHECK
set "STAGE=CHECK_REPOSITORY"
git rev-parse --is-inside-work-tree >nul 2>&1
if errorlevel 1 (
  set "EXIT_CODE=2"
  set "CAUSE=This folder is not a Git working tree."
  goto :fail
)
for /f %%B in ('git branch --show-current') do set "CURRENT_BRANCH=%%B"
if not "!CURRENT_BRANCH!"=="balance/match-balance" (
  set "EXIT_CODE=3"
  set "CAUSE=Wrong branch. Checkout balance/match-balance before running this diagnostic."
  goto :fail
)
if not exist "%GODOT_EXE%" (
  set "EXIT_CODE=5"
  set "CAUSE=Godot executable not found. Set GODOT_EXE or install D:\godot\Godot_v472.exe."
  goto :fail
)
if not exist "%MANIFEST%" (
  set "EXIT_CODE=6"
  set "CAUSE=GDExtension manifest not found at dll\fc_sim_native.gdextension."
  goto :fail
)
if exist "%DISABLED%" (
  set "EXIT_CODE=7"
  set "CAUSE=Stale disabled manifest exists. Restore it to dll\fc_sim_native.gdextension before retrying."
  goto :fail
)
echo [25%%] PRECHECK_OK godot=!GODOT_EXE!
>> "%LOG%" echo [INFO] branch=!CURRENT_BRANCH!
>> "%LOG%" echo [INFO] godot=!GODOT_EXE!

echo.
echo [40%%] TEMPORARILY_DISABLING_GDEXTENSION
set "STAGE=DISABLE_GDEXTENSION"
ren "%MANIFEST%" "fc_sim_native.gdextension.disabled"
if errorlevel 1 (
  set "EXIT_CODE=8"
  set "CAUSE=Could not temporarily rename the GDExtension manifest."
  goto :fail
)
>> "%LOG%" echo [INFO] GDExtension manifest renamed for this editor-only test.

echo.
echo [60%%] OPENING_GODOT_EDITOR_WITHOUT_GDEXTENSION
echo Wait for the editor to finish scanning, then close the editor window.
echo Do not start the game. The manifest will be restored automatically.
set "STAGE=GODOT_EDITOR_WITHOUT_GDEXTENSION"
"%GODOT_EXE%" --editor --path "%CD%" >> "%LOG%" 2>&1
set "GODOT_EXIT=!ERRORLEVEL!"

echo.
echo [80%%] RESTORING_GDEXTENSION_MANIFEST
set "STAGE=RESTORE_GDEXTENSION"
ren "%DISABLED%" "fc_sim_native.gdextension"
if errorlevel 1 (
  set "EXIT_CODE=9"
  set "CAUSE=Could not restore dll\fc_sim_native.gdextension. Restore the .disabled file manually."
  goto :fail
)
>> "%LOG%" echo [INFO] GDExtension manifest restored.

if not "!GODOT_EXIT!"=="0" (
  set "EXIT_CODE=!GODOT_EXIT!"
  set "STAGE=GODOT_EDITOR_WITHOUT_GDEXTENSION"
  set "CAUSE=Godot Editor exited with a non-zero code even with the GDExtension disabled."
  goto :fail
)

echo [100%%] ISOLATION_TEST_COMPLETE
>> "%LOG%" echo [RESULT] EDITOR_EXIT_CODE=0 GDEXTENSION_DISABLED_DURING_TEST=true
echo RESULT: Editor closed normally with GDExtension disabled.
echo This rules out the extension as the sole cause only if no other fatal script errors appear.
echo LOG=%LOG%
echo ----- LOG TAIL (last 50 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
exit /b 0

:fail
if exist "%DISABLED%" (
  ren "%DISABLED%" "fc_sim_native.gdextension" >nul 2>&1
  if exist "%MANIFEST%" >> "%LOG%" echo [INFO] GDExtension manifest restored after failure.
)
>> "%LOG%" echo [FAIL] STAGE=!STAGE! EXIT_CODE=!EXIT_CODE! CAUSE=!CAUSE!
echo.
echo ========================================
echo FAILED STAGE: !STAGE!
echo EXIT_CODE: !EXIT_CODE!
echo CAUSE: !CAUSE!
echo LOG: %LOG%
echo ----- LOG TAIL (last 60 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
echo ========================================
exit /b !EXIT_CODE!

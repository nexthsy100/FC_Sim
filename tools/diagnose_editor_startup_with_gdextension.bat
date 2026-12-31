@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
set "STAGE=INIT"
set "EXIT_CODE=0"
if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
set "LOG=%CD%\Log\editor_with_gdextension_%STAMP%.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] Godot editor startup diagnostic with GDExtension enabled
>> "%LOG%" echo [INFO] Editor only. Do NOT start the game or run a match.
echo [0%%] PRECHECK
set "STAGE=CHECK_REPOSITORY"
git rev-parse --is-inside-work-tree >nul 2>&1
if errorlevel 1 (set "EXIT_CODE=2"&set "CAUSE=Not a Git working tree."&goto :fail)
for /f %%B in ('git branch --show-current') do set "CURRENT_BRANCH=%%B"
if not "!CURRENT_BRANCH!"=="balance/match-balance" (set "EXIT_CODE=3"&set "CAUSE=Wrong branch; expected balance/match-balance."&goto :fail)
if not exist "%GODOT_EXE%" (set "EXIT_CODE=5"&set "CAUSE=Godot 4.7.2 executable not found; set GODOT_EXE."&goto :fail)
if not exist "dll\fc_sim_native.gdextension" (set "EXIT_CODE=6"&set "CAUSE=GDExtension manifest is missing; restore dll\fc_sim_native.gdextension first."&goto :fail)
if exist "dll\fc_sim_native.gdextension.disabled" (set "EXIT_CODE=7"&set "CAUSE=Disabled manifest still exists; restore it before this test."&goto :fail)
>> "%LOG%" echo [INFO] branch=!CURRENT_BRANCH!
>> "%LOG%" echo [INFO] godot=!GODOT_EXE!
echo [25%%] PRECHECK_OK
echo.
echo [50%%] OPENING_EDITOR_WITH_GDEXTENSION_ENABLED
echo Wait for project loading, then close the editor. Do not start the game.
set "STAGE=GODOT_EDITOR_WITH_GDEXTENSION"
"%GODOT_EXE%" --editor --path "%CD%" --verbose >> "%LOG%" 2>&1
set "GODOT_EXIT=!ERRORLEVEL!"
>> "%LOG%" echo [RESULT] EDITOR_EXIT_CODE=!GODOT_EXIT!
if not "!GODOT_EXIT!"=="0" (set "EXIT_CODE=!GODOT_EXIT!"&set "CAUSE=Godot Editor exited abnormally with GDExtension enabled."&goto :fail)
echo [100%%] EDITOR_CLOSED_NORMALLY
echo RESULT: Editor closed normally. Review the log for native load or script errors.
echo LOG=%LOG%
echo ----- LOG TAIL (last 60 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 0
:fail
>> "%LOG%" echo [FAIL] STAGE=!STAGE! EXIT_CODE=!EXIT_CODE! CAUSE=!CAUSE!
echo.
echo FAILED STAGE: !STAGE!
echo EXIT_CODE: !EXIT_CODE!
echo CAUSE: !CAUSE!
echo LOG: %LOG%
echo ----- LOG TAIL (last 60 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b !EXIT_CODE!

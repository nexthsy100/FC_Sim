@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
set "STAGE=INIT"
set "EXIT_CODE=0"

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
set "LOG=%CD%\Log\live_match_freeze_%STAMP%.txt"
set "ENGINE_LOG=%CD%\Log\live_match_engine_%STAMP%.txt"
set "FIRST_HALF_LOG=%CD%\Log\live_match_first_half_%STAMP%.txt"
set "SECOND_HALF_LOG=%CD%\Log\live_match_second_half_%STAMP%.txt"
set "GODOT_EXE=%GODOT_EXE%"

rem Create the first-half file in CMD before any editor/game launch.
> "!FIRST_HALF_LOG!" echo [FC_Sim] FIRST_HALF_CAPTURE
>> "!FIRST_HALF_LOG!" echo [INFO] Created by launcher before Godot starts; live lines append below.
if not exist "!FIRST_HALF_LOG!" (
  set "EXIT_CODE=15"
  set "CAUSE=Could not create the first-half log in the Log directory."
  goto :fail
)
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] Live match freeze diagnostic session
>> "%LOG%" echo [INFO] This launcher does NOT start a match automatically.
>> "%LOG%" echo [INFO] Start exactly one match manually and complete both halves.
>> "%LOG%" echo [INFO] Expected branch: upgrade/open-football-2.0.0
>> "%LOG%" echo [INFO] Capture scope: split first-half and second-half logs live; finish the match, then close the game.
>> "%LOG%" echo [INFO] first_half_log=!FIRST_HALF_LOG!
>> "%LOG%" echo [INFO] second_half_log=!SECOND_HALF_LOG!
>> "%LOG%" echo [INFO] engine_log=!ENGINE_LOG!

echo [0%%] PRECHECK
set "STAGE=CHECK_REPOSITORY"
git rev-parse --is-inside-work-tree >nul 2>&1
if errorlevel 1 (
  set "EXIT_CODE=2"
  set "CAUSE=This folder is not a Git working tree."
  goto :fail
)
for /f %%B in ('git branch --show-current') do set "CURRENT_BRANCH=%%B"
if not "!CURRENT_BRANCH!"=="upgrade/open-football-2.0.0" (
  set "EXIT_CODE=3"
  set "CAUSE=Wrong branch. Checkout upgrade/open-football-2.0.0 before running this diagnostic."
  goto :fail
)
if not defined GODOT_EXE (
  set "EXIT_CODE=5"
  set "CAUSE=Godot not found. Set GODOT_EXE or install godot.exe on PATH."
  goto :fail
)
if not exist "%GODOT_EXE%" (
  set "EXIT_CODE=5"
  set "CAUSE=Godot executable not found at %GODOT_EXE%."
  goto :fail
)

rem Always rebuild the native DLL so the current Passing/Running decision diagnostics are present.
echo [25%%] BUILDING_DIAGNOSTIC_NATIVE_DLL
set "STAGE=NATIVE_DIAGNOSTIC_BUILD"
call "%CD%\native\build_windows.bat"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Native diagnostic DLL build failed. Review Log\native_build_windows.txt and the build output above."
  goto :fail
)

set "GDEXTENSION_MANIFEST=%CD%\dll\fc_sim_native.gdextension"
set "NATIVE_LIBRARY=%CD%\dll\fc_sim_native.dll"
if not exist "!GDEXTENSION_MANIFEST!" (
  set "EXIT_CODE=6"
  set "CAUSE=GDExtension manifest is missing at dll\fc_sim_native.gdextension. Run native\build_windows.bat first."
  goto :fail
)
if not exist "!NATIVE_LIBRARY!" (
  set "EXIT_CODE=7"
  set "CAUSE=Native library is missing at dll\fc_sim_native.dll. Run native\build_windows.bat first."
  goto :fail
)
for %%F in ("!NATIVE_LIBRARY!") do set "NATIVE_LIBRARY_SIZE=%%~zF"
if "!NATIVE_LIBRARY_SIZE!"=="0" (
  set "EXIT_CODE=8"
  set "CAUSE=Native library dll\fc_sim_native.dll is empty."
  goto :fail
)
echo [20%%] PRECHECK_OK branch=!CURRENT_BRANCH! godot=!GODOT_EXE!
>> "%LOG%" echo [INFO] branch=!CURRENT_BRANCH!
>> "%LOG%" echo [INFO] godot=!GODOT_EXE!
>> "%LOG%" echo [INFO] gdextension_manifest=!GDEXTENSION_MANIFEST!
>> "%LOG%" echo [INFO] native_library=!NATIVE_LIBRARY! size_bytes=!NATIVE_LIBRARY_SIZE!
>> "%LOG%" echo [INFO] commit=
git rev-parse HEAD >> "%LOG%" 2>&1

rem Headless --import stalls during this project's first GDExtension/editor scan.
rem Reuse completed imports so normal diagnostic runs launch only the game once.
set "NEED_EDITOR_IMPORT=0"
dir /b ".godot\imported\Gamestart_BG_01.png-*.ctex" >nul 2>&1
if errorlevel 1 set "NEED_EDITOR_IMPORT=1"
dir /b ".godot\imported\button_001.png-*.ctex" >nul 2>&1
if errorlevel 1 set "NEED_EDITOR_IMPORT=1"

if "!NEED_EDITOR_IMPORT!"=="1" (
  echo.
  echo [35%%] OPENING_GODOT_EDITOR_FOR_FIRST_IMPORT
  echo Wait for the filesystem scan/import to finish.
  echo Do NOT press F5 or F6. Close the EDITOR window when import is complete.
  echo The diagnostic game session will then start once.
  set "STAGE=GODOT_EDITOR_IMPORT"
  "%GODOT_EXE%" --editor --path "%CD%" >> "%LOG%" 2>&1
  set "EXIT_CODE=!ERRORLEVEL!"
  if not "!EXIT_CODE!"=="0" (
    set "CAUSE=Godot Editor exited with a non-zero code during asset import."
    goto :fail
  )
  dir /b ".godot\imported\Gamestart_BG_01.png-*.ctex" >nul 2>&1
  if errorlevel 1 (
    set "EXIT_CODE=11"
    set "CAUSE=Godot Editor closed before the GameStart background texture was imported. Check the source asset and Godot import errors."
    goto :fail
  )
  dir /b ".godot\imported\button_001.png-*.ctex" >nul 2>&1
  if errorlevel 1 (
    set "EXIT_CODE=12"
    set "CAUSE=Godot Editor closed before the primary button texture was imported. Check the source asset and Godot import errors."
    goto :fail
  )
  >> "%LOG%" echo [INFO] GODOT_ASSET_IMPORT=OK
  >> "%LOG%" echo [INFO] imported_background=Gamestart_BG_01.png-*.ctex
  >> "%LOG%" echo [INFO] imported_button=button_001.png-*.ctex
) else (
  echo.
  echo [35%%] GODOT_IMPORT_CACHE_READY - EDITOR LAUNCH SKIPPED
  >> "%LOG%" echo [INFO] GODOT_ASSET_IMPORT=CACHE_READY_EDITOR_SKIPPED
)
echo.
echo [65%%] LAUNCHING_GAME
echo Match will NOT start automatically.
echo In the game: Career Home - select the next scheduled match - preparation - Start.
echo Complete the first half and wait for the halftime popup. The first-half log is saved live.
echo Press 2H Start when ready. A separate second-half log starts automatically.
echo Finish the match; the second-half log is saved live and marked complete at match end.
echo After the match result is saved, close the game window so CMD can finalize verification.
set "STAGE=GODOT_LIVE_SESSION"
powershell -NoProfile -ExecutionPolicy Bypass -File "%CD%\tools\capture_match_halves.ps1" -GodotExe "%GODOT_EXE%" -ProjectPath "%CD%" -EngineLog "!ENGINE_LOG!" -FirstHalfLog "!FIRST_HALF_LOG!" -SecondHalfLog "!SECOND_HALF_LOG!"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Live half-log capture failed. Review first/second-half logs and the engine log; capture exit code is !EXIT_CODE!."
  goto :fail
)
if not exist "!FIRST_HALF_LOG!" (set "EXIT_CODE=13" & set "CAUSE=First-half log was not created." & goto :fail)
if not exist "!SECOND_HALF_LOG!" (set "EXIT_CODE=14" & set "CAUSE=Second-half log was not created." & goto :fail)
for %%F in ("!ENGINE_LOG!") do set "ENGINE_LOG_SIZE=%%~zF"
>> "%LOG%" echo [INFO] engine_log_size_bytes=!ENGINE_LOG_SIZE!
>> "%LOG%" echo [INFO] first_half_log=!FIRST_HALF_LOG!
>> "%LOG%" echo [INFO] second_half_log=!SECOND_HALF_LOG!
echo [90%%] ANALYZING_CAPTURED_LOG
>> "%LOG%" echo [FC_Sim] CAPTURE_COMPLETE scope=FULL_MATCH first_half=SEPARATE second_half=SEPARATE
echo [100%%] MATCH_LOGS_CAPTURED
echo FIRST_HALF_LOG=!FIRST_HALF_LOG!
echo SECOND_HALF_LOG=!SECOND_HALF_LOG!
echo ENGINE_LOG=!ENGINE_LOG!
echo SUMMARY_LOG=!LOG!
exit /b 0

:fail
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

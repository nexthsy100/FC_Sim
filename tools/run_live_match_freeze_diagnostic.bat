@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
set "STAGE=INIT"
set "EXIT_CODE=0"

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
set "LOG=%CD%\Log\live_match_freeze_%STAMP%.txt"
set "ENGINE_LOG=%CD%\Log\live_match_engine_%STAMP%.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] Live match freeze diagnostic session
>> "%LOG%" echo [INFO] This launcher does NOT start a match automatically.
>> "%LOG%" echo [INFO] Start exactly one match manually, observe it, then close the game.
>> "%LOG%" echo [INFO] Expected branch: upgrade/open-football-2.0.0
>> "%LOG%" echo [INFO] Capture scope: first half only; close the game at halftime.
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
rem Open the GUI editor for its normal first-scan/import; closing the editor continues to runtime.
echo.
echo [35%%] OPENING_GODOT_EDITOR_FOR_FIRST_IMPORT
echo Godot Editor will open first. Wait until the filesystem scan/import finishes,
echo then close the EDITOR window. The game window will open automatically afterward.
set "STAGE=GODOT_EDITOR_IMPORT"
"%GODOT_EXE%" --editor --path "%CD%" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Godot Editor exited with a non-zero code during asset import."
  goto :fail
)
rem Godot cache filenames include content hashes; never pin a hash from a previous import.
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

echo.
echo [65%%] LAUNCHING_GAME
echo Match will NOT start automatically.
echo In the game: Career Home - select the next scheduled match - preparation - Start.
echo Play ONLY the first half. At the halftime screen, do NOT press 2H Start; close the game window.
echo This captures the first-half log without running the second half.
echo The diagnostic log will be finalized after the game closes.
set "STAGE=GODOT_LIVE_SESSION"
"%GODOT_EXE%" --log-file "!ENGINE_LOG!" --path "%CD%"
set "EXIT_CODE=!ERRORLEVEL!"
if exist "!ENGINE_LOG!" (
  >> "%LOG%" echo.
  >> "%LOG%" echo [FC_Sim] BEGIN_ENGINE_LOG
  type "!ENGINE_LOG!" >> "%LOG%"
  >> "%LOG%" echo [FC_Sim] END_ENGINE_LOG
) else (
  >> "%LOG%" echo [FAIL] ENGINE_LOG_MISSING path=!ENGINE_LOG!
)
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Godot exited with a non-zero code. Review the appended engine log."
  goto :fail
)
if not exist "!ENGINE_LOG!" (
  set "EXIT_CODE=13"
  set "CAUSE=Godot did not create the requested --log-file output. Check the Godot 4.7.2 executable and write permissions."
  goto :fail
)
for %%F in ("!ENGINE_LOG!") do set "ENGINE_LOG_SIZE=%%~zF"
if "!ENGINE_LOG_SIZE!"=="0" (
  set "EXIT_CODE=14"
  set "CAUSE=Godot created an empty engine log. No engine output was captured."
  goto :fail
)
>> "%LOG%" echo [INFO] engine_log_size_bytes=!ENGINE_LOG_SIZE!

echo [90%%] ANALYZING_CAPTURED_LOG
>> "%LOG%" echo.
>> "%LOG%" echo [FC_Sim] Launcher closed; log capture complete.
findstr /L /C:"[MatchMotionDiag]" /C:"[MatchPlayerMovementWindowDiag]" /C:"[MatchStoppageEventDiag]" /C:"[MatchStoppagePlayerResponseDiag]" /C:"[FC_Sim][StateCycleDiag]" /C:"[FC_Sim][PassingRunningDecisionDiag]" /C:"[FC_Sim][PassingRunningTransitionDiag]" /C:"[GoalKickPhaseDiag]" /C:"[RestartAwardDiag]" /C:"[RestartTimeoutDiag]" "%LOG%" >nul
if errorlevel 1 (
  set "CAUSE=No first-half motion or restart diagnostic samples found. Confirm that the match reached halftime and that the diagnostic build is loaded."
  set "EXIT_CODE=10"
  goto :fail
)
findstr /L /C:"period=HalfTime" "!ENGINE_LOG!" >nul
if errorlevel 1 (
  set "CAUSE=The engine log does not contain period=HalfTime. First-half completion was not verified; do not treat this capture as complete."
  set "EXIT_CODE=15"
  goto :fail
)
findstr /L /C:"period=SecondHalf" "!ENGINE_LOG!" >nul
if not errorlevel 1 (
  set "CAUSE=Second-half activity was detected although this diagnostic is first-half-only."
  set "EXIT_CODE=16"
  goto :fail
)
>> "%LOG%" echo [FC_Sim] CAPTURE_COMPLETE scope=FIRST_HALF_ONLY halftime=VERIFIED second_half=NOT_STARTED
echo [100%%] LOG_CAPTURED
echo LOG=%LOG%
echo.
echo Key diagnostic markers:
findstr /L /C:"[GoalKickPhaseDiag]" /C:"[RestartAwardDiag]" /C:"[RestartTickEntryDiag]" /C:"[RestartApproachDiag]" /C:"[RestartTimeoutDiag]" /C:"[MatchMotionDiag]" /C:"[MatchPlayerMovementWindowDiag]" /C:"[MatchStoppageEventDiag]" /C:"[MatchStoppagePlayerResponseDiag]" /C:"[FC_Sim][StateCycleDiag]" /C:"[FC_Sim][PassingRunningDecisionDiag]" /C:"[FC_Sim][PassingRunningTransitionDiag]" /C:"[MatchFullFreezeCandidate]" /C:"[MatchBallStallCandidate]" /C:"[MatchUserPlayerStallCandidate]" /C:"[MatchFullFreezeRecovered]" /C:"[MatchBallStallRecovered]" "%LOG%" | powershell -NoProfile -Command "$input | Select-Object -Last 120"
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

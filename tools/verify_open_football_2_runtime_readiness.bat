@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Open Football 2.0.0 Runtime Readiness

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
cd /d "%ROOT%" || (
  echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1
  exit /b 1
)
if not exist "Log" mkdir "Log"
set "LOG=%ROOT%\Log\open_football_2_runtime_readiness.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "STAGE=INITIALIZE"
set "RC=1"
set "CAUSE=Not started"

> "%LOG%" echo [FC_Sim] Open Football 2.0.0 bounded runtime readiness
>> "%LOG%" echo [INFO] No full match simulation; live session is created and cancelled with zero ticks.
>> "%LOG%" echo [INFO] Halftime UI uses a synthetic snapshot; match screen entry does not start a session.
>> "%LOG%" echo [INFO] Expected branch=upgrade/open-football-2.0.0
>> "%LOG%" echo [INFO] GODOT_EXE=%GODOT_EXE%

echo [0%%] OPEN_FOOTBALL_2_RUNTIME_READINESS
echo ROOT=%ROOT%
echo LOG=%LOG%

set "STAGE=CHECK_BRANCH"
echo [10%%] CHECK_BRANCH
for /f %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="upgrade/open-football-2.0.0" (
  set "RC=1"
  set "CAUSE=Expected upgrade/open-football-2.0.0; found %CURRENT_BRANCH%."
  goto :failed
)

set "STAGE=CHECK_GODOT_AND_NATIVE"
echo [20%%] CHECK_GODOT_AND_NATIVE
if not exist "%GODOT_EXE%" (
  set "RC=2"
  set "CAUSE=Godot 4.7.2 not found: %GODOT_EXE%"
  goto :failed
)
if not exist "dll\fc_sim_native.dll" (
  set "RC=2"
  set "CAUSE=Native Release DLL is missing."
  goto :failed
)
if not exist "dll\fc_sim_native.gdextension" (
  set "RC=2"
  set "CAUSE=GDExtension configuration is missing."
  goto :failed
)

set "FC_SIM_SAFE_VERIFY=1"

set "STAGE=LIVE_NATIVE_SESSION_ZERO_TICK"
echo [35%%] LIVE_NATIVE_SESSION_ZERO_TICK
>> "%LOG%" echo.
>> "%LOG%" echo ===== LIVE_NATIVE_SESSION_ZERO_TICK =====
call "tools\verify_live_native_api.bat" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Native API/session identity check failed; see live_native_api_verify_fresh.txt."
  goto :failed
)

set "STAGE=HALFTIME_ENGINE_AND_UI"
echo [60%%] HALFTIME_ENGINE_AND_UI
>> "%LOG%" echo.
>> "%LOG%" echo ===== HALFTIME_ENGINE_AND_UI =====
call "tools\verify_halftime_transition.bat" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Halftime engine/UI transition verification failed; see halftime_engine_tests.txt and halftime_transition_ui.txt."
  goto :failed
)

set "STAGE=MATCH_SCREEN_ENTRY_NO_SESSION"
echo [85%%] MATCH_SCREEN_ENTRY_NO_SESSION
>> "%LOG%" echo.
>> "%LOG%" echo ===== MATCH_SCREEN_ENTRY_NO_SESSION =====
call "tools\verify_match_screen_entry.bat" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Match screen entry smoke test failed; see match_screen_entry_smoke.txt."
  goto :failed
)

set "STAGE=VERIFY_NO_SIMULATION_GUARD"
echo [95%%] VERIFY_NO_SIMULATION_GUARD
findstr /C:"ticks_advanced=0" "Log\live_native_api_verify_fresh.txt" >nul
if errorlevel 1 (
  set "RC=1"
  set "CAUSE=Zero-tick session cancellation marker is missing."
  goto :failed
)
findstr /C:"simulation_started=false" "Log\match_screen_entry_smoke.txt" >nul
if errorlevel 1 (
  set "RC=1"
  set "CAUSE=Match-screen no-simulation marker is missing."
  goto :failed
)
findstr /C:"HALFTIME_UI_TRANSITION_OK" "Log\halftime_transition_ui.txt" >nul
if errorlevel 1 (
  set "RC=1"
  set "CAUSE=Halftime UI success marker is missing."
  goto :failed
)

>> "%LOG%" echo.
>> "%LOG%" echo [100%%] PASS: bounded native session, halftime transition, and match-screen readiness.
>> "%LOG%" echo [INFO] No full match simulation or match-clock progression was run.
echo [100%%] PASS: bounded runtime readiness checks
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo [INFO] No full match simulation was run.
exit /b 0

:failed
>> "%LOG%" echo.
>> "%LOG%" echo [FAIL] STAGE=%STAGE% EXIT_CODE=!RC! CAUSE=!CAUSE!
echo.
echo [FAIL] OPEN_FOOTBALL_2_RUNTIME_READINESS
echo STAGE=%STAGE%
echo EXIT_CODE=!RC!
echo CAUSE=!CAUSE!
echo LOG=%LOG%
if exist "%LOG%" (
  echo ----- VERIFY LOG TAIL -----
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
  echo ----- END VERIFY LOG TAIL -----
)
exit /b !RC!

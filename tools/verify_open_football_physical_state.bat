@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
cd /d "%~dp0.."
if errorlevel 1 (
  echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
  exit /b 1
)
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\open_football_physical_state_verify.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "BRANCH=upgrade/open-football-2.0.0"
set "STAGE=CHECK_BRANCH"
set "RC=1"
set "CAUSE=Not started"
> "%LOG%" echo [FC_Sim] Open Football post-match physical state verification
>> "%LOG%" echo [INFO] No full match simulation. Native unit tests, Godot persistence test, DLL load only.
>> "%LOG%" echo [INFO] Expected branch=%BRANCH%
echo [0%%] OPEN_FOOTBALL_PHYSICAL_STATE_VERIFY
echo ROOT=%CD%
echo LOG=%LOG%

for /f %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="%BRANCH%" (
  set "CAUSE=Expected %BRANCH%; found %CURRENT_BRANCH%."
  goto :failed
)
if not exist "%GODOT_EXE%" (
  set "RC=2"
  set "STAGE=GODOT_DISCOVERY"
  set "CAUSE=Godot 4.7.2 not found: %GODOT_EXE%"
  goto :failed
)

set "STAGE=NATIVE_PHYSICAL_STATE_UNIT_TESTS"
echo [20%%] NATIVE_PHYSICAL_STATE_UNIT_TESTS
cargo test --locked --manifest-path "native\Cargo.toml" --lib fc_sim_physical_state_bridge_tests >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Native physical-state restore/exertion tests failed."
  goto :failed
)

set "STAGE=NATIVE_DISCIPLINE_LIFECYCLE_UNIT_TESTS"
echo [32%%] NATIVE_DISCIPLINE_LIFECYCLE_UNIT_TESTS
cargo test --locked --manifest-path "native\Cargo.toml" --lib fc_sim_discipline_bridge_tests >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Native competition-family card accumulation, suspension serving, or persistence tests failed."
  goto :failed
)

set "STAGE=NATIVE_RELEASE_BUILD"
echo [50%%] NATIVE_RELEASE_BUILD
call "tools\build_native_release.bat" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Native Release build or focused dependency tests failed."
  goto :failed
)

set "STAGE=GODOT_PROJECT_PARSE"
echo [70%%] GODOT_PROJECT_PARSE
"%GODOT_EXE%" --headless --editor --path "%CD%" --quit > "Log\physical_state_godot_parse.txt" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Godot 4.7.2 project parse scan failed."
  goto :failed
)
findstr /I /C:"SCRIPT ERROR" /C:"Parse Error" /C:"Failed to load script" "Log\physical_state_godot_parse.txt" >nul
if not errorlevel 1 (
  set "RC=1"
  set "CAUSE=Godot project scan reported script parse/load errors."
  goto :failed
)

set "STAGE=IDEMPOTENT_PHYSICAL_STATE_PERSISTENCE"
echo [85%%] IDEMPOTENT_PHYSICAL_STATE_PERSISTENCE
set "FC_SIM_SAFE_VERIFY=1"
set "FC_SIM_SEASON1_RUN_ID=physical_state_verify_%RANDOM%_%RANDOM%"
"%GODOT_EXE%" --headless --path "%CD%" --script "tools\verify_player_physical_state_persistence.gd" > "Log\physical_state_persistence_test.txt" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Godot physical-state idempotency/save-reload test failed."
  goto :failed
)
findstr /C:"PHYSICAL_STATE_PERSISTENCE_OK" "Log\physical_state_persistence_test.txt" >nul
if errorlevel 1 (
  set "RC=1"
  set "CAUSE=Physical-state persistence success marker is missing."
  goto :failed
)

set "STAGE=NATIVE_DLL_RUNTIME_LOAD"
echo [95%%] NATIVE_DLL_RUNTIME_LOAD
call "tools\verify_native_dll_runtime.bat" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Godot could not load the rebuilt Native DLL."
  goto :failed
)

>> "%LOG%" echo [100%%] PASS: official exertion/recovery and competition discipline tests, state persistence, Native Release build and Godot DLL load.
>> "%LOG%" echo [INFO] No full match simulation or live match ticks were run.
echo [100%%] PASS: Open Football physical state and discipline bridge verification
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo [INFO] No full match simulation was run.
exit /b 0

:failed
>> "%LOG%" echo [FAIL] STAGE=%STAGE% EXIT_CODE=!RC! CAUSE=!CAUSE!
echo.
echo [FAIL] OPEN_FOOTBALL_PHYSICAL_STATE_VERIFY
echo STAGE=%STAGE%
echo EXIT_CODE=!RC!
echo CAUSE=!CAUSE!
echo LOG=%LOG%
if exist "%LOG%" (
  echo ----- VERIFY LOG TAIL -----
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
  echo ----- END VERIFY LOG TAIL -----
)
if exist "Log\physical_state_persistence_test.txt" (
  echo ----- GODOT PERSISTENCE TEST TAIL -----
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath 'Log\physical_state_persistence_test.txt' -Tail 50"
  echo ----- END GODOT PERSISTENCE TEST TAIL -----
)
exit /b !RC!

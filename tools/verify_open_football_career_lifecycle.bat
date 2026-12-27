@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
cd /d "%~dp0.."
if errorlevel 1 (
  echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
  exit /b 1
)
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\open_football_career_lifecycle_verify.txt"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
if defined GODOT_EXE_OVERRIDE set "GODOT_EXE=%GODOT_EXE_OVERRIDE%"
set "BRANCH=upgrade/open-football-2.0.0"
set "STAGE=CHECK_BRANCH"
set "RC=1"
set "CAUSE=Not started"
set "FC_SIM_SEASON1_RUN_ID=career_lifecycle_verify_%RANDOM%_%RANDOM%"
> "%LOG%" echo [FC_Sim] Open Football career lifecycle verification
>> "%LOG%" echo [INFO] branch=%BRANCH%
>> "%LOG%" echo [INFO] isolated_run_id=%FC_SIM_SEASON1_RUN_ID%
>> "%LOG%" echo [INFO] No full match simulation or live match ticks.

echo [0%%] OPEN_FOOTBALL_CAREER_LIFECYCLE_VERIFY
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

set "STAGE=NATIVE_PHYSICAL_AND_DEVELOPMENT_STATE_TESTS"
echo [10%%] NATIVE_PHYSICAL_AND_DEVELOPMENT_STATE_TESTS
cargo test --locked --manifest-path "native\Cargo.toml" --lib fc_sim_physical_state_bridge_tests >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Open Football physical-state, recovery, or development snapshot round-trip tests failed."
  goto :failed
)

set "STAGE=NATIVE_DISCIPLINE_TESTS"
echo [20%%] NATIVE_DISCIPLINE_TESTS
cargo test --locked --manifest-path "native\Cargo.toml" --lib fc_sim_discipline_bridge_tests >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Competition-family card/suspension lifecycle tests failed."
  goto :failed
)

set "STAGE=NATIVE_TRAINING_SKILL_MAPPING_TESTS"
echo [28%%] NATIVE_TRAINING_SKILL_MAPPING_TESTS
cargo test --locked --manifest-path "native\Cargo.toml" --lib career_training_skill_mapping_tests >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=FC_Sim field/GK training attributes do not all map to Open Football SkillKey."
  goto :failed
)

set "STAGE=NATIVE_RELEASE_BUILD"
echo [38%%] NATIVE_RELEASE_BUILD
call "tools\build_native_release.bat" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Native focused tests or Release DLL build failed."
  goto :failed
)

set "STAGE=GODOT_PROJECT_PARSE"
echo [50%%] GODOT_PROJECT_PARSE
"%GODOT_EXE%" --headless --editor --path "%CD%" --quit > "Log\career_lifecycle_godot_parse.txt" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Godot 4.7.2 project parse scan failed."
  goto :failed
)
findstr /I /C:"SCRIPT ERROR" /C:"Parse Error" /C:"Failed to load script" "Log\career_lifecycle_godot_parse.txt" >nul
if not errorlevel 1 (
  set "RC=1"
  set "CAUSE=Godot project scan reported script parse/load errors."
  goto :failed
)

set "STAGE=TRAINING_REWARD_PERSISTENCE_AND_ROLLBACK"
echo [62%%] TRAINING_REWARD_PERSISTENCE_AND_ROLLBACK
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_fc_training_reward_integration.gd" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Training XP, fitness, date, weekly limits, or rollback integration failed."
  goto :failed
)

set "STAGE=TRAINING_GROWTH_DISTRIBUTION"
echo [68%%] TRAINING_GROWTH_DISTRIBUTION
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_fc_training_growth_distribution.gd" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Seven-drill field/GK attribute coverage or XP conservation test failed."
  goto :failed
)

set "STAGE=OFFICIAL_OPEN_FOOTBALL_TRAINING_GROWTH"
echo [70%%] OFFICIAL_OPEN_FOOTBALL_TRAINING_GROWTH
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_fc_training_official_growth.gd" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Official Open Football training, actual skill growth, age/potential limits, or save/reload verification failed."
  goto :failed
)

set "STAGE=FIXTURE_COMMIT_AND_RETRY_IDEMPOTENCY"
echo [76%%] FIXTURE_COMMIT_AND_RETRY_IDEMPOTENCY
"%GODOT_EXE%" --headless --path "%CD%" "res://tools/verify_fixture_persistence.tscn" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Fixture result, career stats, schedule commit, or retry recovery test failed."
  goto :failed
)

set "STAGE=PLAYER_PHYSICAL_STATE_SAVE_RELOAD"
echo [85%%] PLAYER_PHYSICAL_STATE_SAVE_RELOAD
set "FC_SIM_SAFE_VERIFY=1"
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_player_physical_state_persistence.gd" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Physical state and fixture ledger save/reload test failed."
  goto :failed
)

set "STAGE=NATIVE_DLL_RUNTIME_LOAD"
echo [94%%] NATIVE_DLL_RUNTIME_LOAD
call "tools\verify_native_dll_runtime.bat" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
  set "CAUSE=Godot could not load the rebuilt Native DLL."
  goto :failed
)

>> "%LOG%" echo [100%%] PASS: recovery, discipline, official training skill growth, age/potential limits, save/reload, fixture commit, physical/development-state persistence, Native Release and DLL load.
>> "%LOG%" echo [INFO] Official PlayerTraining::train and PlayerTrainingResult::apply_to_player are connected to all seven FC_Sim drills.
>> "%LOG%" echo [INFO] No full match simulation or live match ticks were run.
>> "%LOG%" echo [INFO] No full match simulation or live match ticks were run.
echo [100%%] PASS: Open Football career lifecycle bounded verification
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo [INFO] No full match simulation was run.
exit /b 0

:failed
>> "%LOG%" echo [FAIL] STAGE=%STAGE% EXIT_CODE=!RC! CAUSE=!CAUSE!
echo.
echo [FAIL] OPEN_FOOTBALL_CAREER_LIFECYCLE_VERIFY
echo STAGE=%STAGE%
echo EXIT_CODE=!RC!
echo CAUSE=!CAUSE!
echo LOG=%LOG%
if exist "%LOG%" (
  echo ----- VERIFY LOG TAIL -----
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 80"
  echo ----- END VERIFY LOG TAIL -----
)
if exist "Log\career_lifecycle_godot_parse.txt" (
  echo ----- GODOT PARSE LOG TAIL -----
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath 'Log\career_lifecycle_godot_parse.txt' -Tail 35"
  echo ----- END GODOT PARSE LOG TAIL -----
)
exit /b !RC!

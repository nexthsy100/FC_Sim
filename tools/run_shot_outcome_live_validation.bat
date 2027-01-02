@echo off
setlocal EnableExtensions EnableDelayedExpansion

rem FC_Sim: run 10 real Open Football fixtures and validate live shot outcomes.
rem Existing baseline logs/results are never overwritten. A unique run folder is created.

set "ROOT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot_v472.exe"
set "EXPECTED_BUILD=FC_SIM_SEASON1_NATIVE_20270102_SHOT_VOLUME_EPL_CAL_01"
set "FIXTURE_OFFSET=0"
set "FIXTURE_COUNT=10"
if not "%~1"=="" set "FIXTURE_OFFSET=%~1"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE=Unknown failure."

cd /d "%ROOT%" || (
  set "CAUSE=Project folder not found: %ROOT%"
  goto :failed
)

if not exist "%GODOT%" (
  set "CAUSE=Godot 4.7.2 not found: %GODOT%"
  goto :failed
)

if not exist "Log" mkdir "Log"
if not exist "Log" (
  set "CAUSE=Could not create Log folder."
  goto :failed
)

:make_run_dir
set "RUN_ID=%RANDOM%_%RANDOM%"
set "RUN_DIR=Log\shot_outcome_live_validation_%RUN_ID%"
set "RUN_DIR_GODOT=Log/shot_outcome_live_validation_%RUN_ID%"
if exist "%RUN_DIR%" goto :make_run_dir
mkdir "%RUN_DIR%" || (
  set "CAUSE=Could not create unique run output folder: %RUN_DIR%"
  goto :failed
)

set "MATCH_LOG=%RUN_DIR%\match_10.log"
set "RESULT_JSON=%RUN_DIR%\match_10_results.json"
set "RESULT_GODOT_PATH=res://%RUN_DIR_GODOT%/match_10_results.json"
set "BUILD_LOG_COPY=%RUN_DIR%\native_build_windows.txt"
set "LEDGER=%RUN_DIR%\live_shot_ledger.json"
set "OBSERVATIONS=%RUN_DIR%\live_observations.json"
set "INPUTS=%RUN_DIR%\live_calculation_inputs.jsonl"
set "REPLAY=%RUN_DIR%\live_calculation_results.jsonl"
set "REPLAY_REPEAT=%RUN_DIR%\live_calculation_results_repeat.jsonl"
set "AUDIT=%RUN_DIR%\live_player_stats_audit.json"
set "FINAL_AUDIT=%RUN_DIR%\complete_validation_audit.json"
set "RUN_LOG=%RUN_DIR%\validation_run.txt"
set "SELF_TEST_LOG=%RUN_DIR%\self_tests.log"

echo ============================================================
echo FC_Sim actual match data connection validation
echo BRANCH=main
echo FIXTURE_OFFSET=%FIXTURE_OFFSET%
echo FIXTURE_COUNT=%FIXTURE_COUNT%
echo EXPECTED_BUILD=%EXPECTED_BUILD%
echo RUN_DIR=%RUN_DIR%
echo ============================================================

> "%RUN_LOG%" echo FC_Sim actual match data connection validation
>>"%RUN_LOG%" echo RUN_DIR=%RUN_DIR%
>>"%RUN_LOG%" echo EXPECTED_BUILD=%EXPECTED_BUILD%
>>"%RUN_LOG%" echo SHOT_OUTCOME_CAPTURE=ENABLED_FOR_VALIDATION_ONLY
>>"%RUN_LOG%" echo FIXTURE_OFFSET=%FIXTURE_OFFSET%
>>"%RUN_LOG%" echo FIXTURE_COUNT=%FIXTURE_COUNT%

set "STAGE=BUILD_NATIVE_RELEASE"
echo [5%%] BUILD_NATIVE_RELEASE
echo [5%%] BUILD_NATIVE_RELEASE>>"%RUN_LOG%"
call native\build_windows.bat
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Native Release build failed. See Log\native_build_windows.txt and %BUILD_LOG_COPY%"
  goto :failed
)
if exist "Log\native_build_windows.txt" copy /y "Log\native_build_windows.txt" "%BUILD_LOG_COPY%" >nul

set "STAGE=RUN_VALIDATION_SELF_TESTS"
echo [15%%] RUN_VALIDATION_SELF_TESTS
echo [15%%] RUN_VALIDATION_SELF_TESTS>>"%RUN_LOG%"
python tools\shot_outcome_lab\build_live_shot_ledger.py --self-test >> "%SELF_TEST_LOG%" 2>&1
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  set "CAUSE=Shot ledger self-test failed. See %SELF_TEST_LOG%"
  goto :failed
)
python tools\shot_outcome_lab\extract_live_observations.py --self-test >> "%SELF_TEST_LOG%" 2>&1
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  set "CAUSE=Live observation extractor self-test failed. See %SELF_TEST_LOG%"
  goto :failed
)
python tools\shot_outcome_lab\prepare_live_outcome_inputs.py --self-test >> "%SELF_TEST_LOG%" 2>&1
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  set "CAUSE=Outcome Lab input preparation self-test failed. See %SELF_TEST_LOG%"
  goto :failed
)
python tools\shot_outcome_lab\audit_live_player_stats.py --self-test >> "%SELF_TEST_LOG%" 2>&1
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  set "CAUSE=Official player stats audit self-test failed. See %SELF_TEST_LOG%"
  goto :failed
)
python tools\shot_outcome_lab\audit_complete_live_validation.py --self-test >> "%SELF_TEST_LOG%" 2>&1
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  set "CAUSE=Complete live validation audit self-test failed. See %SELF_TEST_LOG%"
  goto :failed
)
cargo run --locked --manifest-path vendor\open-football\src\core\Cargo.toml --bin shot_outcome_live_replay -- --self-test >> "%SELF_TEST_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "STAGE=RUN_SHOT_OUTCOME_REPLAY_SELF_TEST"
  set "CAUSE=Rust production ShotOutcomeMath replay self-test failed. See %SELF_TEST_LOG%"
  goto :failed
)
cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --features match-logs fc_sim_ -- --nocapture >> "%SELF_TEST_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "STAGE=RUN_SHOT_DECISION_CALIBRATION_TESTS"
  set "CAUSE=FC_Sim shot-decision calibration regression tests failed. See %SELF_TEST_LOG%"
  goto :failed
)

set "STAGE=RUN_10_REAL_MATCHES"
echo [25%%] RUN_10_REAL_MATCHES
echo [25%%] RUN_10_REAL_MATCHES>>"%RUN_LOG%"
set "FC_SIM_CAPTURE_SHOT_OUTCOME_LOGS=1"
"%GODOT%" --headless --path "%ROOT%" --script res://tools/run_outcome_simulation_10.gd -- --output "%RESULT_GODOT_PATH%" --fixture-offset "%FIXTURE_OFFSET%" --fixture-count "%FIXTURE_COUNT%" > "%MATCH_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
set "FC_SIM_CAPTURE_SHOT_OUTCOME_LOGS="
echo GODOT_EXIT_CODE=!EXIT_CODE!
echo GODOT_EXIT_CODE=!EXIT_CODE!>>"%RUN_LOG%"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=10-match simulation failed. See %MATCH_LOG%"
  goto :failed
)
if not exist "%RESULT_JSON%" (
  set "EXIT_CODE=2"
  set "CAUSE=Simulation returned success but per-run native result JSON is missing: %RESULT_JSON%"
  goto :failed
)
findstr /L /C:"[FC_SIM_NATIVE_LOAD] status=LOADED build=%EXPECTED_BUILD%" "%MATCH_LOG%" >nul
if errorlevel 1 (
  set "EXIT_CODE=3"
  set "CAUSE=Expected native build identity was not found in the real match log."
  goto :failed
)
echo [PASS] %FIXTURE_COUNT% real matches completed; native build identity confirmed.

set "STAGE=BUILD_SHOT_LEDGER"
echo [40%%] BUILD_SHOT_LEDGER
python tools\shot_outcome_lab\build_live_shot_ledger.py --input "%MATCH_LOG%" --output "%LEDGER%"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Shot ledger generation failed."
  goto :failed
)
echo [PASS] Fixture-scoped shot ledger created.

set "STAGE=EXTRACT_LIVE_OBSERVATIONS"
echo [55%%] EXTRACT_LIVE_OBSERVATIONS
python tools\shot_outcome_lab\extract_live_observations.py --input "%MATCH_LOG%" --output "%OBSERVATIONS%"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Live observation extraction failed."
  goto :failed
)
echo [PASS] Live observation summary created.

set "STAGE=PREPARE_RUST_INPUTS"
echo [70%%] PREPARE_RUST_INPUTS
python tools\shot_outcome_lab\prepare_live_outcome_inputs.py --input "%LEDGER%" --output "%INPUTS%"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Outcome Lab input preparation failed."
  goto :failed
)
echo [PASS] Actual match inputs prepared without imputing missing values.

set "STAGE=RUST_OUTCOME_REPLAY"
echo [85%%] RUST_OUTCOME_REPLAY
cargo run --locked --manifest-path vendor\open-football\src\core\Cargo.toml --bin shot_outcome_live_replay -- --input "%INPUTS%" --output "%REPLAY%"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Rust live outcome replay failed."
  goto :failed
)
echo [PASS] Rust production outcome calculations completed.

set "STAGE=REPLAY_REPRODUCIBILITY"
echo [90%%] REPLAY_REPRODUCIBILITY
cargo run --locked --manifest-path vendor\open-football\src\core\Cargo.toml --bin shot_outcome_live_replay -- --input "%INPUTS%" --output "%REPLAY_REPEAT%"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Repeated Rust outcome replay failed."
  goto :failed
)
fc /b "%REPLAY%" "%REPLAY_REPEAT%" >nul
if errorlevel 1 (
  set "EXIT_CODE=4"
  set "CAUSE=Repeated Rust replay output differs for identical fixed inputs. See %REPLAY% and %REPLAY_REPEAT%"
  goto :failed
)
echo [PASS] Identical fixed inputs produced byte-identical Rust replay output.
>>"%SELF_TEST_LOG%" echo [PASS] identical fixed-input replay output is byte-identical.

set "STAGE=KEEPER_BODY_PHYSICS_TEST"
echo [92%%] KEEPER_BODY_PHYSICS_TEST
cargo test --locked --manifest-path vendor\open-football\src\core\Cargo.toml --lib it_comes_off_him_slower_and_outward >> "%SELF_TEST_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=KeeperBody rebound physics unit test failed. See %SELF_TEST_LOG%"
  goto :failed
)
echo [PASS] KeeperBody rebound physics unit test passed.
cargo test --locked --manifest-path vendor\open-football\src\core\Cargo.toml --lib captured_body_contact_replays_the_exact_production_rebound >> "%SELF_TEST_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=KeeperBody replay equality unit test failed. See %SELF_TEST_LOG%"
  goto :failed
)
echo [PASS] KeeperBody production/replay equality test passed.

set "STAGE=AUDIT_OFFICIAL_PLAYER_STATS"
echo [95%%] AUDIT_OFFICIAL_PLAYER_STATS
python tools\shot_outcome_lab\audit_live_player_stats.py --ledger "%LEDGER%" --stats "%RESULT_JSON%" --output "%AUDIT%"
set "AUDIT_EXIT=!ERRORLEVEL!"
if "!AUDIT_EXIT!"=="0" (
  set "AUDIT_STATUS=PASS"
) else if "!AUDIT_EXIT!"=="3" (
  set "AUDIT_STATUS=MISMATCH_OR_INCOMPLETE"
  set "EXIT_CODE=3"
  set "CAUSE=Official player statistics do not match event-derived credits. Inspect %AUDIT%"
  goto :failed
) else (
  set "EXIT_CODE=!AUDIT_EXIT!"
  set "CAUSE=Official player statistics audit could not complete."
  goto :failed
)

set "STAGE=COMPLETE_LIVE_DATA_AUDIT"
echo [98%%] COMPLETE_LIVE_DATA_AUDIT
python tools\shot_outcome_lab\audit_complete_live_validation.py --matches "%RESULT_JSON%" --ledger "%LEDGER%" --inputs "%INPUTS%" --replay "%REPLAY%" --stats-audit "%AUDIT%" --output "%FINAL_AUDIT%"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Complete live data acceptance audit failed. Inspect %FINAL_AUDIT%"
  goto :failed
)
echo [PASS] 10-match end-to-end Shot Outcome acceptance audit passed.

set "STAGE=COMPLETE"
set "EXIT_CODE=0"
echo.
echo ============================================================
echo [100%%] PIPELINE COMPLETE
echo PLAYER_STATS_AUDIT=!AUDIT_STATUS!
echo MATCH_LOG=%MATCH_LOG%
echo MATCH_RESULTS=%RESULT_JSON%
echo SHOT_LEDGER=%LEDGER%
echo OBSERVATIONS=%OBSERVATIONS%
echo RUST_INPUTS=%INPUTS%
echo RUST_RESULTS=%REPLAY%
echo PLAYER_STATS_AUDIT_FILE=%AUDIT%
echo COMPLETE_VALIDATION_AUDIT=%FINAL_AUDIT%
echo EXIT_CODE=0
echo ============================================================
>>"%RUN_LOG%" echo PLAYER_STATS_AUDIT=!AUDIT_STATUS!
>>"%RUN_LOG%" echo EXIT_CODE=0
>>"%RUN_LOG%" echo MATCH_LOG=%MATCH_LOG%
>>"%RUN_LOG%" echo MATCH_RESULTS=%RESULT_JSON%
>>"%RUN_LOG%" echo SHOT_LEDGER=%LEDGER%
>>"%RUN_LOG%" echo OBSERVATIONS=%OBSERVATIONS%
>>"%RUN_LOG%" echo RUST_INPUTS=%INPUTS%
>>"%RUN_LOG%" echo RUST_RESULTS=%REPLAY%
>>"%RUN_LOG%" echo PLAYER_STATS_AUDIT_FILE=%AUDIT%
>>"%RUN_LOG%" echo COMPLETE_VALIDATION_AUDIT=%FINAL_AUDIT%
>>"%RUN_LOG%" echo SELF_TEST_LOG=%SELF_TEST_LOG%
echo SELF_TEST_LOG=%SELF_TEST_LOG%
echo.
if not defined FC_SIM_BATCH_MODE pause
exit /b 0

:failed
echo.
echo [FAIL] STAGE=%STAGE%
echo CAUSE=%CAUSE%
echo EXIT_CODE=!EXIT_CODE!
if defined RUN_DIR echo RUN_DIR=%RUN_DIR%
if defined MATCH_LOG echo MATCH_LOG=%MATCH_LOG%
if defined RESULT_JSON echo MATCH_RESULTS=%RESULT_JSON%
if defined LEDGER echo SHOT_LEDGER=%LEDGER%
if defined OBSERVATIONS echo OBSERVATIONS=%OBSERVATIONS%
if defined INPUTS echo RUST_INPUTS=%INPUTS%
if defined REPLAY echo RUST_RESULTS=%REPLAY%
if defined AUDIT echo PLAYER_STATS_AUDIT_FILE=%AUDIT%
if defined FINAL_AUDIT echo COMPLETE_VALIDATION_AUDIT=%FINAL_AUDIT%
if defined SELF_TEST_LOG echo SELF_TEST_LOG=%SELF_TEST_LOG%
if defined RUN_LOG (
  >>"%RUN_LOG%" echo FAIL_STAGE=%STAGE%
  >>"%RUN_LOG%" echo CAUSE=%CAUSE%
  >>"%RUN_LOG%" echo EXIT_CODE=!EXIT_CODE!
  >>"%RUN_LOG%" echo MATCH_LOG=%MATCH_LOG%
  >>"%RUN_LOG%" echo MATCH_RESULTS=%RESULT_JSON%
  >>"%RUN_LOG%" echo SHOT_LEDGER=%LEDGER%
  >>"%RUN_LOG%" echo OBSERVATIONS=%OBSERVATIONS%
  >>"%RUN_LOG%" echo RUST_INPUTS=%INPUTS%
  >>"%RUN_LOG%" echo RUST_RESULTS=%REPLAY%
  >>"%RUN_LOG%" echo PLAYER_STATS_AUDIT_FILE=%AUDIT%
  >>"%RUN_LOG%" echo COMPLETE_VALIDATION_AUDIT=%FINAL_AUDIT%
  >>"%RUN_LOG%" echo SELF_TEST_LOG=%SELF_TEST_LOG%
)
echo.
if not defined FC_SIM_BATCH_MODE pause
exit /b !EXIT_CODE!

@echo off
setlocal EnableExtensions EnableDelayedExpansion
set "LOG=Log\verify_shot_player_decision_lab.txt"
if not exist Log mkdir Log
> "%LOG%" echo FC_Sim real-player shot decision lab verification

echo [0/14] FC_Sim real-player skill to SHOOT/PASS/HOLD offline lab
where py >nul 2>nul
if errorlevel 1 (
  echo [FAIL] STAGE=PYTHON_LAUNCHER EXIT_CODE=2 CAUSE=Python launcher not found.
  exit /b 2
)
where cargo >nul 2>nul
if errorlevel 1 (
  echo [FAIL] STAGE=RUST_TOOLCHAIN EXIT_CODE=2 CAUSE=Cargo not found.
  exit /b 2
)

echo [1/14] Python syntax checks
py -3 -m py_compile tools\shot_player_skill_lab.py tools\shot_player_decision_corpus.py tools\summarize_shot_player_decision.py tools\shot_player_boundary_corpus.py tools\summarize_shot_player_boundary.py tools\run_shot_player_epl_combo_lab.py tools\compress_shot_player_decision_artifacts.py >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PY_COMPILE EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)

echo [2/14] Corrected player-skill formula self-test
py -3 tools\shot_player_skill_lab.py --self-test >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=SKILL_SELF_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)

echo [3/14] Player-to-decision corpus self-test
py -3 tools\shot_player_decision_corpus.py --self-test >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=DECISION_CORPUS_SELF_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)

echo [4/14] Regenerate corrected player skill effects
py -3 tools\shot_player_skill_lab.py --output Log\shot_player_skill_effects.csv >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PLAYER_SKILL_LAB EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)

echo [5/14] Build controlled opportunity matrix for every real player
py -3 tools\shot_player_decision_corpus.py --output Log\shot_player_decision_inputs.jsonl >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PLAYER_DECISION_CORPUS EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)


echo [6/14] Run focused production Rust pass-gate boundary unit tests
cargo test --manifest-path vendor\open-football\src\core\Cargo.toml live_pass_gates_match_strict_better_placed_and_release_boundaries --lib >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PRODUCTION_PASS_GATE_UNIT_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)

echo [7/14] Verify gate-model JSON parsing in the offline Rust runner
cargo test --manifest-path tools\shot_decision_lab_rs\Cargo.toml live_gate_model_parses_production_predicates >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=OFFLINE_GATE_MODEL_UNIT_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)
cargo test --manifest-path tools\shot_decision_lab_rs\Cargo.toml epl_ >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=EPL_PROFILE_UNIT_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)

echo [8/14] Replay through shared production Rust ShotDecisionMath
cargo run --manifest-path tools\shot_decision_lab_rs\Cargo.toml -- --input Log\shot_player_decision_inputs.jsonl --profiles candidate_default,fc_sim_default_reference --require-release-gate true --output Log\shot_player_decision_profiles.csv --effects-output Log\shot_player_decision_parameter_effects.csv --opportunities-output Log\shot_player_decision_opportunities.csv >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PRODUCTION_RUST_REPLAY EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)

echo [9/14] Aggregate per-player and per-position decision results
py -3 tools\summarize_shot_player_decision.py --input-jsonl Log\shot_player_decision_inputs.jsonl --opportunities Log\shot_player_decision_opportunities.csv --output Log\shot_player_decision_effects.csv --positions-output Log\shot_player_decision_positions.csv >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PLAYER_DECISION_SUMMARY EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)


echo [10/14] Build targeted settle/history boundary corpora
py -3 tools\shot_player_boundary_corpus.py --self-test >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=BOUNDARY_CORPUS_SELF_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)
py -3 tools\shot_player_boundary_corpus.py --settle-output Log\shot_player_settle_boundary_inputs.jsonl --history-output Log\shot_player_history_boundary_inputs.jsonl >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=BOUNDARY_CORPUS_GENERATION EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)

echo [11/14] Replay settle and history boundaries through production Rust math
cargo run --manifest-path tools\shot_decision_lab_rs\Cargo.toml -- --input Log\shot_player_settle_boundary_inputs.jsonl --profiles epl_reference,epl_settle_short,epl_settle_long,epl_all_four,epl_all_four_settle_short,epl_all_four_settle_long --baseline-profile epl_reference --skip-parameter-effects true --output Log\shot_player_settle_boundary_profiles.csv --effects-output Log\shot_player_settle_boundary_parameter_effects.csv --opportunities-output Log\shot_player_settle_boundary_opportunities.csv >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=SETTLE_BOUNDARY_RUST_REPLAY EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)
cargo run --manifest-path tools\shot_decision_lab_rs\Cargo.toml -- --input Log\shot_player_history_boundary_inputs.jsonl --profiles epl_reference,epl_history_light,epl_history_heavy,epl_all_four,epl_all_four_history_light,epl_all_four_history_heavy --baseline-profile epl_reference --skip-parameter-effects true --output Log\shot_player_history_boundary_profiles.csv --effects-output Log\shot_player_history_boundary_parameter_effects.csv --opportunities-output Log\shot_player_history_boundary_opportunities.csv >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=HISTORY_BOUNDARY_RUST_REPLAY EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)

echo [12/14] Summarize isolated boundary effects
py -3 tools\summarize_shot_player_boundary.py --settle Log\shot_player_settle_boundary_opportunities.csv --history Log\shot_player_history_boundary_opportunities.csv --output Log\shot_player_boundary_summary.csv >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=BOUNDARY_SUMMARY EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)

echo [13/14] EPL factorial design self-test and player/position combination replay
py -3 tools\run_shot_player_epl_combo_lab.py --self-test >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=EPL_FACTORIAL_SELF_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)
py -3 tools\run_shot_player_epl_combo_lab.py --input Log\shot_player_decision_inputs.jsonl --output-dir Log --log Log\shot_player_epl_combo_lab.txt >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=EPL_FACTORIAL_COMBINATIONS EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 80"
  exit /b !CODE!
)

echo [14/14] Verify lossless compression and compress large input/opportunity artifacts
py -3 tools\compress_shot_player_decision_artifacts.py --self-test >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=ARTIFACT_COMPRESSION_SELF_TEST EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
  exit /b !CODE!
)
py -3 tools\compress_shot_player_decision_artifacts.py --inputs Log\shot_player_decision_inputs.jsonl --opportunities Log\shot_player_decision_opportunities.csv >> "%LOG%" 2>&1
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=ARTIFACT_COMPRESSION EXIT_CODE=!CODE!
  powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60"
  exit /b !CODE!
)

>> "%LOG%" echo [PASS] FC_SIM_PLAYER_SHOT_DECISION_LAB
>> "%LOG%" echo [PASS] EXIT_CODE=0
>> "%LOG%" echo [INFO] CAUSE=NONE
>> "%LOG%" echo [INFO] PLAYER_SKILLS=Log\shot_player_skill_effects.csv
>> "%LOG%" echo [INFO] PLAYER_DECISIONS=Log\shot_player_decision_effects.csv
>> "%LOG%" echo [INFO] POSITION_SUMMARY=Log\shot_player_decision_positions.csv
>> "%LOG%" echo [INFO] BOUNDARY_SUMMARY=Log\shot_player_boundary_summary.csv
>> "%LOG%" echo [INFO] OPPORTUNITY_DETAIL=Log\shot_player_decision_opportunities.csv.gz
>> "%LOG%" echo [INFO] VERIFICATION_LOG=%LOG%
>> "%LOG%" echo [INFO] EPL_REFERENCE_SEASON=2025-26
>> "%LOG%" echo [INFO] EPL_REFERENCE_MATCHES=380
>> "%LOG%" echo [INFO] EPL_REFERENCE_SHOTS_PER_MATCH_BOTH_TEAMS=25.01
>> "%LOG%" echo [INFO] EPL_REFERENCE_SHOTS_PER_TEAM_PER_MATCH=12.505
>> "%LOG%" echo [INFO] EPL_REFERENCE_GOALS_PER_MATCH_BOTH_TEAMS=2.75
>> "%LOG%" echo [INFO] FC_SIM_DEFAULT_SHOT_BAR=0.855
>> "%LOG%" echo [INFO] EPL_TARGET_STATUS=SHOT_BAR_NUMERICALLY_CALIBRATED_MATCH_OUTPUT_NOT_MEASURED
>> "%LOG%" echo [INFO] MATCH_SIMULATION=NOT_RUN
>> "%LOG%" echo [INFO] GAME_SAVE_MUTATION=NONE
>> "%LOG%" echo [INFO] EPL_COMBO_PROFILES=Log\shot_player_epl_combo_profiles.csv
>> "%LOG%" echo [INFO] EPL_COMBO_PLAYERS=Log\shot_player_epl_combo_players.csv
>> "%LOG%" echo [INFO] EPL_COMBO_POSITIONS=Log\shot_player_epl_combo_positions.csv
>> "%LOG%" echo [INFO] EPL_SINGLE_VARIABLE_EFFECTS=Log\shot_player_epl_single_variable_effects.csv
>> "%LOG%" echo [INFO] COMPRESSED_INPUT=Log\shot_player_decision_inputs.jsonl.gz
>> "%LOG%" echo [INFO] COMPRESSED_OPPORTUNITIES=Log\shot_player_decision_opportunities.csv.gz
type "%LOG%"
exit /b 0

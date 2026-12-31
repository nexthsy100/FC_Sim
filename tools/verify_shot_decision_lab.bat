@echo off
setlocal EnableExtensions EnableDelayedExpansion
echo [0/6] FC_Sim independent shot decision experiment verification

where py >nul 2>nul
if errorlevel 1 (
  echo [FAIL] STAGE=PYTHON_LAUNCHER EXIT_CODE=2 CAUSE=Python launcher "py" was not found.
  exit /b 2
)
where cargo >nul 2>nul
if errorlevel 1 (
  echo [FAIL] STAGE=RUST_TOOLCHAIN EXIT_CODE=2 CAUSE=Cargo was not found.
  exit /b 2
)

echo [1/6] Python syntax check
py -3 -m py_compile tools\shot_decision_lab.py tools\generate_shot_decision_scenarios.py
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PY_COMPILE EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [2/6] Legacy Python calculator self-test
py -3 tools\shot_decision_lab.py --self-test
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PY_SELF_TEST EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [3/6] Shared production Rust math unit tests
cargo test --manifest-path vendor\open-football\Cargo.toml -p core --features match-logs shot_decision_math
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=SHARED_RUST_UNIT_TESTS EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [4/6] Generate deterministic synthetic opportunity corpus
py -3 tools\generate_shot_decision_scenarios.py --count 1320 --output Log\shot_decision_synthetic_v2.jsonl
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=SCENARIO_GENERATION EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [5/6] Shared production Rust replay: candidate default plus 13 comparison profiles
cargo run --manifest-path tools\shot_decision_lab_rs\Cargo.toml -- --input Log\shot_decision_synthetic_v2.jsonl --profiles all --output Log\shot_decision_profiles.csv --effects-output Log\shot_decision_parameter_effects.csv --opportunities-output Log\shot_decision_opportunities.csv
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=SHARED_RUST_REPLAY EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [6/6] PASS
echo [INFO] REPORT=Log\shot_decision_profiles.csv
echo [INFO] PARAMETER_EFFECTS=Log\shot_decision_parameter_effects.csv
echo [INFO] OPPORTUNITY_DETAIL=Log\shot_decision_opportunities.csv
echo [INFO] INPUT=Log\shot_decision_synthetic_v2.jsonl
echo [INFO] PROFILE_COUNT=14
echo [INFO] COMPARISON_BASELINE=candidate_default
echo [INFO] SCENARIOS=1320
echo [INFO] MATCH_SIMULATION=NOT_RUN
echo [INFO] NATIVE_DLL_REBUILD=NOT_REQUIRED
exit /b 0

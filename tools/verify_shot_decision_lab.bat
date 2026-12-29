@echo off
setlocal EnableExtensions EnableDelayedExpansion
echo [0/5] FC_Sim shared Rust shot decision profile verification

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

echo [1/5] Python syntax check
py -3 -m py_compile tools\shot_decision_lab.py
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PY_COMPILE EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [2/5] Legacy Python calculator self-test
py -3 tools\shot_decision_lab.py --self-test
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PY_SELF_TEST EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [3/5] Shared production Rust math unit tests
cargo test --manifest-path vendor\open-football\Cargo.toml -p core --features match-logs shot_decision_math
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=SHARED_RUST_UNIT_TESTS EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [4/5] Shared Rust replay: Open Football, FC_Sim and proposed candidate profiles
cargo run --manifest-path tools\shot_decision_lab_rs\Cargo.toml -- --input tools\examples\shot_decision_inputs_v2.example.jsonl --profiles all --output Log\shot_decision_profiles.csv
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=SHARED_RUST_REPLAY EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [5/5] PASS
echo [INFO] REPORT=Log\shot_decision_profiles.csv
echo [INFO] PROFILE_COUNT=3
 echo [INFO] MATCH_SIMULATION=NOT_RUN
echo [INFO] NATIVE_DLL_REBUILD=NOT_REQUIRED
exit /b 0

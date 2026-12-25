@echo off
setlocal EnableExtensions
set "STAGE=INIT"
set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
cd /d "%ROOT%" || goto :fail_root

for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=latest"
if not exist "Log" mkdir "Log"
set "LOG=%ROOT%\Log\verify_fc_sim_shot_selection_%STAMP%.txt"

echo [0%%] FC_SIM_SHOT_SELECTION_TEST
echo ROOT=%ROOT%
echo LOG=%LOG%

set "STAGE=CHECK_CARGO"
echo [15%%] CHECK_CARGO
where cargo >nul 2>&1
if errorlevel 1 goto :fail_cargo

set "STAGE=SHOT_SELECTION_CONFIG_TESTS"
echo [35%%] SHOT_SELECTION_CONFIG_TESTS
echo COMMAND=cargo test --manifest-path vendor/open-football/Cargo.toml -p core fc_sim_shot_bar_config_tests -- --nocapture
cargo test --manifest-path "vendor/open-football/Cargo.toml" -p core fc_sim_shot_bar_config_tests -- --nocapture > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail_test

echo [100%%] PASS
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
exit /b 0

:fail_root
set "RC=%ERRORLEVEL%"
set "CAUSE=PROJECT_ROOT_UNAVAILABLE"
goto :fail

:fail_cargo
set "RC=9009"
set "CAUSE=CARGO_NOT_FOUND"
goto :fail

:fail_test
set "CAUSE=FOCUSED_RUST_TEST_FAILED"

:fail
echo [FAILED] FC_SIM_SHOT_SELECTION_TEST
echo STAGE=%STAGE%
echo EXIT_CODE=%RC%
echo CAUSE=%CAUSE%
if defined LOG if exist "%LOG%" (
  echo ----- LOG TAIL -----
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 40"
  echo ----- END LOG TAIL -----
)
exit /b %RC%

@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
  echo [ERROR] Could not enter the FC_Sim repository root.
  exit /b 1
)

set "EXE=native\target\release\open_football_standalone.exe"
set "FIXTURE=fc-sim-home-advantage-2027"
set "HOME_TEAM=SUWON_BLUEWINGS"
set "AWAY_TEAM=FC_SEOUL"
set "SEED=1"
if not exist "Log" mkdir "Log"

rem Isolate skill multiplier only; keep tactics and referee channels flat.
set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT=1"
set "OF_HOME_AROUSAL="

echo [1/3] Building standalone release executable with refresh-pricing diagnostics...
cargo build --manifest-path native\Cargo.toml --features standalone --bin open_football_standalone --release
if errorlevel 1 (
  echo [ERROR] Release build failed. No experiments were run.
  exit /b 1
)
if not exist "%EXE%" (
  echo [ERROR] Expected executable not found: %EXE%
  exit /b 1
)

echo.
echo [2/3] Running FLAT seed %SEED%...
set "OF_HOME_FLAT=1"
> "Log\home_advantage_skill_refresh_diag_flat_seed01.txt" echo [FC_Sim][ExperimentRun] mode=SKILL_FLAT seed=%SEED% fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM% tactics_flat=1 referee_flat=1
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" %SEED% >> "Log\home_advantage_skill_refresh_diag_flat_seed01.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] FLAT seed failed. Inspect Log\home_advantage_skill_refresh_diag_flat_seed01.txt
  exit /b 1
)

echo.
echo [3/3] Running ON seed %SEED%...
set "OF_HOME_FLAT="
> "Log\home_advantage_skill_refresh_diag_on_seed01.txt" echo [FC_Sim][ExperimentRun] mode=SKILL_ON seed=%SEED% fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM% tactics_flat=1 referee_flat=1
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" %SEED% >> "Log\home_advantage_skill_refresh_diag_on_seed01.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] ON seed failed. Inspect Log\home_advantage_skill_refresh_diag_on_seed01.txt
  exit /b 1
)

echo.
echo [SUCCESS] Refresh pricing diagnostic smoke test completed.
echo Check HomeAdvantageSkillRefreshPriced in both new logs.
echo Existing isolated seed01-10 logs were not overwritten.
exit /b 0

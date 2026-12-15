@echo off
setlocal EnableExtensions

rem Run paired FLAT/ON home-advantage diagnostics for seeds 4 and 5.
rem Execute from any working directory; outputs are written to FC_Sim\Log.
cd /d "%~dp0.."
if errorlevel 1 (
  echo [ERROR] Could not enter the FC_Sim repository root.
  exit /b 1
)

set "EXE=native\target\release\open_football_standalone.exe"
set "FIXTURE=fc-sim-home-advantage-2027"
set "HOME_TEAM=SUWON_BLUEWINGS"
set "AWAY_TEAM=FC_SEOUL"
set "LOG_DIR=Log"
set "RUN_FAILED=0"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"

echo [1/5] Building standalone release executable...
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
echo [2/5] Seed 4 - FLAT
set "OF_HOME_FLAT=1"
> "%LOG_DIR%\home_advantage_skill_flat_seed04.txt" echo [FC_Sim][ExperimentRun] mode=FLAT seed=4 fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM%
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" 4 >> "%LOG_DIR%\home_advantage_skill_flat_seed04.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] Seed 4 FLAT process failed. Check its log.
  set "RUN_FAILED=1"
)

echo.
echo [3/5] Seed 4 - ON
set "OF_HOME_FLAT="
> "%LOG_DIR%\home_advantage_skill_on_seed04.txt" echo [FC_Sim][ExperimentRun] mode=ON seed=4 fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM%
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" 4 >> "%LOG_DIR%\home_advantage_skill_on_seed04.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] Seed 4 ON process failed. Check its log.
  set "RUN_FAILED=1"
)

echo.
echo [4/5] Seed 5 - FLAT
set "OF_HOME_FLAT=1"
> "%LOG_DIR%\home_advantage_skill_flat_seed05.txt" echo [FC_Sim][ExperimentRun] mode=FLAT seed=5 fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM%
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" 5 >> "%LOG_DIR%\home_advantage_skill_flat_seed05.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] Seed 5 FLAT process failed. Check its log.
  set "RUN_FAILED=1"
)

echo.
echo [5/5] Seed 5 - ON
set "OF_HOME_FLAT="
> "%LOG_DIR%\home_advantage_skill_on_seed05.txt" echo [FC_Sim][ExperimentRun] mode=ON seed=5 fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM%
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" 5 >> "%LOG_DIR%\home_advantage_skill_on_seed05.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] Seed 5 ON process failed. Check its log.
  set "RUN_FAILED=1"
)

set "OF_HOME_FLAT="
echo.
echo Results:
echo   Log\home_advantage_skill_flat_seed04.txt
echo   Log\home_advantage_skill_on_seed04.txt
echo   Log\home_advantage_skill_flat_seed05.txt
echo   Log\home_advantage_skill_on_seed05.txt
echo.
if "%RUN_FAILED%"=="1" (
  echo [FAILED] One or more runs failed. Inspect the corresponding logs before uploading.
  exit /b 1
)
echo All four runs completed. Upload the four logs to GitHub.
echo Compare only matching seed pairs (FLAT vs ON). Different seeds are independent samples.
exit /b 0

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
if not exist "Log" mkdir "Log"

rem Isolate the player-skill crowd multiplier:
rem Tactical and referee home-advantage channels remain flat in BOTH modes.
set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT=1"
set "OF_HOME_AROUSAL="

echo [1/3] Building standalone release executable...
cargo build --manifest-path native\Cargo.toml --features standalone --bin open_football_standalone --release
if errorlevel 1 (
  echo [ERROR] Release build failed. No experiments were run.
  exit /b 1
)
if not exist "%EXE%" (
  echo [ERROR] Expected executable not found: %EXE%
  exit /b 1
)

for %%S in (1 2 3 4 5 6 7 8 9 10) do (
  call :run_pair %%S
  if errorlevel 1 goto :failed
)

set "OF_HOME_FLAT="
echo.
echo [SUCCESS] All 20 isolated skill-only runs completed.
echo Tactical and referee channels were held flat in both ON and FLAT modes.
echo Upload these files from Log:
for %%S in (01 02 03 04 05 06 07 08 09 10) do (
  echo   home_advantage_skill_isolated_on_seed%%S.txt
  echo   home_advantage_skill_isolated_flat_seed%%S.txt
)
exit /b 0

:run_pair
set "SEED=%~1"
set "PAD=0%~1"
set "PAD=%PAD:~-2%"

echo.
echo [FLAT] Seed %SEED%
set "OF_HOME_FLAT=1"
> "Log\home_advantage_skill_isolated_flat_seed%PAD%.txt" echo [FC_Sim][ExperimentRun] mode=SKILL_FLAT seed=%SEED% fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM% tactics_flat=1 referee_flat=1
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" %SEED% >> "Log\home_advantage_skill_isolated_flat_seed%PAD%.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] FLAT seed %SEED% failed.
  exit /b 1
)

echo [ON] Seed %SEED%
set "OF_HOME_FLAT="
> "Log\home_advantage_skill_isolated_on_seed%PAD%.txt" echo [FC_Sim][ExperimentRun] mode=SKILL_ON seed=%SEED% fixture=%FIXTURE% home=%HOME_TEAM% away=%AWAY_TEAM% tactics_flat=1 referee_flat=1
"%EXE%" "%HOME_TEAM%" "%AWAY_TEAM%" "%FIXTURE%" %SEED% >> "Log\home_advantage_skill_isolated_on_seed%PAD%.txt" 2>&1
if errorlevel 1 (
  echo [ERROR] ON seed %SEED% failed.
  exit /b 1
)
exit /b 0

:failed
set "OF_HOME_FLAT="
echo.
echo [FAILED] At least one seed pair failed. Inspect the corresponding logs.
exit /b 1

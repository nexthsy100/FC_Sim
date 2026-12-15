@echo off
setlocal

rem Run the same standalone fixture twice:
rem 1) Home skill crowd advantage ON
rem 2) Home skill crowd advantage FLAT
rem Tactical and referee home-advantage channels stay FLAT in both runs.

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
cd /d "%ROOT%"
if errorlevel 1 (
    echo [ERROR] Cannot enter project root: "%ROOT%"
    exit /b 1
)

if not exist "Log" mkdir "Log"

where cargo >nul 2>nul
if errorlevel 1 (
    echo [ERROR] cargo was not found. Install Rust or add cargo to PATH.
    exit /b 1
)

set "FIXTURE_ID=fc-sim-home-advantage-2027"
set "HOME_TEAM=SUWON_BLUEWINGS"
set "AWAY_TEAM=FC_SEOUL"
set "SEED=1"

set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT=1"
set "OF_HOME_AROUSAL="
set "OF_HOME_FLAT="

echo.
echo ==========================================
echo  Home Advantage Skill Diagnostic - ON
echo ==========================================
echo Log: Log\home_advantage_skill_on_seed01.txt

cargo run --release --manifest-path native\Cargo.toml --features standalone --bin open_football_standalone -- %HOME_TEAM% %AWAY_TEAM% %FIXTURE_ID% %SEED% > "Log\home_advantage_skill_on_seed01.txt" 2>&1
set "RUN_EXIT=%ERRORLEVEL%"
if not "%RUN_EXIT%"=="0" (
    echo [ERROR] ON simulation failed with exit code %RUN_EXIT%.
    echo See Log\home_advantage_skill_on_seed01.txt
    exit /b %RUN_EXIT%
)

echo.
echo ==========================================
echo  Home Advantage Skill Diagnostic - FLAT
echo ==========================================
echo Log: Log\home_advantage_skill_flat_seed01.txt

set "OF_HOME_FLAT=1"
cargo run --release --manifest-path native\Cargo.toml --features standalone --bin open_football_standalone -- %HOME_TEAM% %AWAY_TEAM% %FIXTURE_ID% %SEED% > "Log\home_advantage_skill_flat_seed01.txt" 2>&1
set "RUN_EXIT=%ERRORLEVEL%"
if not "%RUN_EXIT%"=="0" (
    echo [ERROR] FLAT simulation failed with exit code %RUN_EXIT%.
    echo See Log\home_advantage_skill_flat_seed01.txt
    exit /b %RUN_EXIT%
)

set "OF_HOME_FLAT="
set "OF_HOME_TACTICS_FLAT="
set "OF_HOME_REFEREE_FLAT="
set "OF_HOME_AROUSAL="

echo.
echo ==========================================
echo  Both simulations completed successfully.
echo ==========================================
echo ON   : Log\home_advantage_skill_on_seed01.txt
echo FLAT : Log\home_advantage_skill_flat_seed01.txt
echo.
echo Upload both log files for analysis.
exit /b 0

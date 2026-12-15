@echo off
setlocal

rem Repeat the home-skill ON vs FLAT comparison with identical fixtures
rem for seeds 2 and 3. Tactics and referee channels remain FLAT in both runs.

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

set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT=1"
set "OF_HOME_AROUSAL="
set "OF_HOME_FLAT="

call :run_pair 2
if errorlevel 1 exit /b %ERRORLEVEL%

call :run_pair 3
if errorlevel 1 exit /b %ERRORLEVEL%

set "OF_HOME_FLAT="
set "OF_HOME_TACTICS_FLAT="
set "OF_HOME_REFEREE_FLAT="
set "OF_HOME_AROUSAL="

echo.
echo ==========================================
echo  Seed 2 and 3 comparisons completed.
echo ==========================================
echo ON   : Log\home_advantage_skill_on_seed02.txt
echo FLAT : Log\home_advantage_skill_flat_seed02.txt
echo ON   : Log\home_advantage_skill_on_seed03.txt
echo FLAT : Log\home_advantage_skill_flat_seed03.txt
echo.
echo Upload all four logs for analysis.
exit /b 0

:run_pair
set "SEED=%~1"
set "SEED_PAD=0%SEED%"
set "SEED_PAD=%SEED_PAD:~-2%"

echo.
echo ==========================================
echo  Home Advantage Skill Diagnostic - ON - seed %SEED%
echo ==========================================
cargo run --release --manifest-path native\Cargo.toml --features standalone --bin open_football_standalone -- %HOME_TEAM% %AWAY_TEAM% %FIXTURE_ID% %SEED% > "Log\home_advantage_skill_on_seed%SEED_PAD%.txt" 2>&1
if errorlevel 1 (
    echo [ERROR] ON simulation failed for seed %SEED%.
    echo See Log\home_advantage_skill_on_seed%SEED_PAD%.txt
    exit /b 1
)

echo.
echo ==========================================
echo  Home Advantage Skill Diagnostic - FLAT - seed %SEED%
echo ==========================================
set "OF_HOME_FLAT=1"
cargo run --release --manifest-path native\Cargo.toml --features standalone --bin open_football_standalone -- %HOME_TEAM% %AWAY_TEAM% %FIXTURE_ID% %SEED% > "Log\home_advantage_skill_flat_seed%SEED_PAD%.txt" 2>&1
if errorlevel 1 (
    echo [ERROR] FLAT simulation failed for seed %SEED%.
    echo See Log\home_advantage_skill_flat_seed%SEED_PAD%.txt
    exit /b 1
)
set "OF_HOME_FLAT="
exit /b 0

@echo off
setlocal EnableExtensions
cd /d "%~dp0"

if not exist "..\Log" mkdir "..\Log"
set "OF_SHOT_SETTLE_MS="
set "OF_SHOT_BAR=0.80"
set "OF_HOME_FLAT="
set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT=1"

echo.
echo ============================================================
echo HOME SKILL CHANNEL ON - FIXED SEED
echo ============================================================
set "OF_HOME_AROUSAL="
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_skill_effective_on_seed01.txt" -ShotBar "0.80" -Label "skill_effective_on_seed01" -Seed "7045471627906345729" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-home-skill-effective-2027"
if errorlevel 1 exit /b 1

echo.
echo ============================================================
echo HOME SKILL CHANNEL FLAT - SAME SEED
echo ============================================================
set "OF_HOME_AROUSAL=0,0"
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_skill_effective_flat_seed01.txt" -ShotBar "0.80" -Label "skill_effective_flat_seed01" -Seed "7045471627906345729" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-home-skill-effective-2027"
if errorlevel 1 exit /b 1

echo.
echo Home skill effective diagnostic completed.
echo Logs are in Log\home_advantage_skill_effective_*.txt
exit /b 0

@echo off
setlocal EnableExtensions
cd /d "%~dp0"

if not exist "..\Log" mkdir "..\Log"
set "OF_SHOT_SETTLE_MS="
set "OF_SHOT_BAR=0.80"
set "OF_HOME_FLAT="
set "OF_HOME_AROUSAL=0,0"
set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT="

echo.
echo ============================================================
echo REFEREE CHANNEL ON - 3 FIXED SEEDS
echo ============================================================
call :run3 "referee_on"
if errorlevel 1 exit /b 1

echo.
echo ============================================================
echo REFEREE CHANNEL FLAT - SAME 3 FIXED SEEDS
echo ============================================================
set "OF_HOME_REFEREE_FLAT=1"
call :run3 "referee_flat"
if errorlevel 1 exit /b 1

echo.
echo Referee outcome diagnostic completed.
echo Logs are in Log\home_advantage_referee_outcome_*.txt
exit /b 0

:run3
set "ARM=%~1"
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_referee_outcome_%ARM%_seed01.txt" -ShotBar "0.80" -Label "%ARM% seed01" -Seed "7045471627906345729" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-referee-outcome-2027"
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_referee_outcome_%ARM%_seed02.txt" -ShotBar "0.80" -Label "%ARM% seed02" -Seed "7045471627906345730" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-referee-outcome-2027"
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_referee_outcome_%ARM%_seed03.txt" -ShotBar "0.80" -Label "%ARM% seed03" -Seed "7045471627906345731" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-referee-outcome-2027"
if errorlevel 1 exit /b 1
exit /b 0

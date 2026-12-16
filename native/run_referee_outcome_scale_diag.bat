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
echo REFEREE CHANNEL SCALE TEST - 10 PAIRED SEEDS / 20 MATCHES
echo ============================================================
echo ON arm: crowd pressure enabled
echo FLAT arm: referee crowd pressure disabled
echo Same seed is used for each ON/FLAT pair.
echo.

call :run_arm "referee_on"
if errorlevel 1 exit /b 1

set "OF_HOME_REFEREE_FLAT=1"
call :run_arm "referee_flat"
if errorlevel 1 exit /b 1

echo.
echo ============================================================
echo Referee scale test completed: 20/20 matches requested.
echo Main/stdout/stderr logs are in ..\Log\home_advantage_referee_scale_*.txt
echo Expected files: 60 (20 main + 20 stdout + 20 stderr).
echo ============================================================
exit /b 0

:run_arm
set "ARM=%~1"
if /I "%ARM%"=="referee_on" set "OF_HOME_REFEREE_FLAT="
if /I "%ARM%"=="referee_flat" set "OF_HOME_REFEREE_FLAT=1"
call :run_one "%ARM%" "01" "7045471627906345732" "1"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "02" "7045471627906345733" "2"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "03" "7045471627906345734" "3"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "04" "7045471627906345735" "4"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "05" "7045471627906345736" "5"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "06" "7045471627906345737" "6"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "07" "7045471627906345738" "7"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "08" "7045471627906345739" "8"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "09" "7045471627906345740" "9"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "10" "7045471627906345741" "10"
if errorlevel 1 exit /b 1
exit /b 0

:run_one
set "ARM=%~1"
set "SEED_LABEL=%~2"
set "SEED_VALUE=%~3"
set "INDEX=%~4"
if /I "%ARM%"=="referee_flat" set /a INDEX+=10
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_referee_scale_%ARM%_seed%SEED_LABEL%.txt" -ShotBar "0.80" -Label "%ARM% seed%SEED_LABEL%" -Seed "%SEED_VALUE%" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-referee-scale-2027" -ProgressIndex "%INDEX%" -TotalMatches "20" -ArmName "%ARM%"
if errorlevel 1 exit /b 1
exit /b 0

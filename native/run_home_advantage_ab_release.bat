@echo off
setlocal
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_shot_hold_diagnostics.ps1"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_goal_sight_diagnostics.ps1"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_shot_hold_linked_diagnostics.ps1"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_shot_hold_factor_diagnostics.ps1"
if errorlevel 1 exit /b 1

if not exist "..\Log" mkdir "..\Log"

rem Use identical teams, fixture ID, shot bar, and seeds in both arms.
rem Clear inherited home-advantage overrides so the default arm is reproducible.
set "OF_HOME_FLAT="
set "OF_HOME_AROUSAL="

echo.
echo ============================================================
echo HOME ADVANTAGE ENABLED - SHOT BAR 0.80
echo ============================================================

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_on_seed01.txt" -ShotBar "0.80" -Label "Home Advantage ON Seed 01" -Seed "7045471627906345729"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_on_seed02.txt" -ShotBar "0.80" -Label "Home Advantage ON Seed 02" -Seed "7045471627906345730"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_on_seed03.txt" -ShotBar "0.80" -Label "Home Advantage ON Seed 03" -Seed "7045471627906345731"
if errorlevel 1 exit /b 1

rem OF_HOME_FLAT is presence-based in Open Football; any value disables all
rem three home-advantage channels (skill arousal, tactical lift, referee bias).
set "OF_HOME_FLAT=1"

echo.
echo ============================================================
echo HOME ADVANTAGE FLAT - SHOT BAR 0.80
echo ============================================================

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_flat_seed01.txt" -ShotBar "0.80" -Label "Home Advantage FLAT Seed 01" -Seed "7045471627906345729"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_flat_seed02.txt" -ShotBar "0.80" -Label "Home Advantage FLAT Seed 02" -Seed "7045471627906345730"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_flat_seed03.txt" -ShotBar "0.80" -Label "Home Advantage FLAT Seed 03" -Seed "7045471627906345731"
if errorlevel 1 exit /b 1

echo.
echo Home advantage A/B validation runs completed.
echo Logs:
echo   Log\home_advantage_on_seed01.txt
echo   Log\home_advantage_on_seed02.txt
echo   Log\home_advantage_on_seed03.txt
echo   Log\home_advantage_flat_seed01.txt
echo   Log\home_advantage_flat_seed02.txt
echo   Log\home_advantage_flat_seed03.txt

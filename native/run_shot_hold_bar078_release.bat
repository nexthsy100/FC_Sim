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

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar078_seed01.txt" -ShotBar "0.78" -Label "Shot Bar 0.78 Controlled Validation Seed 01" -Seed "7045471627906345729"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar078_seed02.txt" -ShotBar "0.78" -Label "Shot Bar 0.78 Controlled Validation Seed 02" -Seed "7045471627906345730"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar078_seed03.txt" -ShotBar "0.78" -Label "Shot Bar 0.78 Controlled Validation Seed 03" -Seed "7045471627906345731"
if errorlevel 1 exit /b 1

echo.
echo Shot Bar 0.78 controlled validation runs completed.
echo Logs:
echo   Log\shot_hold_bar078_seed01.txt
echo   Log\shot_hold_bar078_seed02.txt
echo   Log\shot_hold_bar078_seed03.txt

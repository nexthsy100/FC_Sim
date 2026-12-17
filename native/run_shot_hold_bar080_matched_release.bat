@echo off
setlocal
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -File "assert_home_advantage_diag_clean.ps1"
if errorlevel 1 exit /b 1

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

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar080_matched_seed01.txt" -ShotBar "0.80" -Label "Shot Bar 0.80 Matched Validation Seed 01" -Seed "7045471627906345729" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar080_matched_seed02.txt" -ShotBar "0.80" -Label "Shot Bar 0.80 Matched Validation Seed 02" -Seed "7045471627906345730" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar080_matched_seed03.txt" -ShotBar "0.80" -Label "Shot Bar 0.80 Matched Validation Seed 03" -Seed "7045471627906345731" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

echo.
echo Matched Shot Bar 0.80 validation runs completed.
echo Home-advantage diagnostic patch was skipped.
echo Logs:
echo   Log\shot_hold_bar080_matched_seed01.txt
echo   Log\shot_hold_bar080_matched_seed02.txt
echo   Log\shot_hold_bar080_matched_seed03.txt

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

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_components_seed01.txt" -ShotBar "default" -Label "Shot Hold Poise/Geometry Component Diagnostic Seed 01" -Seed "7045471627906345729" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_components_seed02.txt" -ShotBar "default" -Label "Shot Hold Poise/Geometry Component Diagnostic Seed 02" -Seed "7045471627906345730" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_components_seed03.txt" -ShotBar "default" -Label "Shot Hold Poise/Geometry Component Diagnostic Seed 03" -Seed "7045471627906345731" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

echo.
echo Hold diagnostic runs completed.
echo Logs:
echo   Log\shot_hold_components_seed01.txt
echo   Log\shot_hold_components_seed02.txt
echo   Log\shot_hold_components_seed03.txt

echo.
echo Validating and aggregating all three diagnostic runs...
powershell -NoProfile -ExecutionPolicy Bypass -File "validate_shot_hold_components.ps1"
if errorlevel 1 exit /b 1

 echo.
 echo Running read-only per-component counterfactual analysis...
powershell -NoProfile -ExecutionPolicy Bypass -File "analyze_shot_hold_component_counterfactual.ps1"
if errorlevel 1 exit /b 1

echo.
echo Running read-only Poise decomposition analysis...
powershell -NoProfile -ExecutionPolicy Bypass -File "analyze_shot_hold_poise_decomposition.ps1"
if errorlevel 1 exit /b 1

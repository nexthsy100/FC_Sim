@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

echo ============================================================
echo FC_Sim ShotBar 0.82 vs 0.80 SOURCE-MATCHED experiment
echo Same diagnostic patches, fixtures, seeds, build mode and runner.
echo Only OF_SHOT_BAR differs: 0.82 vs 0.80.
echo No gameplay decision source is intentionally changed by this runner.
echo ============================================================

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

rem Seed 01: baseline first, then treatment. Both use identical source snapshot.
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar082_source_matched_seed01.txt" -ShotBar "0.82" -Label "Shot Bar 0.82 Source-Matched Seed 01" -Seed "7045471627906345729" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar080_source_matched_seed01.txt" -ShotBar "0.80" -Label "Shot Bar 0.80 Source-Matched Seed 01" -Seed "7045471627906345729" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

rem Seed 02
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar082_source_matched_seed02.txt" -ShotBar "0.82" -Label "Shot Bar 0.82 Source-Matched Seed 02" -Seed "7045471627906345730" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar080_source_matched_seed02.txt" -ShotBar "0.80" -Label "Shot Bar 0.80 Source-Matched Seed 02" -Seed "7045471627906345730" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

rem Seed 03
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar082_source_matched_seed03.txt" -ShotBar "0.82" -Label "Shot Bar 0.82 Source-Matched Seed 03" -Seed "7045471627906345731" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_hold_bar080_source_matched_seed03.txt" -ShotBar "0.80" -Label "Shot Bar 0.80 Source-Matched Seed 03" -Seed "7045471627906345731" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1

echo.
echo [PASS] All six source-matched runs completed.
echo Compare the PRE-BUILD SOURCE FINGERPRINT blocks in all six logs.
echo Logs:
echo   Log\shot_hold_bar082_source_matched_seed01.txt
echo   Log\shot_hold_bar080_source_matched_seed01.txt
echo   Log\shot_hold_bar082_source_matched_seed02.txt
echo   Log\shot_hold_bar080_source_matched_seed02.txt
echo   Log\shot_hold_bar082_source_matched_seed03.txt
echo   Log\shot_hold_bar080_source_matched_seed03.txt
endlocal

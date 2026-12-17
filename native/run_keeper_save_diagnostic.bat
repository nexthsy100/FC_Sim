@echo off
setlocal EnableExtensions
cd /d "%~dp0"

if not exist "..\Log" mkdir "..\Log"

rem One-match diagnostic only. No gameplay parameters are changed except the
rem same baseline shot bar used by the previous 10-match run.
set "OF_HOME_FLAT="
set "OF_HOME_AROUSAL="
set "OF_HOME_TACTICS_FLAT="
set "OF_HOME_REFEREE_FLAT="

echo [KeeperSaveDiag] Suwon Bluewings vs FC Seoul
echo [KeeperSaveDiag] This run records goalkeeper save-path counters.
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\keeper_save_diagnostic.txt" -ShotBar "0.80" -Label "keeper save-path diagnostic 1/1" -Seed "7045471627906345729" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-kleague-2027-keeper-save-diag" -ProgressIndex "1" -TotalMatches "1" -ArmName "keeper-save-diagnostic"
if errorlevel 1 goto :failed

echo.
echo [SUCCESS] Keeper save diagnostic completed.
echo Log: ..\Log\keeper_save_diagnostic.txt
exit /b 0

:failed
echo.
echo [ERROR] Keeper save diagnostic failed. Check the log and stderr files.
exit /b 1

@echo off
setlocal
cd /d "%~dp0"

if not exist "..\Log" mkdir "..\Log"

echo ============================================================
echo FC_Sim Shot Bar sensitivity experiment
echo Same 3 seeds at 0.80 / 0.82 / 0.84
echo Gameplay decision code is unchanged.
echo ============================================================

call :run 0.80 01 7045471627906345729
if errorlevel 1 exit /b 1
call :run 0.80 02 7045471627906345730
if errorlevel 1 exit /b 1
call :run 0.80 03 7045471627906345731
if errorlevel 1 exit /b 1

call :run 0.82 01 7045471627906345729
if errorlevel 1 exit /b 1
call :run 0.82 02 7045471627906345730
if errorlevel 1 exit /b 1
call :run 0.82 03 7045471627906345731
if errorlevel 1 exit /b 1

call :run 0.84 01 7045471627906345729
if errorlevel 1 exit /b 1
call :run 0.84 02 7045471627906345730
if errorlevel 1 exit /b 1
call :run 0.84 03 7045471627906345731
if errorlevel 1 exit /b 1

echo.
echo All nine sensitivity runs completed.
powershell -NoProfile -ExecutionPolicy Bypass -File "validate_shot_bar_sensitivity.ps1"
if errorlevel 1 exit /b 1
exit /b 0

:run
set "BAR=%~1"
set "SEEDNO=%~2"
set "SEED=%~3"
echo.
echo [RUN] OF_SHOT_BAR=%BAR% seed=%SEEDNO%
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_bar_%BAR%_seed%SEEDNO%.txt" -ShotBar "%BAR%" -Label "Shot Bar sensitivity %BAR% Seed %SEEDNO%" -Seed "%SEED%" -SkipHomeAdvantageDiagPatch
if errorlevel 1 exit /b 1
exit /b 0

@echo off
setlocal
cd /d "%~dp0"

if not exist "..\Log" mkdir "..\Log"

echo ============================================================
echo FC_Sim Shot Urge Factor Diagnostics
echo Shot Bar fixed at 0.82; same three matched seeds.
echo Diagnostic-only source change; shot decision formula unchanged.
echo ============================================================

call :run 01 7045471627906345729
if errorlevel 1 exit /b 1
call :run 02 7045471627906345730
if errorlevel 1 exit /b 1
call :run 03 7045471627906345731
if errorlevel 1 exit /b 1

echo.
echo All three urge-factor diagnostic matches completed.
exit /b 0

:run
echo.
echo [RUN] Shot Bar 0.82 seed %~1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_urge_factors_seed%~1.txt" -ShotBar "0.82" -Label "Shot urge factor diagnostics Seed %~1" -Seed "%~2"
if errorlevel 1 exit /b 1
exit /b 0

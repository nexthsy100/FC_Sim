@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim 2027 K1 K2 Schedule Generation

for %%I in ("%~dp0.") do set "PROJECT=%%~fI"
set "GODOT="
if exist "D:\godot\Godot_v472.exe" set "GODOT=D:\godot\Godot_v472.exe"
if not defined GODOT if exist "D:\Godot_v472.exe" set "GODOT=D:\Godot_v472.exe"
set "LOG=%PROJECT%\Log\generate_2027_schedule_latest.txt"
set "STAGE=initialization"
set "FAIL_CODE=1"

echo ================================================
echo   FC_Sim 2027 K1 / K2 Schedule Generation
echo ================================================
echo [0%%] Starting schedule generation...

set "STAGE=project_directory"
cd /d "%PROJECT%"
if errorlevel 1 goto :fail

set "STAGE=create_log_directory"
if not exist "Log" mkdir "Log"
if errorlevel 1 goto :fail
type nul > "%LOG%"

set "STAGE=check_godot_executable"
if not defined GODOT goto :fail
if not exist "%GODOT%" goto :fail
echo [10%%] Godot 4.7.2 found: %GODOT%

echo [20%%] Generating 39-round K1 and K2 calendars...
set "STAGE=godot_schedule_generation"
"%GODOT%" --headless --path "%PROJECT%" "res://tools/import_2027_provisional_schedule.tscn" --verbose > "%LOG%" 2>&1
set "FAIL_CODE=%ERRORLEVEL%"
if not "%FAIL_CODE%"=="0" goto :fail

set "FAIL_CODE=1"
echo [80%%] Checking import markers...
set "STAGE=marker_K1_PROVISIONAL_SCHEDULE_IMPORTED"
findstr /L /C:"K1_PROVISIONAL_SCHEDULE_IMPORTED" "%LOG%" >nul
if errorlevel 1 goto :fail

set "STAGE=marker_K2_PROVISIONAL_SCHEDULE_IMPORTED"
findstr /L /C:"K2_PROVISIONAL_SCHEDULE_IMPORTED" "%LOG%" >nul
if errorlevel 1 goto :fail

set "STAGE=marker_SCHEDULE_2027_IMPORT_OK"
findstr /L /C:"SCHEDULE_2027_IMPORT_OK total=546" "%LOG%" >nul
if errorlevel 1 goto :fail

echo [100%%] PASS: 2027 K1/K2 546 provisional fixtures saved.
echo NOTE: Dates are provisional planning dates, not official fixtures.
echo Log: %LOG%
echo ================================================
exit /b 0

:fail
echo.
echo ================================================
echo          SCHEDULE GENERATION FAILED
echo ================================================
echo [ERROR] STAGE=%STAGE%
echo [ERROR] EXIT_CODE=%FAIL_CODE%
echo [ERROR] Cause: Check the stage and log tail below.
echo [ERROR] Log: %LOG%
if exist "%LOG%" (
    echo -----------------------------------------------
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
    echo -----------------------------------------------
) else (
    echo [ERROR] Log file was not created.
)
echo.
echo Schedule generation failed. Check the error above.
pause
exit /b %FAIL_CODE%

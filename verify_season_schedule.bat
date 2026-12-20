@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Season Schedule Import Verification
set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\season_schedule_verification.txt"
cd /d "%PROJECT%" || (echo [ERROR] STAGE=project_directory EXIT_CODE=1 & exit /b 1)
if not exist "Log" mkdir "Log"
echo [0%%] Season schedule import verification starting...
if not exist "%GODOT%" (echo [ERROR] STAGE=check_godot EXIT_CODE=1 & exit /b 1)
echo [25%%] Validating normalized schedule document import and fixture registry...
"%GODOT%" --headless --path "%PROJECT%" "res://tools/verify_season_schedule.tscn" --verbose > "%LOG%" 2>&1
set "GODOT_EXIT=%ERRORLEVEL%"
if not "%GODOT_EXIT%"=="0" (
 echo.
 echo [ERROR] STAGE=Godot schedule import verification EXIT_CODE=%GODOT_EXIT%
 echo [ERROR] Recent log:
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
 exit /b 1
)
echo [80%%] Checking verification markers...
findstr /L /C:"SCHEDULE_DOCUMENT_IMPORT_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"SEASON_SCHEDULE_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"SCHEDULE_VALIDATION_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"LEAGUE_ASSIGNMENT_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
echo [100%%] PASS: schedule import, league assignment and calendar validation verified.
echo Log: %LOG%
exit /b 0
:missing
echo.
echo [ERROR] STAGE=schedule_marker_check EXIT_CODE=1
echo [ERROR] Required marker missing. Recent log:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 1

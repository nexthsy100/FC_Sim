@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim K1 Provisional Calendar Verification
set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\k1_schedule_calendar_verification.txt"
cd /d "%PROJECT%" || (echo [ERROR] STAGE=project_directory EXIT_CODE=1 & exit /b 1)
if not exist "Log" mkdir "Log"
echo [0%%] K1 provisional calendar verification starting...
if not exist "%GODOT%" (echo [ERROR] STAGE=check_godot EXIT_CODE=1 & exit /b 1)
echo [20%%] Loading K1 teams and generating provisional dates...
"%GODOT%" --headless --path "%PROJECT%" "res://tools/verify_k1_schedule_calendar.tscn" --verbose > "%LOG%" 2>&1
set "GODOT_EXIT=%ERRORLEVEL%"
if not "%GODOT_EXIT%"=="0" (
 echo.
 echo [ERROR] STAGE=Godot K1 calendar verification EXIT_CODE=%GODOT_EXIT%
 echo [ERROR] Recent log:
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
 exit /b 1
)
echo [80%%] Checking calendar verification markers...
findstr /L /C:"K1_PROVISIONAL_CALENDAR_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"K1_WEEKEND_DISTRIBUTION_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"K1_PLANNED_BREAKS_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"K1_CALENDAR_INTEGRITY_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
echo [100%%] PASS: K1 provisional 2027 calendar verified.
echo Log: %LOG%
exit /b 0
:missing
echo.
echo [ERROR] STAGE=K1_calendar_marker_check EXIT_CODE=1
echo [ERROR] Required marker missing. Recent log:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 1

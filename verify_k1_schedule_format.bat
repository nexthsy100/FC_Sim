@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim K1 Triple Round-Robin Verification
set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\k1_schedule_format_verification.txt"
cd /d "%PROJECT%" || (echo [ERROR] STAGE=project_directory EXIT_CODE=1 & exit /b 1)
if not exist "Log" mkdir "Log"
echo [0%%] K1 39-round schedule format verification starting...
if not exist "%GODOT%" (echo [ERROR] STAGE=check_godot EXIT_CODE=1 & exit /b 1)
echo [20%%] Loading K League database and schedule registry...
"%GODOT%" --headless --path "%PROJECT%" "res://tools/verify_k1_schedule_format.tscn" --verbose > "%LOG%" 2>&1
set "GODOT_EXIT=%ERRORLEVEL%"
if not "%GODOT_EXIT%"=="0" (
 echo.
 echo [ERROR] STAGE=Godot K1 schedule verification EXIT_CODE=%GODOT_EXIT%
 echo [ERROR] Recent log:
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
 exit /b 1
)
echo [80%%] Checking K1 schedule verification markers...
findstr /L /C:"K1_TRIPLE_ROUND_ROBIN_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"K1_HOME_AWAY_BALANCE_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"K1_ROUND_INTEGRITY_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
echo [100%%] PASS: K1 39-round triple round-robin pairings verified.
echo Log: %LOG%
exit /b 0
:missing
echo.
echo [ERROR] STAGE=K1_schedule_marker_check EXIT_CODE=1
echo [ERROR] Required marker missing. Recent log:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 1

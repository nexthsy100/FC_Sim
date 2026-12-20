@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim League Standings Verification

set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\league_standings_verification.txt"
set "STAGE=initialization"
set "FAIL_CODE=1"

echo ========================================
echo   FC_Sim League Standings Verification
echo ========================================
echo [0%%] Verification starting...

set "STAGE=project_directory"
cd /d "%PROJECT%"
if errorlevel 1 goto :fail

set "STAGE=create_log_directory"
if not exist "Log" mkdir "Log"
if errorlevel 1 goto :fail

set "STAGE=check_godot_executable"
if not exist "%GODOT%" goto :fail

echo [20%%] Loading K League DB and checking K1/K2 standings calculations...
set "STAGE=godot_league_standings_verification"
"%GODOT%" --headless --path "%PROJECT%" "res://tools/verify_league_standings.tscn" --verbose > "%LOG%" 2>&1
set "FAIL_CODE=%ERRORLEVEL%"
if not "%FAIL_CODE%"=="0" goto :fail

echo [80%%] Checking required standings markers...
set "STAGE=reject_runtime_failure_markers"
findstr /L /C:"VERIFICATION_FAILED:" /C:"ERROR:" "%LOG%" >nul
if not errorlevel 1 goto :fail
set "STAGE=marker_LEAGUE_STANDINGS_CLUBS_OK"
findstr /L /C:"LEAGUE_STANDINGS_CLUBS_OK" "%LOG%" >nul
if errorlevel 1 goto :fail
set "STAGE=marker_LEAGUE_STANDINGS_POINTS_OK"
findstr /L /C:"LEAGUE_STANDINGS_POINTS_OK" "%LOG%" >nul
if errorlevel 1 goto :fail
set "STAGE=marker_LEAGUE_STANDINGS_TIEBREAK_OK"
findstr /L /C:"LEAGUE_STANDINGS_TIEBREAK_OK" "%LOG%" >nul
if errorlevel 1 goto :fail
set "STAGE=marker_LEAGUE_STANDINGS_SEASON_FILTER_OK"
findstr /L /C:"LEAGUE_STANDINGS_SEASON_FILTER_OK" "%LOG%" >nul
if errorlevel 1 goto :fail

echo [100%%] PASS: K1/K2 league standings calculation verified.
echo Log: %LOG%
echo ========================================
exit /b 0

:fail
echo.
echo ========================================
echo             VERIFICATION FAILED
echo ========================================
echo [ERROR] STAGE=%STAGE%
echo [ERROR] EXIT_CODE=%FAIL_CODE%
echo [ERROR] Failure reason: inspect the failed stage and log tail.
echo [ERROR] Log file: %LOG%
echo.
if exist "%LOG%" (
    echo [ERROR] Recent log output ^(last 60 lines^):
    echo ----------------------------------------
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
    echo ----------------------------------------
) else (
    echo [ERROR] Log file was not created or is unavailable.
)
echo.
echo 작업 실패 - 위 오류를 확인하세요.
echo 아무 키나 누르면 종료합니다.
pause >nul
exit /b %FAIL_CODE%

@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim K2 Provisional Calendar Verification

set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\k2_schedule_calendar_verification.txt"
set "STAGE=initialization"
set "FAIL_CODE=1"

echo ========================================
echo   FC_Sim K2 Provisional Calendar Check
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

echo [20%%] Generating K2 provisional dates and checking all 273 fixtures...
set "STAGE=godot_k2_calendar_verification"
"%GODOT%" --headless --path "%PROJECT%" "res://tools/verify_k2_schedule_calendar.tscn" --verbose > "%LOG%" 2>&1
set "FAIL_CODE=%ERRORLEVEL%"
if not "%FAIL_CODE%"=="0" goto :fail

echo [80%%] Checking required K2 calendar markers...
set "STAGE=marker_K2_PROVISIONAL_CALENDAR_OK"
findstr /L /C:"K2_PROVISIONAL_CALENDAR_OK" "%LOG%" >nul
if errorlevel 1 goto :fail

set "STAGE=marker_K2_WEEKEND_DISTRIBUTION_OK"
findstr /L /C:"K2_WEEKEND_DISTRIBUTION_OK" "%LOG%" >nul
if errorlevel 1 goto :fail

set "STAGE=marker_K2_PLANNED_BREAKS_OK"
findstr /L /C:"K2_PLANNED_BREAKS_OK" "%LOG%" >nul
if errorlevel 1 goto :fail

set "STAGE=marker_K2_CALENDAR_INTEGRITY_OK"
findstr /L /C:"K2_CALENDAR_INTEGRITY_OK" "%LOG%" >nul
if errorlevel 1 goto :fail

echo [100%%] PASS: K2 provisional 2027 calendar verified.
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
echo [ERROR] Failure reason: Check the stage above and the log tail below.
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

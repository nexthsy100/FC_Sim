@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Player Career Stats Verification

set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\player_career_stats_verification.txt"

cd /d "%PROJECT%" || (
  echo [ERROR] STAGE=project_directory EXIT_CODE=1
  exit /b 1
)
if not exist "Log" mkdir "Log"
echo [0%%] Player career stats verification starting...
echo [10%%] Checking Godot and verification scene...
if not exist "%GODOT%" (
  echo [ERROR] STAGE=check_godot EXIT_CODE=1 path=%GODOT%
  exit /b 1
)
if not exist "tools\verify_player_career_stats.tscn" (
  echo [ERROR] STAGE=check_test_scene EXIT_CODE=1
  exit /b 1
)
echo [30%%] Running save, reload, aggregation and duplicate-match tests...
"%GODOT%" --headless --path "%PROJECT%" "res://tools/verify_player_career_stats.tscn" --verbose > "%LOG%" 2>&1
set "GODOT_EXIT=%ERRORLEVEL%"
if not "%GODOT_EXIT%"=="0" (
  echo.
  echo [ERROR] STAGE=Godot career stats verification EXIT_CODE=%GODOT_EXIT%
  echo [ERROR] Recent log:
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
  exit /b 1
)
echo [80%%] Checking verification markers...
findstr /L /C:"CAREER_STATS_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"CAREER_STATS_PERSISTENCE_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"FIXTURE_RESULT_BRIDGE_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
echo [100%%] PASS: career stats persistence and duplicate protection verified.
echo Log: %LOG%
exit /b 0

:missing
echo.
echo [ERROR] STAGE=career_stats_marker_check EXIT_CODE=1
echo [ERROR] Required marker missing. Recent log:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 1

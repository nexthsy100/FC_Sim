@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Matchday Batch Verification
set "PROJECT=E:\01\FC_Sim"
set "GODOT=D:\Godot_v472.exe"
set "LOG=%PROJECT%\Log\fixture_match_bridge_verification.txt"
set "STAGE=INITIALIZE"
cd /d "%PROJECT%" || goto :project_failed
if not exist "Log" mkdir "Log"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] Matchday batch verification starting...
set "STAGE=CHECK_GODOT"
if not exist "%GODOT%" goto :godot_missing
set "STAGE=CHECK_NATIVE_DLL"
if not exist "bin\windows\debug\fc_sim_native.dll" if not exist "bin\windows\release\fc_sim_native.dll" goto :dll_missing
set "STAGE=CHECK_TEST_FILES"
if not exist "tools\verify_fixture_match_bridge.gd" goto :test_file_missing
if not exist "tools\verify_fixture_match_bridge.tscn" goto :scene_file_missing

echo [25%%] Required local files passed.
echo [50%%] Running headless Godot bridge and matchday API check...
"%GODOT%" --headless --path "%PROJECT%" --scene "res://tools/verify_fixture_match_bridge.tscn" --quit-after 10 --verbose > "%LOG%" 2>&1
set "RUN_EXIT=%ERRORLEVEL%"
if not "%RUN_EXIT%"=="0" (
 set "STAGE=GODOT_BRIDGE_TEST"
 set "EXIT_CODE=%RUN_EXIT%"
 goto :failed
)
set "STAGE=SUCCESS_MARKER"
findstr /I /C:"FIXTURE_MATCH_BRIDGE_OK" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 goto :failed
)
set "STAGE=SCRIPT_PARSE_CHECK"
findstr /I /C:"SCRIPT ERROR:" /C:"Parse Error:" /C:"Failed to load script" "%LOG%" >nul
if not errorlevel 1 (
 set "EXIT_CODE=1"
 goto :failed
)
echo [100%%] PASS: native fixture API and matchday batch method verified. No match was simulated.
echo Log: %LOG%
exit /b 0

:project_failed
set "STAGE=PROJECT_DIRECTORY"
set "EXIT_CODE=1"
set "CAUSE=Project directory E:\01\FC_Sim was not found."
goto :failed
:godot_missing
set "EXIT_CODE=1"
set "CAUSE=Godot 4.7.2 was not found at D:\Godot_v472.exe."
goto :failed
:dll_missing
set "EXIT_CODE=1"
set "CAUSE=Open Football native DLL is missing from bin\windows\debug and bin\windows\release."
goto :failed
:test_file_missing
set "EXIT_CODE=1"
set "CAUSE=tools\verify_fixture_match_bridge.gd is missing."
goto :failed
:scene_file_missing
set "EXIT_CODE=1"
set "CAUSE=tools\verify_fixture_match_bridge.tscn is missing."
goto :failed
:failed
if not defined CAUSE set "CAUSE=Verification failed; inspect the log tail."
echo.
echo [ERROR] STAGE=%STAGE%
echo [ERROR] EXIT_CODE=%EXIT_CODE%
echo [ERROR] CAUSE=%CAUSE%
if exist "%LOG%" (
 echo [ERROR] LOG_TAIL:
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
)
exit /b 1

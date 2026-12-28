@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
  echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
  exit /b 1
)

if not defined GODOT_EXE (
  set "GODOT_EXE=D:\godot\Godot_v472.exe"
  if not exist "!GODOT_EXE!" set "GODOT_EXE=D:\Godot_v472.exe"
)
if not exist "%GODOT_EXE%" (
  echo [FAIL] STAGE=GODOT_DISCOVERY EXIT_CODE=2 CAUSE=Godot 4.7.2 executable not found
  exit /b 2
)

for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "RUN_ID=%%i"
if "%RUN_ID%"=="" (
  echo [FAIL] STAGE=RUN_ID EXIT_CODE=3 CAUSE=Could not create unique test run ID
  exit /b 3
)

set "FC_SIM_SEASON1_RUN_ID=live_recovery_%RUN_ID%"
set "FC_SIM_SEASON1_PROJECT_ROOT=%CD%"
set "FC_SIM_SEASON1_LOG_FILE=%CD%\Log\live_recovery_verify_%RUN_ID%.txt"
set "FC_SIM_SEASON1_SCENE=res://tools/verify_fixture_match_bridge.tscn"
set "FC_SIM_SEASON1_COMPLETION_MARKER=FIXTURE_MATCH_BRIDGE_OK"
set "FC_SIM_SEASON1_TIMEOUT_SECONDS=120"
if not exist "%CD%\Log" mkdir "%CD%\Log"

echo [0%%] STAGE=COMPACT_LIVE_RECOVERY_VERIFY
echo [INFO] RUN_ID=%FC_SIM_SEASON1_RUN_ID%
echo [INFO] ENGINE=Godot 4.7.2
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
echo [INFO] TIMEOUT_SECONDS=%FC_SIM_SEASON1_TIMEOUT_SECONDS%
echo [INFO] LOG=%FC_SIM_SEASON1_LOG_FILE%

powershell -NoProfile -ExecutionPolicy Bypass -File "tools\run_season1_local.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo [FAIL] STAGE=COMPACT_LIVE_RECOVERY_VERIFY EXIT_CODE=%EXIT_CODE% CAUSE=Compact recovery verification failed
  echo [INFO] LOG_TAIL:
  if exist "%FC_SIM_SEASON1_LOG_FILE%" powershell -NoProfile -Command "Get-Content -LiteralPath '%FC_SIM_SEASON1_LOG_FILE%' -Tail 80"
  exit /b %EXIT_CODE%
)

echo [100%%] PASS: compact live recovery source and fixture bridge verified
echo [INFO] LOG=%FC_SIM_SEASON1_LOG_FILE%
exit /b 0

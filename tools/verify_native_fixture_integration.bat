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
  echo [FAIL] STAGE=GODOT_DISCOVERY EXIT_CODE=2 CAUSE=Godot executable not found
  exit /b 2
)

for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "RUN_ID=%%i"
if "%RUN_ID%"=="" (
  echo [FAIL] STAGE=RUN_ID EXIT_CODE=3 CAUSE=Could not create unique test run ID
  exit /b 3
)

if not exist "%CD%\dll\fc_sim_native.dll" (
  echo [FAIL] STAGE=NATIVE_DLL_PREFLIGHT EXIT_CODE=4 CAUSE=Release DLL missing; no automatic rebuild will be started
  exit /b 4
)
if not exist "%CD%\dll\fc_sim_native.gdextension" (
  echo [FAIL] STAGE=GDEXTENSION_PREFLIGHT EXIT_CODE=5 CAUSE=GDExtension descriptor missing
  exit /b 5
)

set "FC_SIM_SEASON1_RUN_ID=native_fixture_%RUN_ID%"
set "FC_SIM_SEASON1_PROJECT_ROOT=%CD%"
set "FC_SIM_SEASON1_LOG_FILE=%CD%\Log\native_fixture_integration_%RUN_ID%.txt"
set "FC_SIM_SEASON1_SCENE=res://tools/verify_native_fixture_integration.tscn"
set "FC_SIM_SEASON1_COMPLETION_MARKER=REAL_NATIVE_FIXTURE_INTEGRATION_COMPLETE"
set "FC_SIM_SEASON1_TIMEOUT_SECONDS=360"
if not exist "%CD%\Log" mkdir "%CD%\Log"

echo [0%%] STAGE=REAL_NATIVE_SINGLE_FIXTURE_INTEGRATION
echo [INFO] RUN_ID=%FC_SIM_SEASON1_RUN_ID%
echo [INFO] FIXTURE=2027:K1:R01:SUWON_BLUEWINGS:DAEJEON_HANA
echo [INFO] ENGINE=Open Football release DLL
echo [INFO] TIMEOUT_SECONDS=%FC_SIM_SEASON1_TIMEOUT_SECONDS%
echo [INFO] LOG=%FC_SIM_SEASON1_LOG_FILE%
echo [WARN] Exactly one fixture will be simulated; no season or matchday batch.

powershell -NoProfile -ExecutionPolicy Bypass -File "tools\run_season1_local.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo [FAIL] STAGE=REAL_NATIVE_FIXTURE_INTEGRATION EXIT_CODE=%EXIT_CODE% CAUSE=Actual single-fixture integration failed
  echo [INFO] LOG_TAIL:
  if exist "%FC_SIM_SEASON1_LOG_FILE%" powershell -NoProfile -Command "Get-Content -LiteralPath '%FC_SIM_SEASON1_LOG_FILE%' -Tail 80"
  exit /b %EXIT_CODE%
)

echo [100%%] PASS: real Open Football single-fixture integration verified
echo [INFO] LOG=%FC_SIM_SEASON1_LOG_FILE%
exit /b 0

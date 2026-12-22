@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
  echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=!ERRORLEVEL! CAUSE=Cannot enter repository root
  exit /b 1
)

echo [0%%] Season 1 local simulation setup

rem Respect an explicitly supplied GODOT_EXE so the project can move between PCs.
if not defined GODOT_EXE (
  set "GODOT_EXE=D:\godot\Godot_v472.exe"
  if not exist "!GODOT_EXE!" set "GODOT_EXE=D:\Godot_v472.exe"
)
if not exist "%GODOT_EXE%" (
  echo [FAIL] STAGE=GODOT_DISCOVERY EXIT_CODE=2 CAUSE=Godot executable not found
  echo [INFO] Set GODOT_EXE to the full path of Godot_v472.exe and retry.
  exit /b 2
)

for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "RUN_ID=%%i"
if "%RUN_ID%"=="" (
  echo [FAIL] STAGE=RUN_ID EXIT_CODE=3 CAUSE=Could not create unique test run ID
  exit /b 3
)

set "FC_SIM_SEASON1_RUN_ID=%RUN_ID%"
set "LOG_DIR=%CD%\Log\season1_local_%RUN_ID%"
set "LOG_FILE=%CD%\Log\season1_local_%RUN_ID%.txt"
set "FC_SIM_SEASON1_PROJECT_ROOT=%CD%"
set "FC_SIM_SEASON1_LOG_FILE=%LOG_FILE%"
if not exist "%CD%\Log" mkdir "%CD%\Log"
if errorlevel 1 (
  echo [FAIL] STAGE=LOG_DIRECTORY EXIT_CODE=!ERRORLEVEL! CAUSE=Cannot create Log directory
  exit /b 4
)

if not "%FC_SIM_SEASON1_SMOKE_FIXTURE_ID%"=="" goto :skip_native_build

echo [5%%] STAGE=RELEASE_NATIVE_BUILD
call "native\build_season1_release.bat"
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  echo [FAIL] STAGE=RELEASE_NATIVE_BUILD EXIT_CODE=!EXIT_CODE! CAUSE=Open Football release extension build failed
  exit /b !EXIT_CODE!
)
goto :native_build_ready

:skip_native_build
echo [5%%] STAGE=REUSE_EXISTING_RELEASE_DLL
if not exist "%CD%\dll\fc_sim_native.dll" (
  echo [FAIL] STAGE=REUSE_EXISTING_RELEASE_DLL EXIT_CODE=5 CAUSE=Existing Release DLL is missing; run native\build_season1_release.bat explicitly
  exit /b 5
)
if not exist "%CD%\dll\fc_sim_native.gdextension" (
  echo [FAIL] STAGE=REUSE_EXISTING_RELEASE_DLL EXIT_CODE=6 CAUSE=GDExtension descriptor is missing from dll directory
  exit /b 6
)
echo [INFO] Reusing existing DLL; no Rust/Cargo build will run.

:native_build_ready

echo [8%%] STAGE=GODOT_VERSION
"%GODOT_EXE%" --version
if errorlevel 1 (
  set "EXIT_CODE=!ERRORLEVEL!"
  echo [FAIL] STAGE=GODOT_VERSION EXIT_CODE=!EXIT_CODE! CAUSE=Godot version command failed
  exit /b !EXIT_CODE!
)

if not "%FC_SIM_SEASON1_SMOKE_FIXTURE_ID%"=="" (
  echo [10%%] STAGE=SINGLE_FIXTURE_SMOKE fixture=%FC_SIM_SEASON1_SMOKE_FIXTURE_ID%
) else (
  echo [10%%] STAGE=OPEN_FOOTBALL_SEASON_SIMULATION
)
echo [INFO] RUN_ID=%RUN_ID%
echo [INFO] LOG=%LOG_FILE%
echo [INFO] REPORT_DIR=%LOG_DIR%
echo [INFO] POWERSHELL_CAPTURE=VERSION_3
if not defined FC_SIM_SEASON1_TIMEOUT_SECONDS set "FC_SIM_SEASON1_TIMEOUT_SECONDS=360"
echo [INFO] GODOT_TIMEOUT_SECONDS=%FC_SIM_SEASON1_TIMEOUT_SECONDS%
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\run_season1_local.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo.
  echo [FAIL] STAGE=POWERSHELL_CAPTURE_RUNNER EXIT_CODE=%EXIT_CODE% CAUSE=Capture runner returned a non-zero code; inspect the specific GODOT/POWERSHELL error below.
  echo [INFO] LOG=%LOG_FILE%
  if exist "%LOG_FILE%" (
    echo [INFO] LOG_SIZE_BYTES:
    for %%F in ("%LOG_FILE%") do echo %%~zF
    echo [INFO] LOG_TAIL:
    powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG_FILE%' -Tail 80"
  ) else (
    echo [FAIL] STAGE=LOG_READ EXIT_CODE=12 CAUSE=Expected log file was not created
  )
  exit /b %EXIT_CODE%
)

if not "%FC_SIM_SEASON1_SMOKE_FIXTURE_ID%"=="" (
  echo.
  echo [100%%] SINGLE FIXTURE SMOKE PASSED
  echo [INFO] RUN_ID=%RUN_ID%
  echo [INFO] LOG=%LOG_FILE%
  exit /b 0
)

echo.
echo [100%%] SEASON 1 LOCAL SIMULATION AND AUDIT PASSED
echo [INFO] RUN_ID=%RUN_ID%
echo [INFO] SUMMARY=%LOG_DIR%\summary.json
echo [INFO] MATCHES=%LOG_DIR%\match_results.csv
echo [INFO] STANDINGS=%LOG_DIR%\league_standings.csv
echo [INFO] PLAYER_STATS=%LOG_DIR%\player_season_stats.csv
exit /b 0

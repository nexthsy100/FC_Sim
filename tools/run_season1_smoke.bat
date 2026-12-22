@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
  echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
  exit /b 1
)

rem Fixed single-fixture smoke target for Season 1 native runtime verification.
set "FC_SIM_SEASON1_SMOKE_FIXTURE_ID=2027:K1:R01:SUWON_BLUEWINGS:DAEJEON_HANA"
echo [0%%] STAGE=CONFIGURE_SINGLE_FIXTURE_SMOKE
echo [INFO] FIXTURE=%FC_SIM_SEASON1_SMOKE_FIXTURE_ID%
echo [10%%] STAGE=RUN_SEASON1_LOCAL
call "tools\run_season1_local.bat"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo [FAIL] STAGE=SEASON1_SMOKE_WRAPPER EXIT_CODE=%EXIT_CODE% CAUSE=Single-fixture smoke runner failed
  exit /b %EXIT_CODE%
)
echo [100%%] PASS: Season 1 single-fixture smoke wrapper completed
exit /b 0

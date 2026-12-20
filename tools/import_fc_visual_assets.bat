@echo off
setlocal
cd /d "%~dp0.."
set "PS1=%~dp0import_fc_visual_assets.ps1"
echo ==========================================
echo FC original visual asset import
echo ==========================================
if not exist "%PS1%" (
  echo ERROR_STAGE: CHECK_SCRIPT
  echo EXIT_CODE: 2
  echo ERROR: Missing "%PS1%"
  exit /b 2
)
powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  echo.
  echo ==========================================
  echo IMPORT FAILED
  echo ERROR_STAGE: POWERSHELL_IMPORT
  echo EXIT_CODE: %RC%
  echo LOG_TAIL:
  if exist "Log\import_fc_visual_assets_latest.txt" powershell -NoProfile -Command "Get-Content 'Log\import_fc_visual_assets_latest.txt' -Tail 25"
  echo ==========================================
  pause
  exit /b %RC%
)
echo.
echo IMPORT RESULT: PASS
echo Log: Log\import_fc_visual_assets_latest.txt
pause
exit /b 0
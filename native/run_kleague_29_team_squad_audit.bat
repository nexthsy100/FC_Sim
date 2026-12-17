@echo off
setlocal
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "native\run_kleague_29_team_squad_audit.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
    echo.
    echo 29-team squad audit FAILED. See Log\kleague_29_team_squad_audit.txt
) else (
    echo.
    echo 29-team squad audit PASSED. See Log\kleague_29_team_squad_audit.txt
)
exit /b %EXIT_CODE%

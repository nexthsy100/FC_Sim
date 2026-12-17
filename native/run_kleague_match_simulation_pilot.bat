@echo off
setlocal
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "native\run_kleague_match_simulation_pilot.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
    echo.
    echo K League match simulation pilot FAILED. See Log\kleague_match_simulation_pilot.txt
) else (
    echo.
    echo K League match simulation pilot PASSED. See Log\kleague_match_simulation_pilot.txt
)
exit /b %EXIT_CODE%

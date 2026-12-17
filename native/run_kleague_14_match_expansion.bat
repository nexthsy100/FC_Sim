@echo off
setlocal
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "native\run_kleague_14_match_expansion.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
    echo.
    echo K League 14-match expansion FAILED. See Log\kleague_14_match_expansion.txt
) else (
    echo.
    echo K League 14-match expansion PASSED. See Log\kleague_14_match_expansion.txt
)
exit /b %EXIT_CODE%

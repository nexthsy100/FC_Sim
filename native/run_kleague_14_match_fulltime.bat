@echo off
setlocal EnableExtensions
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -File "run_kleague_14_match_fulltime.ps1"
if errorlevel 1 goto :failed

echo.
echo [SUCCESS] K League 14-match full-time validation completed.
echo Log: ..\Log\kleague_14_match_fulltime.txt
exit /b 0

:failed
echo.
echo [ERROR] Full-time validation failed. Check Log\kleague_14_match_fulltime.txt
exit /b 1

@echo off
setlocal
cd /d "%~dp0.."
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "native\run_kleague_20_match_local.ps1"
exit /b %ERRORLEVEL%

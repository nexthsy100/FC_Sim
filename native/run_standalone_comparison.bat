@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

cargo run --features standalone --bin open_football_standalone -- %*
if errorlevel 1 exit /b 1

endlocal

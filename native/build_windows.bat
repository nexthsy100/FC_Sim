@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

cargo build
if errorlevel 1 exit /b 1
if not exist "..\bin\windows\debug" mkdir "..\bin\windows\debug"
copy /Y "target\debug\fc_sim_native.dll" "..\bin\windows\debug\fc_sim_native.dll"
if errorlevel 1 exit /b 1
echo Native extension built. Open FC_Sim in Godot 4.7.1.

@echo off
setlocal EnableExtensions
for %%I in ("%~dp0..") do set "PROJECT=%%~fI"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "LOG_DIR=%PROJECT%\Log"
set "LOG=%LOG_DIR%\fc_3d_training_import_verify_fresh.txt"
set "STAGE=INITIALIZE"
set "CAUSE=Not started"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
if exist "%LOG%" del /q "%LOG%" >nul 2>&1

echo [0%%] FC original 3D training import verification
echo [INFO] PROJECT=%PROJECT%
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match simulation.
if not exist "%GODOT_EXE%" (
  set "STAGE=GODOT_NOT_FOUND"
  set "CAUSE=Godot 4.7.2 executable was not found."
  set "RC=2"
  goto :fail
)

set "STAGE=GODOT_IMPORT"
set "CAUSE=Godot project resource import failed."
echo [20%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --editor --path "%PROJECT%" --quit > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail

set "STAGE=TRAINING_SCENE_LOAD"
set "CAUSE=One or more original 3D training scenes or dependencies failed to load."
echo [65%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --path "%PROJECT%" --script "res://tools/verify_fc_3d_training_import.gd" >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail

echo [100%%] FC_3D_TRAINING_IMPORT_VERIFY_OK
echo LOG=%LOG%
exit /b 0

:fail
echo.
echo ========================================
echo FAILED STAGE: %STAGE%
echo EXIT_CODE: %RC%
echo CAUSE: %CAUSE%
echo LOG: %LOG%
echo ----- LOG TAIL (last 40 lines) -----
if exist "%LOG%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 40"
echo ========================================
exit /b %RC%

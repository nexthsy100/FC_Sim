@echo off
setlocal EnableExtensions
for %%I in ("%~dp0..") do set "PROJECT=%%~fI"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "LOG_DIR=%PROJECT%\Log"
set "LOG=%LOG_DIR%\fc_training_weekly_ui_verify_fresh.txt"
set "STAGE=INITIALIZE"
set "CAUSE=Not started"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
if exist "%LOG%" del /q "%LOG%" >nul 2>&1

echo [0%%] FC weekly training UI verification
echo [INFO] PROJECT=%PROJECT%
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] No match simulation. Test uses isolated weekly calculations and read-only menu runtime smoke; no training session or match simulation.
if not exist "%GODOT_EXE%" (
  set "STAGE=GODOT_NOT_FOUND"
  set "CAUSE=Godot 4.7.2 executable was not found."
  set "RC=2"
  goto :fail
)

set "STAGE=GODOT_IMPORT"
set "CAUSE=Godot resource or script import failed."
echo [15%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --editor --path "%PROJECT%" --quit > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail

set "STAGE=TRAINING_WEEKLY_REWARD_INTEGRATION"
set "CAUSE=Weekly Monday reset or training reward integration failed."
echo [40%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --path "%PROJECT%" --script "res://tools/verify_fc_training_reward_integration.gd" >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail

set "STAGE=TRAINING_WEEKLY_UI_CONTRACT"
set "CAUSE=Weekly training menu display contract failed."
echo [70%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --path "%PROJECT%" --script "res://tools/verify_fc_training_weekly_ui.gd" >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail

set "STAGE=TRAINING_GOAL_LINE_REGRESSION"
set "CAUSE=FC goal/no-goal boundary regression tests failed."
echo [82%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --path "%PROJECT%" --script "res://tools/training_goal_line_test.gd" >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail

set "STAGE=TRAINING_MENU_RUNTIME_SMOKE"
set "CAUSE=Training menu scene failed to initialize or one of its seven training resources could not load."
echo [85%%] STAGE=%STAGE%
"%GODOT_EXE%" --headless --path "%PROJECT%" --script "res://tools/verify_fc_training_menu_runtime.gd" >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail

findstr /i /c:"SCRIPT ERROR:" /c:"Parse Error:" /c:"Failed to load script" /c:"Invalid call." /c:"Node not found:" "%LOG%" >nul
if not errorlevel 1 (
  set "STAGE=RUNTIME_ERROR_SCAN"
  set "CAUSE=Godot reported a script/runtime dependency error."
  set "RC=1"
  goto :fail
)

echo [100%%] FC_TRAINING_WEEKLY_UI_VERIFY_OK
echo LOG=%LOG%
exit /b 0

:fail
echo.
echo ========================================
echo FAILED STAGE: %STAGE%
echo EXIT_CODE: %RC%
echo CAUSE: %CAUSE%
echo LOG: %LOG%
echo ----- LOG TAIL (last 60 lines) -----
if exist "%LOG%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
echo ========================================
exit /b %RC%

@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "STAGE=INIT"
set "EXIT_CODE=0"
set "LOG_DIR=%~dp0Log"
set "LOG_FILE=%LOG_DIR%\game_start_runtime_check.txt"
set "GODOT=D:\godot\Godot471.exe"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
echo [0%%] FC_Sim game-start runtime check
if not exist "%GODOT%" (
  set "STAGE=GODOT_NOT_FOUND"
  set "EXIT_CODE=2"
  goto :fail
)

echo [15%%] Checking configured main scene
set "STAGE=MAIN_SCENE_CHECK"
findstr /c:"run/main_scene=\"res://scenes/game_start.tscn\"" project.godot >nul
if errorlevel 1 (
  set "EXIT_CODE=3"
  goto :fail
)

echo [30%%] Launching FC_Sim main scene
echo Close the game window after checking the start screen.
set "STAGE=GAME_START_RUNTIME"
"%GODOT%" --path "%~dp0." --verbose > "%LOG_FILE%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" goto :fail

echo [85%%] Checking runtime ready marker and script errors
set "STAGE=RUNTIME_MARKER_CHECK"
findstr /c:"[CareerUI] GAME_START_READY" "%LOG_FILE%" >nul
if errorlevel 1 (
  set "EXIT_CODE=4"
  goto :fail
)
findstr /i /c:"SCRIPT ERROR" /c:"Parse Error" /c:"Invalid call" /c:"Attempt to call" "%LOG_FILE%" >nul
if not errorlevel 1 (
  set "EXIT_CODE=5"
  goto :fail
)

echo [100%%] PASS - game-start scene launched and GAME_START_READY was recorded
echo Visual layout still requires screenshot review.
echo Log: "%LOG_FILE%"
pause
exit /b 0

:fail
echo.
echo ==================================================
echo FC_SIM GAME START RUNTIME CHECK FAILED
echo STAGE: %STAGE%
echo EXIT_CODE: %EXIT_CODE%
echo CAUSE: Game startup, main-scene configuration, or runtime marker check failed.
echo LOG: "%LOG_FILE%"
echo ---------------- LOG TAIL ----------------
if exist "%LOG_FILE%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG_FILE%' -Tail 80"
echo ==================================================
pause
exit /b %EXIT_CODE%

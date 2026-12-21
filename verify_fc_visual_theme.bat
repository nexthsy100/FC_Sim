@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "STAGE=INIT"
set "EXIT_CODE=0"
set "LOG_DIR=%~dp0Log"
set "LOG_FILE=%LOG_DIR%\fc_visual_theme_verification.txt"
set "GODOT=D:\Godot_v472.exe"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
> "%LOG_FILE%" echo FC visual theme verification log - Godot 4.7.2
 echo [0%%] FC original visual theme verification starting
if not exist "%GODOT%" (
  set "STAGE=GODOT_NOT_FOUND"
  set "EXIT_CODE=2"
  goto :fail
)

echo [10%%] Godot executable found: "%GODOT%"
"%GODOT%" --version >> "%LOG_FILE%" 2>&1
if errorlevel 1 (
  set "STAGE=GODOT_VERSION_CHECK"
  set "EXIT_CODE=2"
  goto :fail
)
echo [15%%] Checking verification script
set "STAGE=SCRIPT_CHECK"
if not exist "tools\verify_fc_visual_theme.gd" (
  set "EXIT_CODE=3"
  goto :fail
)

echo [35%%] Importing project resources
set "STAGE=GODOT_IMPORT"
"%GODOT%" --headless --editor --path "%~dp0." --quit > "%LOG_FILE%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" goto :fail

echo [70%%] Loading visual resources, scripts and scenes
set "STAGE=GODOT_VISUAL_VERIFY"
"%GODOT%" --headless --path "%~dp0." --script "res://tools/verify_fc_visual_theme.gd" >> "%LOG_FILE%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" goto :fail

echo [90%%] Checking success and error markers
set "STAGE=LOG_MARKER_CHECK"
findstr /c:"FC_VISUAL_THEME_VERIFY_OK assets=16 scripts=7 scenes=6 emblems=28 player_photos=25 career_menus=9 bottom_tabs=3 schedule_calendar=true match_start_flow=true live_match_guard=true" "%LOG_FILE%" >nul
if errorlevel 1 (
  set "EXIT_CODE=4"
  goto :fail
)
findstr /i /c:"SCRIPT ERROR" /c:"Parse Error" /c:"FC_VISUAL_THEME_FAIL" "%LOG_FILE%" >nul
if not errorlevel 1 (
  set "EXIT_CODE=5"
  goto :fail
)

echo [100%%] PASS - visual assets, career menus, portrait screens, schedule calendar and live-match kickoff guard load
echo Log: "%LOG_FILE%"
exit /b 0

:fail
echo.
echo ==================================================
echo FC VISUAL THEME VERIFICATION FAILED
echo STAGE: %STAGE%
echo EXIT_CODE: %EXIT_CODE%
echo CAUSE: Check the Godot error details below.
echo LOG: "%LOG_FILE%"
echo ---------------- LOG TAIL ----------------
if exist "%LOG_FILE%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG_FILE%' -Tail 60"
echo ==================================================
pause
exit /b %EXIT_CODE%

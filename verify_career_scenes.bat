@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "STAGE=INIT"
set "EXIT_CODE=0"
set "LOG_DIR=%~dp0Log"
set "LOG_FILE=%LOG_DIR%\career_scenes_verification.txt"
set "GODOT=D:\godot\Godot471.exe"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
echo [0%%] Career screen verification starting
if not exist "%GODOT%" (
  set "STAGE=GODOT_NOT_FOUND"
  set "EXIT_CODE=2"
  goto :fail
)

echo [20%%] Checking verification script
set "STAGE=SCRIPT_CHECK"
if not exist "scripts\verification\career_scenes_smoke.gd" (
  set "EXIT_CODE=3"
  goto :fail
)

echo [40%%] Running headless scene smoke test
set "STAGE=GODOT_HEADLESS"
"%GODOT%" --headless --path "%~dp0." --script "res://scripts/verification/career_scenes_smoke.gd" > "%LOG_FILE%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" goto :fail

echo [80%%] Checking success and error markers
set "STAGE=LOG_MARKER_CHECK"
findstr /c:"CAREER_SCENES_SMOKE_OK scenes=3" "%LOG_FILE%" >nul
if errorlevel 1 (
  set "EXIT_CODE=4"
  goto :fail
)
findstr /i /c:"SCRIPT ERROR" /c:"Parse Error" /c:"CAREER_SCENES_SMOKE_FAIL" "%LOG_FILE%" >nul
if not errorlevel 1 (
  set "EXIT_CODE=5"
  goto :fail
)

echo [100%%] PASS - all three career scenes instantiated
echo Log: "%LOG_FILE%"
exit /b 0

:fail
echo.
echo ==================================================
echo CAREER SCENE VERIFICATION FAILED
echo STAGE: %STAGE%
echo EXIT_CODE: %EXIT_CODE%
echo CAUSE: Check the Godot error details below.
echo LOG: "%LOG_FILE%"
echo ---------------- LOG TAIL ----------------
if exist "%LOG_FILE%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG_FILE%' -Tail 60"
echo ==================================================
pause
exit /b %EXIT_CODE%

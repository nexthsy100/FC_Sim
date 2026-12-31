@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\fixed_back_button_verify.txt"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
echo [0%%] Fixed back button verification
if not exist "%GODOT_EXE%" (echo FAILED STAGE: GODOT_DISCOVERY&echo EXIT_CODE: 2&echo CAUSE: Godot 4.7.2 executable not found at D:\godot\Godot_v472.exe.&exit /b 2)
echo [20%%] STAGE=GODOT_HEADLESS_SCENE_VERIFY
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
"%GODOT_EXE%" --headless --path "%CD%" --script res://tools/verify_fixed_back_buttons.gd > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (echo FAILED STAGE=GODOT_HEADLESS_SCENE_VERIFY&echo EXIT_CODE=%RC%&echo CAUSE=Scene loading or fixed back button validation failed.&echo LOG=%LOG%&powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"&exit /b %RC%)
findstr /C:"FIXED_BACK_BUTTON_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 (echo FAILED STAGE=SUCCESS_MARKER_CHECK&echo EXIT_CODE=1&echo CAUSE=Success marker missing.&echo LOG=%LOG%&powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"&exit /b 1)
echo [100%%] FIXED_BACK_BUTTON_VERIFY_OK
echo LOG=%LOG%
exit /b 0

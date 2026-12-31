@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "LOG=%CD%\Log\player_body_attribute_modifiers_verify.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] FC_Sim height/weight modifier verification
echo [INFO] PROJECT=%CD%
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] DLL_REBUILD=NOT_REQUIRED
echo [INFO] GAME_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED

if not exist "%GODOT_EXE%" goto godot_missing
set "FC_SIM_BODY_MODIFIER_ONLY=1"
echo.
echo ============================================================
echo [30%%] STAGE=HEADLESS_BODY_MODIFIER_RULES
echo [INFO] Saved career profile의 160-200cm / 55-110kg modifier 방향을 검사합니다.
echo ============================================================
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_player_body_attribute_pipeline.gd" > "%LOG%" 2>&1
set "VERIFY_RC=%ERRORLEVEL%"
if not "%VERIFY_RC%"=="0" goto verify_failed
findstr /C:"BODY_MODIFIERS=PASS" "%LOG%" >nul
if errorlevel 1 goto marker_failed
findstr /C:"BODY_AB_MATRIX=PASS comparisons=4 profile_mutated=false" "%LOG%" >nul
if errorlevel 1 goto marker_failed
findstr /C:"RESULT=PASS body_modifier_only=true" "%LOG%" >nul
if errorlevel 1 goto marker_failed

echo.
echo [100%%] PASS: BODY_MEASUREMENT_MODIFIERS_VERIFIED
echo [PASS] weight affects strength/acceleration/agility/balance
echo [PASS] weight does not directly alter jumping reach
echo [PASS] height affects jumping reach and heading
echo [PASS] two-axis A/B matrix reports four endpoint comparisons without changing saved profile
echo [INFO] DLL_REBUILD=NOT_REQUIRED MATCH_SIMULATION=NOT_EXECUTED
echo LOG=%LOG%
exit /b 0

:godot_missing
echo FAILED STAGE: GODOT_DISCOVERY
echo EXIT_CODE: 2
echo CAUSE: Godot 4.7.2 executable not found: %GODOT_EXE%
exit /b 2

:verify_failed
echo FAILED STAGE: HEADLESS_BODY_MODIFIER_RULES
echo EXIT_CODE: %VERIFY_RC%
echo CAUSE: Height/weight modifier rule verification failed.
echo LOG=%LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 80"
exit /b %VERIFY_RC%

:marker_failed
echo FAILED STAGE: BODY_MODIFIER_RESULT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected body modifier PASS markers are missing.
echo LOG=%LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 80"
exit /b 1

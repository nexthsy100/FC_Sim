@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Match Balance Settings Verification

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE=Not started"
set "LOG=%ROOT%\Log\match_balance_settings_verify.txt"
set "RAW_LOG=%LOG%.raw"
set "BUILD_LOG=%ROOT%\Log\native_release_build.txt"
set "VERIFY_USER_DATA=%TEMP%\FC_Sim_MatchBalanceVerify"

cd /d "%ROOT%" || (
 set "STAGE=ENTER_PROJECT"
 set "CAUSE=Could not enter project root."
 goto :failed
)
if not exist "Log" mkdir "Log"
> "%LOG%" echo [FC_Sim] Match balance settings verification
>> "%LOG%" echo [INFO] branch-only verification; no match simulation; no match ticks
>> "%LOG%" echo [INFO] isolated user data=%VERIFY_USER_DATA%

echo [0%%] MATCH_BALANCE_SETTINGS_VERIFY
echo ROOT=%ROOT%
echo LOG=%LOG%

set "STAGE=CHECK_BRANCH"
echo [10%%] CHECK_BRANCH
for /f %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="upgrade/open-football-2.0.0" (
 set "CAUSE=Expected upgrade/open-football-2.0.0; found %CURRENT_BRANCH%."
 goto :failed
)

set "STAGE=CHECK_GODOT"
echo [15%%] CHECK_GODOT
if not exist "%GODOT_EXE%" (
 set "CAUSE=Godot 4.7.2 not found: %GODOT_EXE%"
 goto :failed
)

set "STAGE=BUILD_AND_FOCUSED_TESTS"
echo [20%%] BUILD_AND_FOCUSED_TESTS
call "tools\build_native_release.bat"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Focused core tests or native Release DLL build failed. See native_release_build.txt."
 goto :failed
)
if not exist "dll\fc_sim_native.dll" (
 set "EXIT_CODE=1"
 set "CAUSE=Release DLL missing after build."
 goto :failed
)

set "STAGE=GODOT_EDITOR_PROJECT_SCAN"
echo [80%%] GODOT_EDITOR_PROJECT_SCAN
set "PARSE_LOG=%ROOT%\Log\godot_project_script_parse.txt"
rem --check-only --script compiles a script outside the project editor context and can miss project autoload globals.
rem A headless editor startup scans the project with project.godot autoloads registered, then exits without running a match.
"%GODOT_EXE%" --headless --editor --path "%ROOT%" --quit > "%PARSE_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Godot headless editor project scan failed. See godot_project_script_parse.txt."
 goto :failed
)
findstr /I /C:"SCRIPT ERROR" /C:"Parse Error" /C:"Failed to load script" "%PARSE_LOG%" >nul
if not errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Godot project scan reported a script parse/load error. See godot_project_script_parse.txt."
 goto :failed
)

set "STAGE=PREPARE_ISOLATED_USER_DATA"
echo [85%%] PREPARE_ISOLATED_USER_DATA
if exist "%VERIFY_USER_DATA%" rmdir /s /q "%VERIFY_USER_DATA%"
mkdir "%VERIFY_USER_DATA%"
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Could not create isolated Godot user-data directory."
 goto :failed
)

set "STAGE=GODOT_SETTINGS_SCENE_SMOKE"
echo [95%%] GODOT_SETTINGS_SCENE_SMOKE
echo GODOT_EXE=%GODOT_EXE%
echo USER_DATA=%VERIFY_USER_DATA%
set "FC_SIM_SAFE_VERIFY=1"
"%GODOT_EXE%" --headless --path "%ROOT%" --user-data-dir "%VERIFY_USER_DATA%" --script "tools/verify_match_balance_settings.gd" > "%RAW_LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
set "FC_SIM_SAFE_VERIFY="
if exist "%RAW_LOG%" (
 type "%RAW_LOG%" >> "%LOG%"
 del "%RAW_LOG%" >nul 2>&1
)
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Godot settings scene, autoload, native extension or slider smoke check failed."
 goto :failed
)
findstr /C:"MATCH_BALANCE_SETTINGS_VERIFY_OK" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Verifier exited without MATCH_BALANCE_SETTINGS_VERIFY_OK."
 goto :failed
)
findstr /C:"SAFE_FIXTURE_INJECTED" /C:"SAFE_VERIFY_CONTEXT_READY" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Safe fixture injection or match-start smoke context was not confirmed."
 goto :failed
)
findstr /I /C:"SCRIPT ERROR" "%LOG%" >nul
if not errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Godot reported SCRIPT ERROR."
 goto :failed
)

echo [100%%] PASS: native build, Godot editor project scan, career settings tabs and in-match lock verified
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo ----- VERIFICATION SUMMARY -----
findstr /C:"MATCH_BALANCE_SETTINGS_VERIFY_OK" "%LOG%"
echo ----- END SUMMARY -----
echo [INFO] No match was started and no match ticks were advanced.
exit /b 0

:failed
echo.
echo [FAIL] FC_SIM_MATCH_BALANCE_SETTINGS_VERIFY
echo STAGE=%STAGE%
echo EXIT_CODE=%EXIT_CODE%
echo CAUSE=%CAUSE%
echo LOG=%LOG%
if exist "%LOG%" (
 echo ----- VERIFY LOG TAIL -----
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
 echo ----- END VERIFY LOG TAIL -----
)
if /I "%STAGE%"=="GODOT_EDITOR_PROJECT_SCAN" if exist "%PARSE_LOG%" (
 echo ----- GODOT PROJECT SCAN LOG TAIL -----
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%PARSE_LOG%' -Tail 80"
 echo ----- END GODOT PROJECT SCAN LOG TAIL -----
)
if /I "%STAGE%"=="BUILD_AND_FOCUSED_TESTS" if exist "%BUILD_LOG%" (
 echo ----- BUILD LOG TAIL -----
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%BUILD_LOG%' -Tail 60"
 echo ----- END BUILD LOG TAIL -----
)
exit /b %EXIT_CODE%

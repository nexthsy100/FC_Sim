@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Fixture Match Bridge Verification
set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\fixture_match_bridge_verification.txt"
cd /d "%PROJECT%" || (echo [ERROR] STAGE=project_directory EXIT_CODE=1 & exit /b 1)
if not exist "Log" mkdir "Log"
if exist "%LOG%" del "%LOG%"
echo [0%%] Fixture match bridge verification starting...
if not exist "%GODOT%" (echo [ERROR] STAGE=check_godot EXIT_CODE=1 & exit /b 1)
if not exist "native\Cargo.toml" (echo [ERROR] STAGE=check_native EXIT_CODE=1 & exit /b 1)
if not exist "tools\verify_fixture_match_bridge.gd" (echo [ERROR] STAGE=check_test_script EXIT_CODE=1 & exit /b 1)
if not exist "tools\verify_fixture_match_bridge.tscn" (echo [ERROR] STAGE=check_test_scene EXIT_CODE=1 & exit /b 1)

echo [15%%] Building Open Football GDExtension...
cargo build --release --manifest-path native\Cargo.toml --lib > "%LOG%" 2>&1
set "BUILD_EXIT=%ERRORLEVEL%"
if not "%BUILD_EXIT%"=="0" (
 echo.
 echo [ERROR] STAGE=native_release_build EXIT_CODE=%BUILD_EXIT%
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
 exit /b 1
)
echo [55%%] Native release build passed.
if not exist "bin\windows\release" mkdir "bin\windows\release"
copy /Y "native\target\release\fc_sim_native.dll" "bin\windows\release\fc_sim_native.dll" >> "%LOG%" 2>&1
if errorlevel 1 goto :copy_failed
if not exist "bin\windows\debug" mkdir "bin\windows\debug"
copy /Y "native\target\release\fc_sim_native.dll" "bin\windows\debug\fc_sim_native.dll" >> "%LOG%" 2>&1
if errorlevel 1 goto :copy_failed

echo [70%%] Running lightweight headless bridge test (no editor import, no match simulation)...
"%GODOT%" --headless --path "%PROJECT%" --scene "res://tools/verify_fixture_match_bridge.tscn" --quit-after 10 --verbose >> "%LOG%" 2>&1
set "GODOT_EXIT=%ERRORLEVEL%"
if not "%GODOT_EXIT%"=="0" (
 echo.
 echo [ERROR] STAGE=Godot_fixture_bridge_test EXIT_CODE=%GODOT_EXIT%
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
 exit /b 1
)
findstr /I /C:"FIXTURE_MATCH_BRIDGE_OK" "%LOG%" >nul
if errorlevel 1 (
 echo.
 echo [ERROR] STAGE=fixture_bridge_success_marker EXIT_CODE=1
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
 exit /b 1
)
findstr /I /C:"SCRIPT ERROR:" /C:"Parse Error:" /C:"Failed to load script" "%LOG%" >nul
if not errorlevel 1 (
 echo.
 echo [ERROR] STAGE=Godot_script_parse EXIT_CODE=1
 powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
 exit /b 1
)
echo [100%%] PASS: native fixture API and FixtureMatchRunner startup verified; no match was executed.
echo Log: %LOG%
exit /b 0

:copy_failed
set "COPY_EXIT=%ERRORLEVEL%"
echo.
echo [ERROR] STAGE=install_native_dll EXIT_CODE=%COPY_EXIT%
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 40"
exit /b 1

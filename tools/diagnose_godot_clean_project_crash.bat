@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
set "STAGE=INIT"
set "EXIT_CODE=1"
if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
set "LOG=%CD%\Log\godot_clean_project_%STAMP%.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"
set "TEST_DIR=%TEMP%\FC_Sim_Godot_CleanProject_%STAMP%"
set "MANIFEST=%CD%\dll\fc_sim_native.gdextension"
set "DISABLED=%CD%\dll\fc_sim_native.gdextension.diagnostic_disabled"

> "%LOG%" echo [FC_Sim] Godot clean-project crash isolation
>> "%LOG%" echo [INFO] A minimal project is created under the Windows TEMP directory.
>> "%LOG%" echo [INFO] This test does NOT load FC_Sim assets, scripts, database, GDExtension, or start a match.
echo [0%%] PRECHECK
set "STAGE=CHECK_INPUTS"
if not defined GODOT_EXE (
 set "EXIT_CODE=5"
 set "CAUSE=Godot not found. Set GODOT_EXE or install godot.exe on PATH."
 goto :fail
)
if not exist "%GODOT_EXE%" (
 set "EXIT_CODE=5"
 set "CAUSE=Godot executable not found: %GODOT_EXE%"
 goto :fail
)
if exist "%DISABLED%" (
 set "EXIT_CODE=6"
 set "CAUSE=GDExtension manifest is still renamed. Restore dll\fc_sim_native.gdextension.diagnostic_disabled to dll\fc_sim_native.gdextension before testing."
 goto :fail
)
if not exist "%MANIFEST%" (
 set "EXIT_CODE=6"
 set "CAUSE=Expected GDExtension manifest is missing: dll\fc_sim_native.gdextension"
 goto :fail
)
>> "%LOG%" echo [INFO] godot=%GODOT_EXE%
>> "%LOG%" echo [INFO] test_project=%TEST_DIR%
>> "%LOG%" echo [INFO] branch=
git branch --show-current >> "%LOG%" 2>&1
>> "%LOG%" echo [INFO] commit=
git rev-parse HEAD >> "%LOG%" 2>&1

echo [25%%] CREATING MINIMAL TEMP PROJECT
set "STAGE=CREATE_TEMP_PROJECT"
mkdir "%TEST_DIR%" >> "%LOG%" 2>&1
if errorlevel 1 (
 set "EXIT_CODE=7"
 set "CAUSE=Could not create temporary diagnostic project directory."
 goto :fail
)
(
 echo config_version=5
 echo.
 echo [application]
 echo config/name="Godot_Clean_Project_Diagnostic"
 echo run/main_scene="res://main.tscn"
 echo config/features=PackedStringArray("4.7")
 echo.
 echo [display]
 echo window/size/viewport_width=640
 echo window/size/viewport_height=360
 echo.
 echo [rendering]
 echo renderer/rendering_method="gl_compatibility"
 echo renderer/rendering_method.mobile="gl_compatibility"
) > "%TEST_DIR%\project.godot"
if errorlevel 1 (
 set "EXIT_CODE=8"
 set "CAUSE=Could not write minimal project.godot."
 goto :fail
)
(
 echo [gd_scene load_steps=2 format=3]
 echo.
 echo [sub_resource type="Environment" id="Environment"]
 echo background_mode = 1
 echo.
 echo [node name="Main" type="Node2D"]
) > "%TEST_DIR%\main.tscn"
if errorlevel 1 (
 set "EXIT_CODE=8"
 set "CAUSE=Could not write minimal main.tscn."
 goto :fail
)
>> "%LOG%" echo [INFO] MINIMAL_PROJECT_CREATED=true

echo.
echo [60%%] OPENING GODOT EDITOR WITH MINIMAL PROJECT
echo The editor should open a blank project. Wait for it to finish loading, then close it normally.
set "STAGE=GODOT_CLEAN_EDITOR"
"%GODOT_EXE%" --editor --path "%TEST_DIR%" >> "%LOG%" 2>&1
set "EDITOR_EXIT=!ERRORLEVEL!"
>> "%LOG%" echo [INFO] editor_exit_code=!EDITOR_EXIT!

if not "!EDITOR_EXIT!"=="0" (
 set "EXIT_CODE=!EDITOR_EXIT!"
 set "CAUSE=Godot crashed or exited non-zero even with a minimal project. This points away from FC_Sim project content."
 goto :fail
)
echo [100%%] CLEAN PROJECT EDITOR EXITED NORMALLY
>> "%LOG%" echo [RESULT] CLEAN_PROJECT_EDITOR_STABLE
echo RESULT: Godot Editor stayed open and exited normally with the minimal project.
echo FC_Sim project configuration, imports, scripts, or assets remain the likely area to isolate.
echo LOG=%LOG%
exit /b 0

:fail
>> "%LOG%" echo [FAIL] STAGE=!STAGE! EXIT_CODE=!EXIT_CODE! CAUSE=!CAUSE!
echo.
echo ========================================
echo FAILED STAGE: !STAGE!
echo EXIT_CODE: !EXIT_CODE!
echo CAUSE: !CAUSE!
echo LOG: %LOG%
echo ----- LOG TAIL (last 50 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
echo ========================================
exit /b !EXIT_CODE!

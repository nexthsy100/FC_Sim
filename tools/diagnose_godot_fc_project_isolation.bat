@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
set "STAGE=INIT"
set "EXIT_CODE=1"
if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
set "LOG=%CD%\Log\godot_fc_project_isolation_%STAMP%.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"
set "TEST_DIR=%TEMP%\FC_Sim_Project_Isolation_%STAMP%"

> "%LOG%" echo [FC_Sim] FC project content isolation
>> "%LOG%" echo [INFO] Creates a TEMP diagnostic project using junctions to FC_Sim content folders.
>> "%LOG%" echo [INFO] Disables all autoloads, clears the main scene, and excludes .git, .godot, dll, and Log.
>> "%LOG%" echo [INFO] Does NOT modify FC_Sim project.godot or source files. Does NOT start a match.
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
if not exist "project.godot" (
 set "EXIT_CODE=6"
 set "CAUSE=Run this script from the FC_Sim repository tools folder; project.godot was not found."
 goto :fail
)
>> "%LOG%" echo [INFO] godot=%GODOT_EXE%
>> "%LOG%" echo [INFO] source=%CD%
>> "%LOG%" echo [INFO] test_project=%TEST_DIR%
>> "%LOG%" echo [INFO] branch=
git branch --show-current >> "%LOG%" 2>&1
>> "%LOG%" echo [INFO] commit=
git rev-parse HEAD >> "%LOG%" 2>&1

echo [20%%] CREATING TEMP PROJECT
set "STAGE=CREATE_TEMP_PROJECT"
mkdir "%TEST_DIR%" >> "%LOG%" 2>&1
if errorlevel 1 (
 set "EXIT_CODE=7"
 set "CAUSE=Could not create temporary project directory."
 goto :fail
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$src=(Get-Location).Path; $dst=$env:TEMP + '\FC_Sim_Project_Isolation_%STAMP%'; $p=Get-Content -LiteralPath (Join-Path $src 'project.godot') -Raw; $p=[regex]::Replace($p,'(?ms)^\[autoload\]\r?\n.*?(?=^\[|\z)',''); $p=[regex]::Replace($p,'(?m)^run/main_scene=.*$','run/main_scene=""'); Set-Content -LiteralPath (Join-Path $dst 'project.godot') -Value $p -Encoding UTF8; Get-ChildItem -LiteralPath $src -Directory -Force | Where-Object { $_.Name -notin @('.git','.godot','dll','Log') } | ForEach-Object { New-Item -ItemType Junction -Path (Join-Path $dst $_.Name) -Target $_.FullName | Out-Null }; Get-ChildItem -LiteralPath $src -File -Force | Where-Object { $_.Name -ne 'project.godot' -and $_.Name -notlike '*.gdextension' } | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $dst $_.Name) -Force }; Write-Output 'TEMP_PROJECT_READY=true'; Write-Output ('JUNCTION_COUNT=' + (Get-ChildItem -LiteralPath $dst -Directory -Force | Measure-Object).Count)" >> "%LOG%" 2>&1
if errorlevel 1 (
 set "EXIT_CODE=8"
 set "CAUSE=PowerShell failed while creating the isolated project or junctions."
 goto :fail
)
findstr /c:"TEMP_PROJECT_READY=true" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=8"
 set "CAUSE=Temporary project setup did not report success."
 goto :fail
)

echo [60%%] OPENING GODOT WITH FC CONTENT BUT NO AUTOLOADS OR MAIN SCENE
echo Godot Editor will open a temporary project. Wait for filesystem scan/import to finish, then close normally.
set "STAGE=GODOT_FC_CONTENT_EDITOR"
"%GODOT_EXE%" --editor --path "%TEST_DIR%" >> "%LOG%" 2>&1
set "EDITOR_EXIT=!ERRORLEVEL!"
>> "%LOG%" echo [INFO] editor_exit_code=!EDITOR_EXIT!
if not "!EDITOR_EXIT!"=="0" (
 set "EXIT_CODE=!EDITOR_EXIT!"
 set "CAUSE=Godot crashed with FC_Sim content mounted but autoloads, main scene, native DLL and import cache excluded."
 goto :fail
)
echo [100%%] ISOLATION EDITOR EXITED NORMALLY
>> "%LOG%" echo [RESULT] FC_CONTENT_WITHOUT_AUTOLOADS_STABLE
echo RESULT: FC_Sim content folders are stable without project autoloads/main scene/native extension.
echo This narrows the crash to project configuration/autoload/main-scene/native-load interactions.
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

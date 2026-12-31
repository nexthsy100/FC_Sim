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
>> "%LOG%" echo [INFO] TEMP project mounts FC_Sim content folders using junctions.
>> "%LOG%" echo [INFO] Autoloads and main scene are omitted. Native DLL and import cache are excluded.
>> "%LOG%" echo [INFO] Original FC_Sim files are not modified. No match is started.
echo [0%%] PRECHECK
set "STAGE=CHECK_INPUTS"
if not defined GODOT_EXE (set "EXIT_CODE=5"&set "CAUSE=Godot not found. Set GODOT_EXE or install godot.exe on PATH."&goto :fail)
if not exist "%GODOT_EXE%" (set "EXIT_CODE=5"&set "CAUSE=Godot executable not found: %GODOT_EXE%"&goto :fail)
if not exist "project.godot" (set "EXIT_CODE=6"&set "CAUSE=project.godot not found. Run this script from the FC_Sim repository."&goto :fail)
>> "%LOG%" echo [INFO] godot=%GODOT_EXE%
>> "%LOG%" echo [INFO] source=%CD%
>> "%LOG%" echo [INFO] test_project=%TEST_DIR%
>> "%LOG%" echo [INFO] branch=
git branch --show-current >> "%LOG%" 2>&1
>> "%LOG%" echo [INFO] commit=
git rev-parse HEAD >> "%LOG%" 2>&1
echo [20%%] CREATING VALID TEMP PROJECT CONFIGURATION
set "STAGE=CREATE_TEMP_PROJECT"
mkdir "%TEST_DIR%" >> "%LOG%" 2>&1
if errorlevel 1 (set "EXIT_CODE=7"&set "CAUSE=Could not create temporary project directory."&goto :fail)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$src=(Get-Location).Path; $dst='%TEST_DIR%'; $lines=Get-Content -LiteralPath (Join-Path $src 'project.godot'); $out=[System.Collections.Generic.List[string]]::new(); $skip=$false; foreach($line in $lines){ if($line -match '^\[autoload\]\s*$'){ $skip=$true; continue }; if($skip -and $line -match '^\['){ $skip=$false }; if($skip){ continue }; if($line -match '^run/main_scene='){ continue }; $out.Add($line) }; Set-Content -LiteralPath (Join-Path $dst 'project.godot') -Value $out -Encoding UTF8; $p=Get-Content -LiteralPath (Join-Path $dst 'project.godot') -Raw; if($p -match '(?m)^\[autoload\]' -or $p -match '(?m)^run/main_scene='){ throw 'Temporary config still contains autoload or main scene' }; Get-ChildItem -LiteralPath $src -Directory -Force | Where-Object { $_.Name -notin @('.git','.godot','dll','Log') } | ForEach-Object { New-Item -ItemType Junction -Path (Join-Path $dst $_.Name) -Target $_.FullName | Out-Null }; Get-ChildItem -LiteralPath $src -File -Force | Where-Object { $_.Name -ne 'project.godot' -and $_.Name -notlike '*.gdextension' } | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $dst $_.Name) -Force }; Write-Output 'TEMP_PROJECT_READY=true'; Write-Output ('JUNCTION_COUNT=' + (Get-ChildItem -LiteralPath $dst -Directory -Force | Measure-Object).Count)" >> "%LOG%" 2>&1
if errorlevel 1 (set "EXIT_CODE=8"&set "CAUSE=PowerShell failed while creating the isolated project."&goto :fail)
findstr /c:"TEMP_PROJECT_READY=true" "%LOG%" >nul
if errorlevel 1 (set "EXIT_CODE=8"&set "CAUSE=Temporary project setup did not report success."&goto :fail)
echo [60%%] OPENING GODOT WITH FC CONTENT, NO AUTOLOADS/MAIN SCENE
echo Wait for filesystem scan and import to finish, then close the editor normally.
set "STAGE=GODOT_FC_CONTENT_EDITOR"
"%GODOT_EXE%" --editor --path "%TEST_DIR%" >> "%LOG%" 2>&1
set "EDITOR_EXIT=!ERRORLEVEL!"
>> "%LOG%" echo [INFO] editor_exit_code=!EDITOR_EXIT!
if not "!EDITOR_EXIT!"=="0" (set "EXIT_CODE=!EDITOR_EXIT!"&set "CAUSE=Godot exited non-zero while loading FC content without autoloads or main scene."&goto :fail)
findstr /i /c:"Error parsing" /c:"Couldn't load file" /c:"ERROR:" "%LOG%" >nul
if not errorlevel 1 (set "EXIT_CODE=9"&set "CAUSE=Godot exited normally but reported project/resource loading errors; this is not a passing isolation result."&goto :fail)
echo [100%%] ISOLATION EDITOR EXITED NORMALLY WITH NO PARSE/LOAD ERRORS
>> "%LOG%" echo [RESULT] FC_CONTENT_WITHOUT_AUTOLOADS_STABLE
echo RESULT: FC content loaded without autoloads and main scene.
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

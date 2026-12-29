@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Native DLL Runtime Verification

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE="
set "GODOT="
set "DLL=%ROOT%\dll\fc_sim_native.dll"
set "GDEXT=%ROOT%\dll\fc_sim_native.gdextension"
set "EXPECTED_BUILD=FC_SIM_SEASON1_NATIVE_20261229_EPL_2025_26_SHOT_CALIBRATION_01"

cd /d "%ROOT%" || (
 set "STAGE=ENTER_PROJECT"
 set "CAUSE=Could not enter project root."
 goto :failed
)

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=latest"
set "LOG=%ROOT%\Log\verify_native_dll_runtime_%STAMP%.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] FC_SIM_NATIVE_DLL_RUNTIME_VERIFICATION
echo ROOT=%ROOT%
echo LOG=%LOG%

set "STAGE=CHECK_GODOT"
echo [10%%] CHECK_GODOT
rem Optional override: set GODOT_EXE to the full Godot 4.7.2 executable path.
if defined GODOT_EXE if exist "%GODOT_EXE%" set "GODOT=%GODOT_EXE%"
rem Known install paths used by FC_Sim development PCs.
if not defined GODOT if exist "D:\Godot_v472.exe" set "GODOT=D:\Godot_v472.exe"
if not defined GODOT if exist "D:\godot\Godot_v472.exe" set "GODOT=D:\godot\Godot_v472.exe"
if not defined GODOT (
 set "CAUSE=Godot 4.7.2 executable not found. Set GODOT_EXE to its full path, or install it at D:\Godot_v472.exe or D:\godot\Godot_v472.exe."
 goto :failed
)
echo GODOT=%GODOT%

set "STAGE=CHECK_NATIVE_FILES"
echo [20%%] CHECK_NATIVE_FILES
if not exist "%DLL%" (
 set "CAUSE=Release DLL is missing: %DLL%"
 goto :failed
)
for %%F in ("%DLL%") do if %%~zF LEQ 0 (
 set "CAUSE=Release DLL exists but is empty."
 goto :failed
)
if not exist "%GDEXT%" (
 set "CAUSE=GDExtension configuration is missing: %GDEXT%"
 goto :failed
)

set "STAGE=CHECK_NATIVE_PROBE"
echo [30%%] CHECK_NATIVE_PROBE
if not exist "%ROOT%\scripts\systems\native_load_probe.gd" (
 set "CAUSE=NativeLoadProbe autoload script is missing."
 goto :failed
)
findstr /L /C:"NativeLoadProbe=" "%ROOT%\project.godot" >nul
if errorlevel 1 (
 set "CAUSE=NativeLoadProbe is not registered in project.godot."
 goto :failed
)

set "STAGE=RUN_GODOT_HEADLESS"
echo [45%%] RUN_GODOT_HEADLESS
echo COMMAND="%GODOT%" --headless --path "%ROOT%" --quit-after 10
echo [INFO] Launching main scene for 10 frames only; no match simulation is requested.
"%GODOT%" --headless --path "%ROOT%" --quit-after 10 --verbose > "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Godot exited with a non-zero code. Review the captured runtime log."
 goto :failed
)

set "STAGE=VERIFY_NATIVE_LOAD_MARKER"
echo [80%%] VERIFY_NATIVE_LOAD_MARKER
findstr /L /C:"[FC_SIM_NATIVE_LOAD] status=LOADED" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=2"
 set "CAUSE=Godot started but NativeLoadProbe did not confirm OpenFootballRuntime loaded. Check the log for extension load errors."
 goto :failed
)

set "STAGE=VERIFY_EXPECTED_BUILD_IDENTITY"
echo [90%%] VERIFY_EXPECTED_BUILD_IDENTITY
findstr /L /C:"[FC_SIM_NATIVE_LOAD] status=LOADED build=%EXPECTED_BUILD%" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=3"
 set "CAUSE=An older native DLL was loaded. Expected build identity: %EXPECTED_BUILD%. Run native\build_windows.bat, close Godot before copying, then verify again."
 goto :failed
)

echo [100%%] PASS: Expected Release DLL loaded and runtime probe completed.
echo EXPECTED_BUILD=%EXPECTED_BUILD%
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo ----- NATIVE LOAD RESULT -----
findstr /L /C:"[FC_SIM_NATIVE_LOAD]" "%LOG%"
echo ----- END RESULT -----
exit /b 0

:failed
if not defined EXIT_CODE set "EXIT_CODE=1"
echo.
echo [FAIL] FC_SIM_NATIVE_DLL_RUNTIME_VERIFICATION
echo STAGE=%STAGE%
echo EXIT_CODE=%EXIT_CODE%
echo CAUSE=%CAUSE%
if defined LOG if exist "%LOG%" (
 echo ----- LOG TAIL -----
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
 echo ----- END LOG TAIL -----
)
exit /b %EXIT_CODE%

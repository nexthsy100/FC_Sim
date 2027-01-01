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
set "PROBE=%ROOT%\scripts\systems\native_extension_smoke.gd"
set "EXPECTED_BUILD=FC_SIM_SEASON1_NATIVE_20270101_HALFTIME_DOUBLE_SWAP_FIX_01"
set "RUN_LOG_DIR=%~1"

cd /d "%ROOT%" || (
 set "STAGE=ENTER_PROJECT"
 set "CAUSE=Could not enter project root."
 goto :failed
)

if not exist "Log" mkdir "Log"
if not defined RUN_LOG_DIR (
 for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
 if not defined STAMP set "STAMP=latest"
 set "RUN_LOG_DIR=%ROOT%\Log\%STAMP%"
 if exist "%RUN_LOG_DIR%" set "RUN_LOG_DIR=%ROOT%\Log\%STAMP%_%RANDOM%"
)
if not exist "%RUN_LOG_DIR%" mkdir "%RUN_LOG_DIR%"
if not exist "%RUN_LOG_DIR%" (
 set "STAGE=CREATE_LOG_DIRECTORY"
 set "CAUSE=Could not create log directory: %RUN_LOG_DIR%"
 goto :failed
)
set "LOG=%RUN_LOG_DIR%\verify_native_dll_runtime.txt"

echo [0%%] FC_SIM_NATIVE_DLL_RUNTIME_VERIFICATION
echo ROOT=%ROOT%
echo LOG_DIRECTORY=%RUN_LOG_DIR%
echo LOG=%LOG%

set "STAGE=CHECK_GODOT"
echo [10%%] CHECK_GODOT
if defined GODOT_EXE if exist "%GODOT_EXE%" set "GODOT=%GODOT_EXE%"
if not defined GODOT if exist "D:\godot\Godot_v472.exe" set "GODOT=D:\godot\Godot_v472.exe"
if not defined GODOT (
 set "CAUSE=Godot 4.7.2 executable not found. Set GODOT_EXE to its full path."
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
if not exist "%PROBE%" (
 set "CAUSE=Isolated native extension smoke script is missing: %PROBE%"
 goto :failed
)

set "STAGE=RUN_ISOLATED_GODOT_NATIVE_PROBE"
echo [45%%] RUN_ISOLATED_GODOT_NATIVE_PROBE
echo COMMAND="%GODOT%" --headless --path "%ROOT%" --script res://scripts/systems/native_extension_smoke.gd
echo [INFO] Runs only the native extension probe; does not load the main scene or simulate a match.
"%GODOT%" --headless --path "%ROOT%" --script res://scripts/systems/native_extension_smoke.gd --verbose > "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Godot native extension smoke probe exited with a non-zero code. Review the captured runtime log."
 goto :failed
)

set "STAGE=VERIFY_NATIVE_LOAD_MARKER"
echo [80%%] VERIFY_NATIVE_LOAD_MARKER
findstr /L /C:"[FC_SIM_NATIVE_LOAD] status=LOADED" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=2"
 set "CAUSE=GDExtension smoke probe did not confirm OpenFootballRuntime loaded."
 goto :failed
)
findstr /L /C:"[FC_SIM_NATIVE_SMOKE] PASS" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=3"
 set "CAUSE=Native extension smoke probe did not emit its PASS marker."
 goto :failed
)

set "STAGE=VERIFY_EXPECTED_BUILD_IDENTITY"
echo [90%%] VERIFY_EXPECTED_BUILD_IDENTITY
findstr /L /C:"[FC_SIM_NATIVE_LOAD] status=LOADED build=%EXPECTED_BUILD%" "%LOG%" >nul
if errorlevel 1 (
 set "EXIT_CODE=4"
 set "CAUSE=An unexpected native DLL build was loaded. Expected: %EXPECTED_BUILD%."
 goto :failed
)

echo [100%%] PASS: Expected Release DLL loaded and runtime probe completed.
echo EXPECTED_BUILD=%EXPECTED_BUILD%
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo ----- NATIVE LOAD RESULT -----
findstr /L /C:"[FC_SIM_NATIVE_LOAD]" "%LOG%"
findstr /L /C:"[FC_SIM_NATIVE_SMOKE]" "%LOG%"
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
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
 echo ----- END LOG TAIL -----
)
exit /b %EXIT_CODE%

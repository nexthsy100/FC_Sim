@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Native Windows Release Build
set "PROJECT=%~dp0.."
set "NATIVE=%~dp0"
set "LOG=%PROJECT%\Log\native_build_windows.txt"
set "DLL_DIR=%PROJECT%\dll"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"

cd /d "%NATIVE%" || (
 set "STAGE=ENTER_NATIVE_DIRECTORY"
 set "CAUSE=Could not enter the native directory."
 goto :failed
)
if not exist "%PROJECT%\Log" mkdir "%PROJECT%\Log"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] FC_Sim native Windows RELEASE build starting...
set "STAGE=CHECK_CARGO"
where cargo >nul 2>&1
if errorlevel 1 (
 set "CAUSE=Rust Cargo was not found in PATH."
 goto :failed
)

echo [10%%] Verifying committed Open Football diagnostics source...
set "STAGE=VERIFY_NATIVE_SOURCE"
findstr /L /C:"FC_SIM_SEASON1_NATIVE_20261222_SESSION_TRACE_01" "src\lib.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Season 1 native build identity is missing from native\src\lib.rs."
 goto :failed
)
findstr /L /C:"[FC_Sim][NativeEngineStage]" "src\lib.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=NativeEngineStage instrumentation is missing from native\src\lib.rs."
 goto :failed
)
findstr /L /C:"stage=SESSION_ADVANCE_ENTER" "%PROJECT%\vendor\open-football\src\core\src\match\engine\engine\run\lifecycle.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Open Football session-boundary tracing is missing from lifecycle.rs."
 goto :failed
)
findstr /L /C:"[FC_Sim][StateCycleDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\state.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Player 109 StateCycleDiag source is missing from state.rs."
 goto :failed
)
findstr /L /C:"[FC_Sim][PassingPathDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\strategies\forwarders\states\passing\mod.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Player 109 PassingPathDiag source is missing from passing state."
 goto :failed
)
findstr /L /C:"[FC_Sim][RunningPathDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\strategies\forwarders\states\running\mod.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Player 109 RunningPathDiag source is missing from running state."
 goto :failed
)
findstr /L /C:"[GoalKickPhaseDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\restarts\restart.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=GoalKickPhaseDiag instrumentation is missing from restart.rs."
 goto :failed
)
findstr /L /C:"match-logs" Cargo.toml >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Native crate is not enabling Open Football match-logs."
 goto :failed
)

echo [20%%] Compiling native extension in RELEASE mode...
set "STAGE=CARGO_BUILD_RELEASE"
cargo build --locked --release >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Cargo release build failed. Review compiler output in the log tail."
 goto :failed
)

echo [85%%] Verifying and copying the RELEASE DLL...
set "STAGE=VERIFY_RELEASE_DLL"
if not exist "target\release\fc_sim_native.dll" (
 set "EXIT_CODE=1"
 set "CAUSE=Release DLL was not produced at native\target\release\fc_sim_native.dll."
 goto :failed
)
for %%F in ("target\release\fc_sim_native.dll") do if %%~zF LEQ 0 (
 set "EXIT_CODE=1"
 set "CAUSE=Release DLL exists but is empty."
 goto :failed
)
if not exist "%DLL_DIR%" mkdir "%DLL_DIR%"
copy /Y "target\release\fc_sim_native.dll" "%DLL_DIR%\fc_sim_native.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Release DLL could not be copied to %DLL_DIR%."
 goto :failed
)
if not exist "%DLL_DIR%\fc_sim_native.dll" (
 set "EXIT_CODE=1"
 set "CAUSE=Shared Release DLL is missing after copy."
 goto :failed
)

echo [95%%] Generating Godot GDExtension configuration...
set "STAGE=GENERATE_GDEXTENSION_CONFIG"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0write_gdextension_configs.ps1" -DllDirectory "%DLL_DIR%" >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Could not generate GDExtension configuration in %DLL_DIR%."
 goto :failed
)
if not exist "%DLL_DIR%\fc_sim_native.gdextension" (
 set "EXIT_CODE=1"
 set "CAUSE=GDExtension config is missing after generation."
 goto :failed
)

echo [100%%] PASS: Release DLL and GDExtension config created.
echo [INFO] RELEASE_DLL=%DLL_DIR%\fc_sim_native.dll
echo [INFO] GDEXTENSION=%DLL_DIR%\fc_sim_native.gdextension
echo [INFO] LOG=%LOG%
exit /b 0

:failed
if not defined CAUSE set "CAUSE=Native Release build failed; inspect the log tail."
echo.
echo [FAIL] STAGE=%STAGE%
echo [FAIL] EXIT_CODE=%EXIT_CODE%
echo [FAIL] CAUSE=%CAUSE%
echo [FAIL] LOG=%LOG%
if exist "%LOG%" (
 echo [FAIL] LOG_TAIL:
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
)
exit /b %EXIT_CODE%

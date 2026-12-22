@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Native Windows Build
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

echo [0%%] FC_Sim native Windows build starting...
set "STAGE=CHECK_CARGO"
where cargo >nul 2>&1
if errorlevel 1 (
 set "CAUSE=Rust Cargo was not found in PATH."
 goto :failed
)

echo [15%%] Applying Open Football diagnostic source preparation...
set "STAGE=APPLY_OPEN_FOOTBALL_DIAGNOSTICS"
powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1" >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Open Football diagnostic source preparation failed."
 goto :failed
)

echo [45%%] Compiling native extension (debug)...
set "STAGE=CARGO_BUILD"
cargo build >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Cargo build failed. Review compiler output in the log tail."
 goto :failed
)

echo [85%%] Copying fc_sim_native.dll to the shared DLL folder...
set "STAGE=COPY_NATIVE_DLL"
if not exist "%DLL_DIR%" mkdir "%DLL_DIR%"
copy /Y "target\debug\fc_sim_native.dll" "%DLL_DIR%\fc_sim_native_debug.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Compiled debug DLL could not be copied to %DLL_DIR%."
 goto :failed
)
if not exist "%DLL_DIR%\fc_sim_native_debug.dll" (
 set "EXIT_CODE=1"
 set "CAUSE=Debug DLL is missing after copy."
 goto :failed
)

echo [90%%] Generating Godot GDExtension configuration files...\nset "STAGE=GENERATE_GDEXTENSION_CONFIGS"\npowershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0write_gdextension_configs.ps1" -DllDirectory "%DLL_DIR%" >> "%LOG%" 2>&1\nset "EXIT_CODE=%ERRORLEVEL%"\nif not "%EXIT_CODE%"=="0" (\n set "CAUSE=Could not generate Godot GDExtension configuration files in %DLL_DIR%."\n goto :failed\n)\nif not exist "%DLL_DIR%\\fc_sim_native.gdextension" (\n set "EXIT_CODE=1"\n set "CAUSE=Standard GDExtension config is missing after generation."\n goto :failed\n)\nif not exist "%DLL_DIR%\\fc_sim_native_season1.gdextension" (\n set "EXIT_CODE=1"\n set "CAUSE=Season 1 GDExtension config is missing after generation."\n goto :failed\n)\n\necho [100%%] PASS: Debug DLL and GDExtension configs created.
echo [INFO] DEBUG_DLL=%DLL_DIR%\fc_sim_native_debug.dll
echo [INFO] LOG=%LOG%
exit /b 0

:failed
if not defined CAUSE set "CAUSE=Native build failed; inspect the log tail."
echo.
echo [ERROR] STAGE=%STAGE%
echo [ERROR] EXIT_CODE=%EXIT_CODE%
echo [ERROR] CAUSE=%CAUSE%
echo [ERROR] LOG=%LOG%
if exist "%LOG%" (
 echo [ERROR] LOG_TAIL:
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
)
exit /b %EXIT_CODE%

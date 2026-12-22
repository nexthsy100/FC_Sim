@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Season 1 Release Native Build
cd /d "%~dp0"
if errorlevel 1 (
  echo [ERROR] STAGE=ENTER_NATIVE EXIT_CODE=!ERRORLEVEL! CAUSE=Could not enter native directory
  exit /b 1
)
pushd "%~dp0.."
if errorlevel 1 (
  echo [ERROR] STAGE=RESOLVE_PROJECT_ROOT EXIT_CODE=!ERRORLEVEL! CAUSE=Could not enter repository root
  exit /b 1
)
set "PROJECT=%CD%"
popd
set "LOG=%PROJECT%\Log\native_build_season1_release.txt"
set "DLL_DIR=%PROJECT%\dll"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
if not exist "%PROJECT%\Log" mkdir "%PROJECT%\Log"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] Season 1 Open Football release build starting
set "STAGE=CHECK_CARGO"
where cargo >nul 2>&1
if errorlevel 1 (
  set "CAUSE=Rust Cargo was not found in PATH"
  goto :failed
)

echo [10%%] STAGE=APPLY_OPEN_FOOTBALL_DIAGNOSTICS
set "STAGE=APPLY_OPEN_FOOTBALL_DIAGNOSTICS"
powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Open Football diagnostic source preparation failed"
  goto :failed
)

echo [20%%] STAGE=VERIFY_NATIVE_SOURCE
set "STAGE=VERIFY_NATIVE_SOURCE"
findstr /C:"FC_SIM_SEASON1_NATIVE_20261222_SESSION_TRACE_01" "src\lib.rs" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=native/src/lib.rs does not contain the required stage diagnostic build identity; run git pull origin main"
  goto :failed
)
findstr /C:"[FC_Sim][NativeEngineStage]" "src\lib.rs" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=native/src/lib.rs does not contain NativeEngineStage instrumentation"
  goto :failed
)
findstr /C:"stage=SESSION_ADVANCE_ENTER" "%PROJECT%\vendor\open-football\src\core\src\match\engine\engine\run\lifecycle.rs" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=Open Football lifecycle source does not contain session-boundary tracing; run git pull origin main"
  goto :failed
)

echo [30%%] STAGE=CLEAN_OLD_NATIVE_ARTIFACT
set "STAGE=CLEAN_OLD_NATIVE_ARTIFACT"
cargo clean -p fc_sim_native >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not clean old fc_sim_native build artifacts"
  goto :failed
)

echo [40%%] STAGE=CARGO_RELEASE_BUILD
set "STAGE=CARGO_RELEASE_BUILD"
cargo build --release --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Release native library compilation failed"
  goto :failed
)
if not exist "target\release\fc_sim_native.dll" (
  set "EXIT_CODE=1"
  set "CAUSE=Compiled release DLL is missing: native\target\release\fc_sim_native.dll"
  goto :failed
)

echo [75%%] STAGE=COPY_RELEASE_DLL
set "STAGE=COPY_RELEASE_DLL"
if not exist "%DLL_DIR%" mkdir "%DLL_DIR%"
copy /Y "target\release\fc_sim_native.dll" "%DLL_DIR%\fc_sim_native.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not copy standard release DLL to %DLL_DIR%"
  goto :failed
)
copy /Y "target\release\fc_sim_native.dll" "%DLL_DIR%\fc_sim_native_season1.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not copy Season 1 DLL to %DLL_DIR%"
  goto :failed
)
if not exist "%DLL_DIR%\fc_sim_native.dll" (
  set "EXIT_CODE=1"
  set "CAUSE=Standard release DLL missing after copy: %DLL_DIR%\fc_sim_native.dll"
  goto :failed
)
if not exist "%DLL_DIR%\fc_sim_native_season1.dll" (
  set "EXIT_CODE=1"
  set "CAUSE=Season 1 DLL missing after copy: %DLL_DIR%\fc_sim_native_season1.dll"
  goto :failed
)
for %%F in ("%DLL_DIR%\fc_sim_native.dll") do set "STANDARD_DLL_SIZE=%%~zF"
for %%F in ("%DLL_DIR%\fc_sim_native_season1.dll") do set "SEASON1_DLL_SIZE=%%~zF"
if "!STANDARD_DLL_SIZE!"=="0" (
  set "EXIT_CODE=1"
  set "CAUSE=Standard release DLL is empty"
  goto :failed
)
if "!SEASON1_DLL_SIZE!"=="0" (
  set "EXIT_CODE=1"
  set "CAUSE=Season 1 release DLL is empty"
  goto :failed
)
set "STAGE=VERIFY_DLL_HASHES"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $source=(Get-FileHash -Algorithm SHA256 'target\release\fc_sim_native.dll').Hash; $standard=(Get-FileHash -Algorithm SHA256 '%DLL_DIR%\fc_sim_native.dll').Hash; $season1=(Get-FileHash -Algorithm SHA256 '%DLL_DIR%\fc_sim_native_season1.dll').Hash; Write-Host ('[INFO] SOURCE_DLL_SHA256=' + $source); Write-Host ('[INFO] STANDARD_DLL_SHA256=' + $standard); Write-Host ('[INFO] SEASON1_DLL_SHA256=' + $season1); if (($source -ne $standard) -or ($source -ne $season1)) { throw 'Copied DLL hash mismatch' }" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Built DLL and copied release DLL hashes do not match"
  goto :failed
)

echo [90%%] STAGE=GENERATE_GDEXTENSION_CONFIGS
set "STAGE=GENERATE_GDEXTENSION_CONFIGS"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0write_gdextension_configs.ps1" -DllDirectory "%DLL_DIR%" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not generate Godot GDExtension configuration files in %DLL_DIR%"
  goto :failed
)
if not exist "%DLL_DIR%\\fc_sim_native.gdextension" (
  set "EXIT_CODE=1"
  set "CAUSE=Standard GDExtension config is missing after generation"
  goto :failed
)
if not exist "%DLL_DIR%\\fc_sim_native_season1.gdextension" (
  set "EXIT_CODE=1"
  set "CAUSE=Season 1 GDExtension config is missing after generation"
  goto :failed
)

echo [100%%] PASS: Release native DLLs and GDExtension configs created and DLL SHA256-verified
echo [INFO] SOURCE_DLL=target\release\fc_sim_native.dll
echo [INFO] STANDARD_DLL=%DLL_DIR%\fc_sim_native.dll SIZE=!STANDARD_DLL_SIZE!
echo [INFO] SEASON1_DLL=%DLL_DIR%\fc_sim_native_season1.dll SIZE=!SEASON1_DLL_SIZE!
echo [INFO] STANDARD_GDEXTENSION=%DLL_DIR%\\fc_sim_native.gdextension\necho [INFO] SEASON1_GDEXTENSION=%DLL_DIR%\\fc_sim_native_season1.gdextension\necho [INFO] LOG=%LOG%
exit /b 0

:failed
echo.
echo [ERROR] STAGE=!STAGE!
echo [ERROR] EXIT_CODE=!EXIT_CODE!
echo [ERROR] CAUSE=!CAUSE!
echo [ERROR] LOG=%LOG%
if exist "%LOG%" (
  echo [ERROR] LOG_TAIL:
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
)
exit /b !EXIT_CODE!

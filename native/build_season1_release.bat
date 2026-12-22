@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Season 1 Release Native Build
cd /d "%~dp0"
if errorlevel 1 (
  echo [ERROR] STAGE=ENTER_NATIVE EXIT_CODE=!ERRORLEVEL! CAUSE=Could not enter native directory
  exit /b 1
)
set "PROJECT=%~dp0.."
set "LOG=%PROJECT%\Log\native_build_season1_release.txt"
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

echo [25%%] STAGE=CARGO_RELEASE_BUILD
set "STAGE=CARGO_RELEASE_BUILD"
cargo build --release --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Release native library compilation failed"
  goto :failed
)

echo [80%%] STAGE=COPY_RELEASE_DLL
set "STAGE=COPY_RELEASE_DLL"
if not exist "%PROJECT%\bin\windows\release" mkdir "%PROJECT%\bin\windows\release"
copy /Y "target\release\fc_sim_native.dll" "%PROJECT%\bin\windows\release\fc_sim_native.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not copy standard release DLL to bin\windows\release"
  goto :failed
)
copy /Y "target\release\fc_sim_native.dll" "%PROJECT%\bin\windows\release\fc_sim_native_season1.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not copy isolated Season 1 DLL to bin\windows\release"
  goto :failed
)
if not exist "%PROJECT%\bin\windows\release\fc_sim_native.dll" (
  set "EXIT_CODE=1"
  set "CAUSE=Release DLL missing after copy"
  goto :failed
)
if not exist "%PROJECT%\bin\windows\release\fc_sim_native_season1.dll" (
  set "EXIT_CODE=1"
  set "CAUSE=Season 1 isolated DLL missing after copy"
  goto :failed
)

echo [100%%] PASS: Release native extension built
echo [INFO] DLL=%PROJECT%\bin\windows\release\fc_sim_native_season1.dll
echo [INFO] LOG=%LOG%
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

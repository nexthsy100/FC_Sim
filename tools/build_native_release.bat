@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Focused Match Checks and Release DLL Build

set "PROJECT=%~dp0.."
for %%I in ("%PROJECT%") do set "PROJECT=%%~fI"
set "CORE=%PROJECT%\vendor\open-football\src\core\Cargo.toml"
set "NATIVE=%PROJECT%\native\Cargo.toml"
set "DLL_DIR=%PROJECT%\dll"
set "LOG_DIR=%PROJECT%\Log"
set "LOG=%LOG_DIR%\native_release_build.txt"
set "EXPECTED_BUILD=FC_SIM_SEASON1_NATIVE_20270102_SHOT_VOLUME_HOLD_CAP_01"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE=Not started"

cd /d "%PROJECT%" || (
  set "STAGE=ENTER_PROJECT"
  set "CAUSE=Could not resolve repository root"
  goto :failed
)
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] FC_Sim focused checks and Release DLL build
echo [INFO] PROJECT=%PROJECT%
echo [INFO] LOG=%LOG%
echo [INFO] EXPECTED_BUILD=%EXPECTED_BUILD%

set "STAGE=CHECK_TOOLCHAIN"
where cargo >nul 2>&1
if errorlevel 1 (
  set "CAUSE=Rust Cargo was not found in PATH"
  goto :failed
)
where powershell >nul 2>&1
if errorlevel 1 (
  set "CAUSE=Windows PowerShell was not found in PATH"
  goto :failed
)

echo [8%%] STAGE=VERIFY_NATIVE_SOURCE_IDENTITY_AND_GOAL_KICK_DIAGNOSTICS
set "STAGE=VERIFY_NATIVE_SOURCE_IDENTITY_AND_GOAL_KICK_DIAGNOSTICS"
findstr /L /C:"%EXPECTED_BUILD%" "%PROJECT%\native\src\lib.rs" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=Native source build identity does not match the FC Sim shot-volume and hold-patience revision"
  goto :failed
)
findstr /L /C:"[GoalKickPhaseDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\restarts\restart.rs" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=GoalKickPhaseDiag source is missing; refusing to build a DLL without phase tracing"
  goto :failed
)
findstr /L /C:"match-logs" "%NATIVE%" >nul
if errorlevel 1 (
  set "EXIT_CODE=1"
  set "CAUSE=Native crate does not enable Open Football match-logs"
  goto :failed
)

echo [10%%] STAGE=CORE_LOOSE_BALL_TESTS
set "STAGE=CORE_LOOSE_BALL_TESTS"
cargo test --locked --manifest-path "%CORE%" --lib loose_ball_chase_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Core compilation or focused Loose Ball chase tests failed; check the first compiler error in the log (the test may not have started)."
  goto :failed
)

echo [25%%] STAGE=CORE_INTERCEPTION_TESTS
set "STAGE=CORE_INTERCEPTION_TESTS"
cargo test --locked --manifest-path "%CORE%" --lib interception >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Core compilation or focused interception tests failed; check the first compiler error in the log (the test may not have started)."
  goto :failed
)

echo [32%%] STAGE=CORE_SHOT_QUALITY_CALIBRATION_TESTS
set "STAGE=CORE_SHOT_QUALITY_CALIBRATION_TESTS"
cargo test --locked --manifest-path "%CORE%" --lib epl_numeric_calibration_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=EPL shot-quality/on-target numeric calibration unit tests failed."
  goto :failed
)
cargo test --locked --manifest-path "%CORE%" --lib default_fc_sim_bar_uses_fc_sim_30_match_opportunity_calibration >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=FC_Sim 30-match shot-volume default regression test failed."
  goto :failed
)

echo [34%%] STAGE=CORE_SHOT_DECISION_MATH_REGRESSION_TESTS
set "STAGE=CORE_SHOT_DECISION_MATH_REGRESSION_TESTS"
cargo test --locked --manifest-path "%CORE%" --lib fc_sim_shot_volume_calibration_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=FC_Sim shot-decision math regression tests failed."
  goto :failed
)

echo [37%%] STAGE=CORE_FORWARD_SHOT_HOLD_PATIENCE_TESTS
set "STAGE=CORE_FORWARD_SHOT_HOLD_PATIENCE_TESTS"
cargo test --locked --manifest-path "%CORE%" --lib shot_hold_patience_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Forward shot-hold patience regression test failed."
  goto :failed
)

echo [40%%] STAGE=CORE_MATCH_BALANCE_TESTS
set "STAGE=CORE_MATCH_BALANCE_TESTS"
cargo test --locked --manifest-path "%CORE%" --lib fc_sim_live_balance >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Core compilation or live match balance override tests failed; check the first compiler error in the log (the test may not have started)."
  goto :failed
)

echo [40%%] STAGE=NATIVE_MATCH_BALANCE_SCOPE_TESTS
set "STAGE=NATIVE_MATCH_BALANCE_SCOPE_TESTS"
cargo test --locked --manifest-path "%NATIVE%" --lib live_match_balance_scope_tests >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Native live balance scope regression test failed; check the first compiler or assertion error in the log."
  goto :failed
)

echo [50%%] STAGE=NATIVE_CHECK
set "STAGE=NATIVE_CHECK"
cargo check --locked --manifest-path "%NATIVE%" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=fc_sim_native cargo check failed"
  goto :failed
)

echo [65%%] STAGE=BUILD_NATIVE_RELEASE
set "STAGE=BUILD_NATIVE_RELEASE"
cargo build --locked --manifest-path "%NATIVE%" --release --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=fc_sim_native Release DLL compilation failed"
  goto :failed
)
if not exist "%PROJECT%\native\target\release\fc_sim_native.dll" (
  set "EXIT_CODE=1"
  set "CAUSE=Release DLL was not produced"
  goto :failed
)

echo [80%%] STAGE=COPY_RELEASE_DLL
set "STAGE=COPY_RELEASE_DLL"
if not exist "%DLL_DIR%" mkdir "%DLL_DIR%"
copy /Y "%PROJECT%\native\target\release\fc_sim_native.dll" "%DLL_DIR%\fc_sim_native.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not install DLL; close Godot and retry"
  goto :failed
)

echo [90%%] STAGE=GENERATE_GDEXTENSION_CONFIG
set "STAGE=GENERATE_GDEXTENSION_CONFIG"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PROJECT%\native\write_gdextension_configs.ps1" -DllDirectory "%DLL_DIR%" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not generate or verify the GDExtension config"
  goto :failed
)

set "STAGE=VERIFY_RELEASE_DLL_HASH"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $a=(Get-FileHash -Algorithm SHA256 '%PROJECT%\native\target\release\fc_sim_native.dll').Hash; $b=(Get-FileHash -Algorithm SHA256 '%DLL_DIR%\fc_sim_native.dll').Hash; Write-Host ('[BUILD_SHA256] ' + $a); Write-Host ('[INSTALLED_SHA256] ' + $b); if ($a -ne $b) { throw 'Release DLL hash mismatch' }" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Built DLL and installed DLL hashes differ"
  goto :failed
)

for %%F in ("%DLL_DIR%\fc_sim_native.dll") do set "DLL_SIZE=%%~zF"
echo [100%%] PASS: focused tests, native check, Release build, DLL install and hash verification
echo [INFO] DLL=%DLL_DIR%\fc_sim_native.dll SIZE=!DLL_SIZE!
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

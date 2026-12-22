@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Match Clock Verification and Release Build

set "PROJECT=%~dp0.."
for %%I in ("%PROJECT%") do set "PROJECT=%%~fI"
set "LOG=%PROJECT%\Log\match_clock_native_build.txt"
set "DLL_DIR=%PROJECT%\dll"
set "NATIVE_DIR=%PROJECT%\native"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE=Not started"

cd /d "%PROJECT%"
if errorlevel 1 (
  set "STAGE=ENTER_PROJECT"
  set "CAUSE=Could not resolve the repository root from this script location"
  goto :failed
)
if not exist "%PROJECT%\Log" mkdir "%PROJECT%\Log"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] FC_Sim match-clock focused verification starting
echo [INFO] PROJECT=%PROJECT%
echo [INFO] LOG=%LOG%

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

echo [10%%] STAGE=VERIFY_CLOCK_SOURCE
set "STAGE=VERIFY_CLOCK_SOURCE"
findstr /C:"pub const PHYSICS_STEP_MS: u64 = 10;" "%PROJECT%\vendor\open-football\src\core\src\match\engine\flow\context\clock.rs" >nul
if errorlevel 1 (
  set "CAUSE=Expected 10 ms physics step is missing; pull the latest balance/match-balance branch"
  goto :failed
)
findstr /C:"pub const MATCH_CLOCK_STEP_MS: u64 = 180;" "%PROJECT%\vendor\open-football\src\core\src\match\engine\flow\context\clock.rs" >nul
if errorlevel 1 (
  set "CAUSE=Expected 180 ms match-clock step is missing; pull the latest balance/match-balance branch"
  goto :failed
)
findstr /C:"advance_live_fixture(_live_session_id, 10)" "%PROJECT%\scripts\screens\match_start.gd" >nul
if errorlevel 1 (
  set "CAUSE=Godot live runner is not configured for 10 engine ticks per 100 ms"
  goto :failed
)
findstr /C:"restart_taker_speed_boost_only_applies_during_fetch_and_carry" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\state.rs" >nul
if errorlevel 1 (
  set "CAUSE=Restart taker retrieval speed test is missing; pull the latest balance/match-balance branch"
  goto :failed
)
findstr /C:"restart_routines_stay_on_the_physics_tick_clock" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\restarts\awaited.rs" >nul
if errorlevel 1 (
  set "CAUSE=Restart routine physics-clock consistency test is missing; pull the latest balance/match-balance branch"
  goto :failed
)

echo [25%%] STAGE=RUST_MATCH_CLOCK_TESTS
set "STAGE=RUST_MATCH_CLOCK_TESTS"
cargo test --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core match_clock_tests --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Focused Open Football match_clock_tests failed"
  goto :failed
)

echo [45%%] STAGE=RUST_RESTART_RETRIEVAL_TEST
set "STAGE=RUST_RESTART_RETRIEVAL_TEST"
cargo test --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core restart_taker_speed_boost_only_applies_during_fetch_and_carry --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Focused restart taker fetch/carry speed test failed"
  goto :failed
)

echo [55%%] STAGE=RUST_RESTART_ROUTINE_PHYSICS_CLOCK_TEST
set "STAGE=RUST_RESTART_ROUTINE_CLOCK_TEST"
cargo test --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core restart_routines_stay_on_the_physics_tick_clock --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Restart routine physics-clock consistency test failed"
  goto :failed
)

echo [65%%] STAGE=RUST_FREE_KICK_TIME_WASTING_TEST
set "STAGE=RUST_FREE_KICK_TIME_WASTING_TEST"
cargo test --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core free_kicks_do_not_add_a_separate_time_wasting_hold --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Free-kick time-wasting regression test failed"
  goto :failed
)

echo [70%%] STAGE=RUST_BOOKING_RESTART_PAUSE_TEST
set "STAGE=RUST_BOOKING_RESTART_PAUSE_TEST"
cargo test --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core disciplinary_restart_pauses_are_short_and_bounded --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Disciplinary restart pause regression test failed"
  goto :failed
)

echo [74%%] STAGE=RUST_BALL_CARRIER_OVERLAP_MOVEMENT_TEST
set "STAGE=RUST_BALL_CARRIER_OVERLAP_MOVEMENT_TEST"
cargo test --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core settle_over_the_ball_tests --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Ball-carrier overlap movement regression tests failed"
  goto :failed
)

echo [78%%] STAGE=BUILD_NATIVE_RELEASE
set "STAGE=BUILD_NATIVE_RELEASE"
cargo build --locked --manifest-path "%NATIVE_DIR%\Cargo.toml" --release --lib >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=fc_sim_native Release DLL compilation failed"
  goto :failed
)
if not exist "%NATIVE_DIR%\target\release\fc_sim_native.dll" (
  set "EXIT_CODE=1"
  set "CAUSE=Release DLL was not produced at native\target\release\fc_sim_native.dll"
  goto :failed
)

echo [88%%] STAGE=COPY_RELEASE_DLL
set "STAGE=COPY_RELEASE_DLL"
if not exist "%DLL_DIR%" mkdir "%DLL_DIR%"
copy /Y "%NATIVE_DIR%\target\release\fc_sim_native.dll" "%DLL_DIR%\fc_sim_native.dll" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not replace dll\fc_sim_native.dll; close Godot before running this script"
  goto :failed
)

echo [95%%] STAGE=GENERATE_GDEXTENSION_CONFIG
set "STAGE=GENERATE_GDEXTENSION_CONFIG"
powershell -NoProfile -ExecutionPolicy Bypass -File "%NATIVE_DIR%\write_gdextension_configs.ps1" -DllDirectory "%DLL_DIR%" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Could not generate or verify dll\fc_sim_native.gdextension"
  goto :failed
)

set "STAGE=VERIFY_RELEASE_DLL_HASH"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $a=(Get-FileHash -Algorithm SHA256 '%NATIVE_DIR%\target\release\fc_sim_native.dll').Hash; $b=(Get-FileHash -Algorithm SHA256 '%DLL_DIR%\fc_sim_native.dll').Hash; Write-Host ('[INFO] BUILD_SHA256=' + $a); Write-Host ('[INFO] INSTALLED_SHA256=' + $b); if ($a -ne $b) { throw 'Release DLL hash mismatch' }" >> "%LOG%" 2>&1
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
  set "CAUSE=Built DLL and installed DLL SHA256 hashes do not match"
  goto :failed
)

for %%F in ("%DLL_DIR%\fc_sim_native.dll") do set "DLL_SIZE=%%~zF"
echo [100%%] PASS: match-clock, restart, free-kick delay, booking pause, ball-carrier overlap movement tests passed; Release DLL installed
echo [INFO] DLL=%DLL_DIR%\fc_sim_native.dll SIZE=!DLL_SIZE!
echo [INFO] GDEXTENSION=%DLL_DIR%\fc_sim_native.gdextension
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

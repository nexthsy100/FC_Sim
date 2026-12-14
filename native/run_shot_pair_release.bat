@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

if not exist "..\Log" mkdir "..\Log"

rem Paired full-length Release comparison. Each run is a separate process because
rem OF_SHOT_BAR is read once per process by Open Football's OnceLock.
rem Same fixture ID => same deterministic seed and match context.
set "OF_SHOT_SETTLE_MS="
set "OF_SHOT_BAR="
echo [ShotCalibration] Baseline: Open Football default SHOT_BAR_BASE=0.820
cargo run --release --features standalone --bin open_football_standalone -- SUWON_BLUEWINGS FC_SEOUL fc-sim-shot-paired-2027 > "..\Log\shot_release_default.txt" 2>&1
if errorlevel 1 exit /b 1

set "OF_SHOT_BAR=0.52"
echo [ShotCalibration] Experimental: OF_SHOT_BAR=0.52
cargo run --release --features standalone --bin open_football_standalone -- SUWON_BLUEWINGS FC_SEOUL fc-sim-shot-paired-2027 > "..\Log\shot_release_052.txt" 2>&1
if errorlevel 1 exit /b 1

echo [ShotCalibration] Complete. Compare:
echo   Log\shot_release_default.txt
echo   Log\shot_release_052.txt
endlocal

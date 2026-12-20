@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Player State Bridge Verification

set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\player_state_bridge_verification.txt"

cd /d "%PROJECT%" || exit /b 1
if not exist "Log" mkdir "Log"
echo [0%%] FC_Sim player state bridge verification starting...
echo [10%%] Checking tools and project paths...
if not exist "%GODOT%" (
  echo ERROR: Godot executable not found: %GODOT%
  exit /b 1
)
if not exist "native\Cargo.toml" (
  echo ERROR: native\Cargo.toml not found.
  exit /b 1
)

echo [20%%] Building native GDExtension (release)...
cargo build --release --manifest-path native\Cargo.toml --lib
if errorlevel 1 (
  echo ERROR: Native release build failed.
  exit /b 1
)

echo [55%%] Installing the newly built Windows release DLL...
if not exist "bin\windows\release" mkdir "bin\windows\release"
copy /Y "native\target\release\fc_sim_native.dll" "bin\windows\release\fc_sim_native.dll" >nul
if errorlevel 1 (
  echo [ERROR] DLL install failed: release DLL copy returned %ERRORLEVEL%.
  exit /b 1
)
if not exist "bin\windows\debug" mkdir "bin\windows\debug"
copy /Y "native\target\release\fc_sim_native.dll" "bin\windows\debug\fc_sim_native.dll" >nul
if errorlevel 1 (
  echo [ERROR] DLL install failed: debug DLL copy returned %ERRORLEVEL%.
  exit /b 1
)
echo [60%%] Release DLL copied to both release and debug runtime paths.

echo [70%%] Running one representative match with a temporary condition/fitness probe...
"%GODOT%" --headless --path "%PROJECT%" "res://tools/verify_player_state_bridge.tscn" --verbose > "%LOG%" 2>&1
set "GODOT_EXIT=%ERRORLEVEL%"

echo [90%%] Checking runtime evidence...
if not "%GODOT_EXIT%"=="0" (
  echo.
  echo [ERROR] STAGE=Godot runtime verification EXIT_CODE=%GODOT_EXIT%
  echo [ERROR] Details from player_state_bridge_verification.txt:
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
  exit /b 1
)
findstr /L /C:"[PlayerCareerState] loaded players=661" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"[FC_Sim][PlayerStateMap]" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"condition=4321 fitness=8765" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"PLAYER_STATE_BRIDGE_MATCH_OK" "%LOG%" >nul
if errorlevel 1 goto :missing
findstr /L /C:"CAREER_EXPORT_OK" "%LOG%" >nul
if errorlevel 1 goto :missing

echo [100%%] PASS: player state bridge and per-player career stats/substitution export passed.
echo Log: %LOG%
exit /b 0

:missing
echo.
echo [ERROR] STAGE=runtime evidence check EXIT_CODE=1
echo [ERROR] Required success marker is missing. Recent log:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b 1

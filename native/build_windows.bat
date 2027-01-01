@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Native Windows Release Build
set "PROJECT=%~dp0.."
set "NATIVE=%~dp0"
set "LOG_DIR=%~1"
if not defined LOG_DIR (
 for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
 if not defined STAMP set "STAMP=%RANDOM%_%RANDOM%"
 set "LOG_DIR=%PROJECT%\Log\%STAMP%"
 if exist "%LOG_DIR%" set "LOG_DIR=%PROJECT%\Log\%STAMP%_%RANDOM%"
)
set "LOG=%LOG_DIR%\native_build_windows.txt"
set "DLL_DIR=%PROJECT%\dll"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"

cd /d "%NATIVE%" || (
 set "STAGE=ENTER_NATIVE_DIRECTORY"
 set "CAUSE=Could not enter the native directory."
 goto :failed
)
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
if not exist "%LOG_DIR%" (
 set "STAGE=CREATE_LOG_DIRECTORY"
 set "CAUSE=Could not create log directory: %LOG_DIR%"
 goto :failed
)
rem Preserve the previous build log within the selected run directory.
if exist "%LOG%" (
 set "PREVIOUS_LOG=%LOG_DIR%\native_build_windows_previous_%RANDOM%_%RANDOM%.txt"
 copy /y "%LOG%" "!PREVIOUS_LOG!" >nul
 if errorlevel 1 (
  set "STAGE=PRESERVE_PREVIOUS_BUILD_LOG"
  set "CAUSE=Could not preserve the existing native build log: %LOG%"
  goto :failed
 )
)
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
findstr /L /C:"FC_SIM_SEASON1_NATIVE_20270101_SHOT_OUTCOME_CAPTURE_FIX_01" "src\lib.rs" >nul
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
 set "CAUSE=StateCycleDiag instrumentation is missing from player state resolver."
 goto :failed
)
findstr /L /C:"[FC_Sim][PassingRunningTransitionDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\state.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Passing/Running transition diagnostics are missing from player state resolver."
 goto :failed
)
findstr /L /C:"[FC_Sim][PassingRunningDecisionDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\state.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Passing/Running decision request diagnostics are missing from player state resolver."
 goto :failed
)
findstr /L /C:"[GoalKickPhaseDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\restarts\restart.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=GoalKickPhaseDiag instrumentation is missing from restart.rs."
 goto :failed
)
findstr /L /C:"[RestartApproachDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\restarts\restart.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=RestartApproachDiag readiness instrumentation is missing from restart.rs."
 goto :failed
)
findstr /L /C:"[RestartCompleteDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\restarts\restart.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=RestartCompleteDiag completion instrumentation is missing from restart.rs."
 goto :failed
)
findstr /L /C:"[RestartAwardDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\boundary\goal.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=RestartAwardDiag award instrumentation is missing from goal.rs."
 goto :failed
)
findstr /L /C:"match-logs" Cargo.toml >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Native crate is not enabling Open Football match-logs."
 goto :failed
)
findstr /L /C:"event_tick={}" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\events\players.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Actual strike-tick shot identity instrumentation is missing."
 goto :failed
)
findstr /L /C:"if self.in_net.is_none()" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\mod.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Goal shot identity preservation through dead-ball reset is missing."
 goto :failed
)
findstr /L /C:"Publish the in-net state before the dead-ball cleanup" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\ball\boundary\net.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Goal entry is not preserving shot identity before dead-ball cleanup."
 goto :failed
)
findstr /L /C:"SHOT_OUTCOME_CREDIT" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\events\players.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Authoritative goal/save credit instrumentation is missing from player events."
 goto :failed
)
findstr /L /C:"SHOT_OUTCOME_KEEPER_FACED" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\events\players.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Conceded-goal goalkeeper shots-faced instrumentation is missing."
 goto :failed
)
findstr /L /C:"SHOT_OUTCOME_CREDIT" "%PROJECT%\vendor\open-football\src\core\src\match\engine\engine\resolve\save_credit.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Physics SaveModel stat-credit instrumentation is missing."
 goto :failed
)
findstr /L /C:"SHOT_OUTCOME_BLOCK_CREDIT" "%PROJECT%\vendor\open-football\src\core\src\match\engine\ball\events.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=All-player block credit instrumentation is missing."
 goto :failed
)
findstr /L /C:"last_velocity_result_present" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\state.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Per-player state velocity command capture is missing from state.rs."
 goto :failed
)
findstr /L /C:"velocity_update_kind={}" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\player.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Per-player FULL_AI/LOD_SKIP movement diagnostic output is missing from player.rs."
 goto :failed
)
findstr /L /C:"handler_velocity_result=(" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\player.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Per-player explicit handler velocity result output is missing from player.rs."
 goto :failed
)
findstr /L /C:"window_full_ai_ticks={} window_velocity_result_ticks={}" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\player.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Per-player FULL_AI versus LOD_SKIP window counters are missing from player.rs."
 goto :failed
)
findstr /L /C:"window_velocity_result_ticks={} window_no_velocity_result_ticks={} window_zero_velocity_result_ticks={} window_zero_applied_velocity_ticks={}" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\player.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Per-player handler-result versus applied-velocity counters are missing from player.rs."
 goto :failed
)
findstr /L /C:"classification=PERIODIC_WINDOW_RAW_NOT_VERDICT" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\player.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Per-player periodic movement window logging is missing from player.rs."
 goto :failed
)
findstr /L /C:"FC_SIM_MOVEMENT_WINDOW_DIAG" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\player.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Verbose per-player movement diagnostics are not protected by the opt-in environment flag."
 goto :failed
)
findstr /L /C:"[LooseBallChaseZeroAimDiag]" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\strategies\shared\states\overrides\loose_ball.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Loose-ball zero-velocity aim diagnostics are missing from loose_ball.rs."
 goto :failed
)
findstr /L /C:"win_pre_move_velocity_still" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\diagnostics\motion_diag.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Per-player pre-move velocity stationary counters are missing from motion_diag.rs."
 goto :failed
)
findstr /L /C:"pre_move_velocity_still_ticks={}" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\player.rs" >nul
if errorlevel 1 (
 set "EXIT_CODE=1"
 set "CAUSE=Pre-move velocity diagnostic labels are missing from player.rs."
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
set "COPY_OK=0"
for /L %%I in (1,1,3) do (
 copy /Y "target\release\fc_sim_native.dll" "%DLL_DIR%\fc_sim_native.dll" >> "%LOG%" 2>&1
 if not errorlevel 1 (
  set "COPY_OK=1"
  goto :release_dll_copy_done
 )
 if %%I LSS 3 (
  echo [WAIT] DLL destination is busy; retry %%I/3 in 2 seconds...
  timeout /t 2 /nobreak >nul
 )
)
:release_dll_copy_done
if "%COPY_OK%"=="0" (
 set "EXIT_CODE=1"
 tasklist /FI "IMAGENAME eq Godot_v472.exe" /NH | find /I "Godot_v472.exe" >nul
 if not errorlevel 1 (
  set "CAUSE=DLL copy is blocked. Godot_v472.exe is running and may have fc_sim_native.dll loaded. Close the Godot editor/game, then rerun native\build_windows.bat."
 ) else (
  set "CAUSE=DLL copy is blocked by another process or file permission. Close Godot and any process using dll\fc_sim_native.dll, then rerun the build."
 )
 goto :failed
)
if not exist "%DLL_DIR%\fc_sim_native.dll" (
 set "EXIT_CODE=1"
 set "CAUSE=Shared Release DLL is missing after copy."
 goto :failed
)

echo [95%%] Generating Godot GDExtension configuration...
set "STAGE=GENERATE_GDEXTENSION_CONFIG"
set "GDEXTENSION_SCRIPT=%CD%\write_gdextension_configs.ps1"
if not exist "%GDEXTENSION_SCRIPT%" (
 set "EXIT_CODE=1"
 set "CAUSE=GDExtension config script not found: %GDEXTENSION_SCRIPT%"
 goto :failed
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%GDEXTENSION_SCRIPT%" -DllDirectory "%DLL_DIR%" >> "%LOG%" 2>&1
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

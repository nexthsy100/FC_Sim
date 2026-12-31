@echo off
setlocal EnableExtensions
title FC_Sim Local 10-Match Outcome Simulation

pushd "%~dp0.."
if errorlevel 1 (
    echo [FAIL] Cannot enter FC_Sim project directory.
    exit /b 90
)

set "ROOT=%CD%"
set "GODOT=D:\godot\Godot_v472.exe"
set "RUN_TAG=%RANDOM%_%RANDOM%"
set "SIM_LOG=%ROOT%\Log\shot_outcome_simulation_10_local_%RUN_TAG%.txt"
set "RESULT_JSON=%ROOT%\Log\shot_outcome_simulation_10_results.json"

if not exist "%ROOT%\Log" mkdir "%ROOT%\Log"

echo ============================================================
echo FC_Sim LOCAL 10-MATCH SIMULATION
echo ROOT=%ROOT%
echo ============================================================

echo.
echo [1/4] BUILD NATIVE RELEASE DLL
call "%ROOT%\native\build_windows.bat"
if errorlevel 1 goto :native_build_failed
if not exist "%ROOT%\dll\fc_sim_native.dll" goto :native_dll_missing
if not exist "%ROOT%\dll\fc_sim_native.gdextension" goto :gdextension_missing

echo.
echo [2/4] VERIFY GODOT NATIVE DLL RUNTIME
call "%ROOT%\tools\verify_native_dll_runtime.bat"
if errorlevel 1 goto :runtime_verify_failed

if not exist "%GODOT%" goto :godot_missing

echo.
echo [3/4] RUN 10 REAL OPEN FOOTBALL FIXTURES
if exist "%RESULT_JSON%" copy /y "%RESULT_JSON%" "%ROOT%\Log\shot_outcome_simulation_10_results_previous_%RUN_TAG%.json" >nul
if exist "%RESULT_JSON%" del /q "%RESULT_JSON%"
"%GODOT%" --headless --path "%ROOT%" --script res://tools/run_outcome_simulation_10.gd > "%SIM_LOG%" 2>&1
set "SIM_EXIT=%ERRORLEVEL%"
echo SIMULATION_EXIT_CODE=%SIM_EXIT%
if not "%SIM_EXIT%"=="0" goto :simulation_failed

echo.
echo [4/4] VERIFY 10-MATCH RESULT FILE
if not exist "%RESULT_JSON%" goto :result_missing
findstr /C:"status" "%RESULT_JSON%" | findstr /C:"PASS" >nul
if errorlevel 1 goto :result_status_failed
findstr /C:"successful_matches" "%RESULT_JSON%" | findstr /C:"10" >nul
if errorlevel 1 goto :match_count_failed

echo.
echo [100%%] PASS: Native build, runtime probe, and 10-match simulation completed.
echo SIM_LOG=%SIM_LOG%
echo RESULT_JSON=%RESULT_JSON%
echo.
echo ----- MATCH SUMMARY -----
findstr /L /C:"[FC_SIM_10_MATCH_SIM] START" /C:"[FC_SIM_10_MATCH_SIM] COMPLETE" /C:"[FC_SIM_10_MATCH_SIM] PASS" "%SIM_LOG%"
echo.
echo ----- RESULT JSON -----
type "%RESULT_JSON%"
popd
exit /b 0

:native_build_failed
echo [FAIL] Native Release build failed. See Log\native_build_windows.txt
goto :failed
:native_dll_missing
echo [FAIL] dll\fc_sim_native.dll was not created.
goto :failed
:gdextension_missing
echo [FAIL] dll\fc_sim_native.gdextension is missing.
goto :failed
:runtime_verify_failed
echo [FAIL] Native DLL runtime verification failed.
goto :failed
:godot_missing
echo [FAIL] Godot 4.7.2 executable not found: %GODOT%
goto :failed
:simulation_failed
echo [FAIL] 10-match simulation failed. See %SIM_LOG%
type "%SIM_LOG%"
goto :failed
:result_missing
echo [FAIL] Result JSON was not created: %RESULT_JSON%
goto :failed
:result_status_failed
echo [FAIL] Result JSON status is not PASS.
type "%RESULT_JSON%"
goto :failed
:match_count_failed
echo [FAIL] Result JSON does not report exactly 10 successful matches.
type "%RESULT_JSON%"
goto :failed

:failed
echo.
echo [FAIL] LOCAL SIMULATION PIPELINE FAILED.
echo SIM_LOG=%SIM_LOG%
popd
exit /b 1

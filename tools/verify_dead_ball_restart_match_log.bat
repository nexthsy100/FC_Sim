@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Dead-Ball Restart Match Log Verification

cd /d "%~dp0.." || (
    echo [FAIL] STAGE=PROJECT_ROOT EXIT_CODE=1
    exit /b 1
)

set "LOG=%~1"
if not defined LOG set "LOG=Log\00001.txt"
set "EXPECTED_BUILD=FC_SIM_SEASON1_NATIVE_20261229_DEAD_BALL_RESTART_01"

echo [0/5] DEAD-BALL RESTART MATCH LOG VERIFICATION
echo [INFO] LOG=%LOG%
if not exist "%LOG%" (
    echo [FAIL] STAGE=LOG_EXISTS EXIT_CODE=2 CAUSE=Match log not found.
    exit /b 2
)

echo.
echo [1/5] Native build identity
findstr /L /C:"[FC_SIM_NATIVE_LOAD] status=LOADED build=%EXPECTED_BUILD%" "%LOG%" >nul
if errorlevel 1 (
    echo [FAIL] STAGE=NATIVE_BUILD_IDENTITY EXIT_CODE=3
    echo [CAUSE] This match was not run with the current dead-ball restart DLL.
    findstr /L /C:"[FC_SIM_NATIVE_LOAD]" "%LOG%"
    exit /b 3
)
echo [PASS] CURRENT_NATIVE_BUILD=%EXPECTED_BUILD%

echo.
echo [2/5] Goal-kick award and phase trace
findstr /L /C:"[RestartAwardDiag] origin=GoalKick" "%LOG%" >nul
if errorlevel 1 (
    echo [FAIL] STAGE=GOAL_KICK_AWARD_TRACE EXIT_CODE=4
    echo [CAUSE] GoalKick award trace is missing.
    exit /b 4
)
findstr /L /C:"[GoalKickPhaseDiag]" "%LOG%" >nul
if errorlevel 1 (
    echo [FAIL] STAGE=GOAL_KICK_PHASE_TRACE EXIT_CODE=5
    echo [CAUSE] GoalKick phase trace is missing.
    exit /b 5
)
echo [PASS] GOAL_KICK_PHASE_TRACE
findstr /L /C:"[GoalKickPhaseDiag]" "%LOG%"

echo.
echo [3/5] Restart readiness and completion trace
findstr /L /C:"[RestartApproachDiag]" "%LOG%" >nul
if errorlevel 1 (
    echo [FAIL] STAGE=RESTART_APPROACH_TRACE EXIT_CODE=6
    echo [CAUSE] Restart readiness trace is missing.
    exit /b 6
)
findstr /L /C:"[RestartCompleteDiag] origin=GoalKick" "%LOG%" >nul
if errorlevel 1 (
    echo [FAIL] STAGE=GOAL_KICK_COMPLETE_TRACE EXIT_CODE=7
    echo [CAUSE] GoalKick completion trace is missing.
    exit /b 7
)
echo [PASS] RESTART_APPROACH_AND_COMPLETION_TRACE
findstr /L /C:"[RestartApproachDiag]" "%LOG%"
findstr /L /C:"[RestartCompleteDiag] origin=GoalKick" "%LOG%"

echo.
echo [4/5] Suspicious live-play ball stalls
findstr /N /L /C:"classification=BALL_STATIONARY_DURING_LIVE_PLAY" "%LOG%"
if errorlevel 1 echo [INFO] No BALL_STATIONARY_DURING_LIVE_PLAY candidate found.

echo.
echo [5/5] Expected dead-ball stoppages
findstr /N /L /C:"classification=EXPECTED_STOPPAGE" "%LOG%"
if errorlevel 1 echo [INFO] No EXPECTED_STOPPAGE candidate found.

echo.
echo [PASS] DEAD_BALL_RESTART_MATCH_LOG_VERIFIED
echo [INFO] The phase trace identifies whether the delay is run-up, routine, opponent retreat, team shape, or restart handover.
exit /b 0

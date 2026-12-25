@echo off
setlocal EnableExtensions
set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
cd /d "%ROOT%" || (
    echo [FAIL] STAGE=ENTER_REPOSITORY
    echo EXIT_CODE=1
    echo CAUSE=Could not enter repository root.
    exit /b 1
)

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP (
    echo [FAIL] STAGE=CREATE_LOG_NAME
    echo EXIT_CODE=1
    echo CAUSE=Could not generate timestamp.
    exit /b 1
)

set "LOG=%ROOT%\Log\verify_motion_trace_batch_%STAMP%.txt"
set "MANIFEST=vendor/open-football/src/core/Cargo.toml"
for /f "delims=" %%B in ('git branch --show-current') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" goto fail_wrong_branch

(
    echo FC_Sim Motion and Waypoint Trace Verification
    echo DATE=%DATE% %TIME%
    echo EXPECTED_BRANCH=balance/match-balance
    echo ACTUAL_BRANCH=%CURRENT_BRANCH%
    echo PURPOSE=Compile and test movement intent, velocity application, integration stalls, boundary clamps, waypoint eligibility, and TakeBall stationary-cause diagnostics.
    echo MATCH_SIMULATION=NOT_STARTED
    echo STAGE=MOTION_WAYPOINT_TRACE_TESTS
    echo COMMAND=cargo test --manifest-path "%MANIFEST%" --lib --features match-logs motion_diag::
) > "%LOG%"

echo [0%%] MOTION_AND_WAYPOINT_TRACE_VERIFICATION
echo LOG=%LOG%
echo [10%%] STAGE=MOTION_WAYPOINT_TRACE_TESTS
cargo test --manifest-path "%MANIFEST%" --lib --features match-logs motion_diag:: >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_tests

echo [30%%] MOTION_WAYPOINT_TRACE_TESTS=PASS
echo STAGE=TAKEBALL_STATE_DIAGNOSTIC_TEST>> "%LOG%"
echo COMMAND=cargo test --manifest-path "%MANIFEST%" --lib --features match-logs takeball_state_detection>> "%LOG%"
echo [30%%] STAGE=TAKEBALL_STATE_DIAGNOSTIC_TEST
cargo test --manifest-path "%MANIFEST%" --lib --features match-logs takeball_state_detection >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_takeball_test

echo [40%%] TAKEBALL_STATE_DIAGNOSTIC_TEST=PASS
echo STAGE=TAKEBALL_TRANSITION_WINDOW_TEST>> "%LOG%"
echo COMMAND=cargo test --manifest-path "%MANIFEST%" --lib --features match-logs takeball_transition_window_counters>> "%LOG%"
echo [40%%] STAGE=TAKEBALL_TRANSITION_WINDOW_TEST
cargo test --manifest-path "%MANIFEST%" --lib --features match-logs takeball_transition_window_counters >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_takeball_transition_test

echo [50%%] TAKEBALL_TRANSITION_WINDOW_TEST=PASS
echo STAGE=TAKEBALL_STATIONARY_CAUSE_TEST>> "%LOG%"
echo COMMAND=cargo test --manifest-path "%MANIFEST%" --lib --features match-logs takeball_stationary_samples_separate>> "%LOG%"
echo [50%%] STAGE=TAKEBALL_STATIONARY_CAUSE_TEST
cargo test --manifest-path "%MANIFEST%" --lib --features match-logs takeball_stationary_samples_separate >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_takeball_stationary_test

echo [60%%] TAKEBALL_STATIONARY_CAUSE_TEST=PASS
echo STAGE=CORE_LIBRARY_CHECK_WITH_MATCH_LOGS>> "%LOG%"
echo COMMAND=cargo check --manifest-path "%MANIFEST%" --lib --features match-logs>> "%LOG%"
echo [60%%] STAGE=CORE_LIBRARY_CHECK_WITH_MATCH_LOGS
cargo check --manifest-path "%MANIFEST%" --lib --features match-logs >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_check_logs

echo [80%%] CORE_LIBRARY_CHECK_WITH_MATCH_LOGS=PASS
echo STAGE=CORE_LIBRARY_CHECK_PRODUCTION>> "%LOG%"
echo COMMAND=cargo check --manifest-path "%MANIFEST%" --lib>> "%LOG%"
echo [90%%] STAGE=CORE_LIBRARY_CHECK_PRODUCTION
cargo check --manifest-path "%MANIFEST%" --lib >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_check_production

(
    echo.
    echo RESULT=PASS
    echo MOTION_WAYPOINT_TRACE_TESTS=PASS
    echo TAKEBALL_STATE_DIAGNOSTIC_TEST=PASS
    echo TAKEBALL_TRANSITION_WINDOW_TEST=PASS
    echo TAKEBALL_STATIONARY_CAUSE_TEST=PASS
    echo CORE_LIBRARY_CHECK_WITH_MATCH_LOGS=PASS
    echo CORE_LIBRARY_CHECK_PRODUCTION=PASS
    echo MATCH_SIMULATION=NOT_STARTED
    echo FINISHED=%DATE% %TIME%
) >> "%LOG%"
echo [100%%] VERIFICATION_OK
echo MOTION_WAYPOINT_TRACE_TESTS=PASS
echo TAKEBALL_STATE_DIAGNOSTIC_TEST=PASS
echo TAKEBALL_TRANSITION_WINDOW_TEST=PASS
echo TAKEBALL_STATIONARY_CAUSE_TEST=PASS
echo CORE_LIBRARY_CHECK_WITH_MATCH_LOGS=PASS
echo CORE_LIBRARY_CHECK_PRODUCTION=PASS
goto show_tail

:fail_wrong_branch
echo RESULT=FAIL>> "%LOG%"
echo [FAIL] STAGE=CHECK_BRANCH
echo EXIT_CODE=1
echo CAUSE=Expected balance/match-balance but found %CURRENT_BRANCH%.
goto show_tail

:fail_tests
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=MOTION_WAYPOINT_TRACE_TESTS
echo EXIT_CODE=%RC%
echo CAUSE=Motion and waypoint trace tests failed or could not compile.
goto show_tail

:fail_takeball_test
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=TAKEBALL_STATE_DIAGNOSTIC_TEST
echo EXIT_CODE=%RC%
echo CAUSE=TakeBall state classification test failed or could not compile.
goto show_tail

:fail_takeball_transition_test
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=TAKEBALL_TRANSITION_WINDOW_TEST
echo EXIT_CODE=%RC%
echo CAUSE=TakeBall transition entry/exit window counter test failed or could not compile.
goto show_tail

:fail_takeball_stationary_test
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=TAKEBALL_STATIONARY_CAUSE_TEST
echo EXIT_CODE=%RC%
echo CAUSE=TakeBall stationary sample classification test failed or could not compile.
goto show_tail

:fail_check_logs
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=CORE_LIBRARY_CHECK_WITH_MATCH_LOGS
echo EXIT_CODE=%RC%
echo CAUSE=Feature-enabled core library compilation failed.
goto show_tail

:fail_check_production
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=CORE_LIBRARY_CHECK_PRODUCTION
echo EXIT_CODE=%RC%
echo CAUSE=Production core library compilation failed without match-logs.
goto show_tail

:show_tail
echo.
echo LOG_SAVED=%LOG%
echo ---- LOG TAIL (last 60 lines) ----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
echo ---- END LOG TAIL ----
exit /b %RC%

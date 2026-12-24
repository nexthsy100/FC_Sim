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

if not exist "logs" mkdir "logs"
for /f %%I in ('powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP (
    echo [FAIL] STAGE=CREATE_LOG_NAME
    echo EXIT_CODE=1
    echo CAUSE=Could not generate timestamp for log filename.
    exit /b 1
)

set "LOG=%ROOT%\logs\verify_ball_ownership_batch_%STAMP%.log"
set "MANIFEST=vendor/open-football/src/core/Cargo.toml"

(
    echo FC_Sim Ball Ownership Verification
    echo DATE=%DATE% %TIME%
    echo BRANCH=balance/match-balance
    echo STAGE=OWNERSHIP_REGRESSION_TESTS
    echo COMMAND=cargo test --manifest-path "%MANIFEST%" --lib --features match-logs ownership::
) > "%LOG%"

echo [0%%] Ball ownership targeted verification started.
echo LOG=%LOG%
echo [0%%] STAGE=OWNERSHIP_REGRESSION_TESTS
echo Running ownership-module regression tests. No match simulation will be started.
cargo test --manifest-path "%MANIFEST%" --lib --features match-logs ownership:: >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_tests

echo [60%%] Ownership regression tests passed.
echo STAGE=CORE_LIBRARY_CHECK>> "%LOG%"
echo COMMAND=cargo check --manifest-path "%MANIFEST%" --lib --features match-logs>> "%LOG%"
echo [60%%] STAGE=CORE_LIBRARY_CHECK
cargo check --manifest-path "%MANIFEST%" --lib --features match-logs >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_check

(
    echo.
    echo RESULT=PASS
    echo OWNERSHIP_REGRESSION_TESTS=PASS
    echo CORE_LIBRARY_CHECK=PASS
    echo FINISHED=%DATE% %TIME%
) >> "%LOG%"
echo [100%%] VERIFICATION_OK
echo OWNERSHIP_REGRESSION_TESTS=PASS
echo CORE_LIBRARY_CHECK=PASS
goto show_tail

:fail_tests
echo STAGE=OWNERSHIP_REGRESSION_TESTS>> "%LOG%"
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=OWNERSHIP_REGRESSION_TESTS
echo EXIT_CODE=%RC%
echo CAUSE=An ownership-module regression test failed or could not compile.
goto show_tail

:fail_check
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=CORE_LIBRARY_CHECK
echo EXIT_CODE=%RC%
echo CAUSE=Core library compilation failed after ownership tests passed.
goto show_tail

:show_tail
echo.
echo LOG_SAVED=%LOG%
echo ---- LOG TAIL (last 60 lines) ----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
echo ---- END LOG TAIL ----
exit /b %RC%

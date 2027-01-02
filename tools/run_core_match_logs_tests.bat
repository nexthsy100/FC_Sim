@echo off
setlocal EnableExtensions

rem Run from the FC_Sim repository root, regardless of the caller's directory.
set "PROJECT_ROOT=%~dp0.."
for %%I in ("%PROJECT_ROOT%") do set "PROJECT_ROOT=%%~fI"
pushd "%PROJECT_ROOT%" || (
    echo [FAIL] Could not enter project root: "%PROJECT_ROOT%"
    exit /b 1
)

if not exist "Log" mkdir "Log"

rem Use a timestamped log name so previous test results are not overwritten.
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "RUN_STAMP=%%I"
if not defined RUN_STAMP (
    echo [FAIL] Could not generate log timestamp.
    popd
    exit /b 1
)

set "LOG_FILE=%PROJECT_ROOT%\Log\core_match_logs_test_%RUN_STAMP%.txt"

echo [INFO] Project: "%PROJECT_ROOT%"
echo [INFO] Log: "%LOG_FILE%"
echo [INFO] Running core tests with match-logs feature...
echo.

cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core --features match-logs > "%LOG_FILE%" 2>&1
set "TEST_EXIT_CODE=%ERRORLEVEL%"

>>"%LOG_FILE%" echo.
>>"%LOG_FILE%" echo EXIT_CODE=%TEST_EXIT_CODE%

echo.
if "%TEST_EXIT_CODE%"=="0" (
    echo [PASS] Core match-logs tests completed successfully.
) else (
    echo [FAIL] Core match-logs tests failed. EXIT_CODE=%TEST_EXIT_CODE%
)
echo [INFO] Full output saved to:
echo "%LOG_FILE%"
echo.
echo [INFO] Last 80 log lines:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG_FILE%' -Tail 80"

popd
exit /b %TEST_EXIT_CODE%

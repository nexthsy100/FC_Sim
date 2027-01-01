@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
    exit /b 1
)
set "RUN_LOG_DIR=%~1"
if not defined RUN_LOG_DIR (
    for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
    if not defined STAMP set "STAMP=manual"
    if not exist "Log" mkdir "Log"
    set "RUN_LOG_DIR=%CD%\Log\%STAMP%"
    if exist "!RUN_LOG_DIR!" set "RUN_LOG_DIR=%CD%\Log\%STAMP%_!RANDOM!"
)
if not exist "!RUN_LOG_DIR!" mkdir "!RUN_LOG_DIR!"
if not exist "!RUN_LOG_DIR!" (
    echo [FAIL] STAGE=CREATE_LOG_DIRECTORY EXIT_CODE=5 CAUSE=Cannot create timestamped Log folder
    exit /b 5
)
set "LOG=!RUN_LOG_DIR!\halftime_engine_tests.txt"
> "%LOG%" echo [FC_Sim] Isolated halftime instant-relocation unit tests
>> "%LOG%" echo [INFO] No full match simulation or match clock progression is run.

echo [0%%] 하프타임 엔진 독립 테스트 시작
echo [INFO] 전체 경기 시뮬레이션은 실행하지 않습니다.
echo [25%%] STAGE=HALFTIME_ENGINE_UNIT_TESTS
cargo test --manifest-path "vendor/open-football/Cargo.toml" -p core halftime_relocation_tests -- >> "%LOG%" 2>&1
if errorlevel 1 (
    set "RC=!ERRORLEVEL!"
    call :fail HALFTIME_ENGINE_UNIT_TESTS !RC!
    exit /b !RC!
)
findstr /R /C:"[0-9][0-9]* passed; 0 failed" "%LOG%" >nul
if errorlevel 1 (
    call :fail TEST_RESULT_MARKER 2
    exit /b 2
)
>> "%LOG%" echo HALFTIME_ENGINE_UNIT_TESTS_OK
echo [100%%] HALFTIME_ENGINE_UNIT_TESTS_OK
echo [INFO] 경기 진행 없이 전반 종료 상태 진입, 진영 교대, 선수 순간 재배치, 경기 정지 및 후반 시작 가드를 검증했습니다.
echo LOG=%LOG%
echo LOG_DIRECTORY=!RUN_LOG_DIR!
exit /b 0

:fail
set "FAIL_STAGE=%~1"
set "FAIL_CODE=%~2"
>> "%LOG%" echo [FAIL] STAGE=!FAIL_STAGE! EXIT_CODE=!FAIL_CODE!
echo.
echo ========================================
echo FAILED STAGE: !FAIL_STAGE!
echo EXIT_CODE: !FAIL_CODE!
echo CAUSE: Isolated halftime unit test failed or expected pass marker missing.
echo ----- LOG TAIL (last 50 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
echo ========================================
exit /b !FAIL_CODE!

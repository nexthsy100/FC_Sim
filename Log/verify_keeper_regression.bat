@echo off
setlocal EnableExtensions

rem ============================================================
rem FC_Sim - Open Football goalkeeper regression verification
rem Place this file in: D:\FC\FC_Sim\Log\
rem The report is written beside this BAT file.
rem ============================================================

set "LOG_DIR=%~dp0"
for %%I in ("%LOG_DIR%..") do set "PROJECT_DIR=%%~fI"
set "OPEN_FOOTBALL_DIR=%PROJECT_DIR%\vendor\open-football"

if not exist "%OPEN_FOOTBALL_DIR%\Cargo.toml" (
    echo [FAIL] Cargo.toml not found:
    echo        "%OPEN_FOOTBALL_DIR%\Cargo.toml"
    echo Put this BAT file in the FC_Sim\Log folder.
    pause
    exit /b 2
)

for /f %%T in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%T"
if not defined STAMP set "STAMP=%RANDOM%_%RANDOM%"
set "LOG_FILE=%LOG_DIR%verify_keeper_regression_%STAMP%.txt"

echo ============================================================ > "%LOG_FILE%"
echo FC_Sim Open Football goalkeeper regression verification >> "%LOG_FILE%"
echo DATE=%DATE% %TIME% >> "%LOG_FILE%"
echo PROJECT_DIR=%PROJECT_DIR% >> "%LOG_FILE%"
echo OPEN_FOOTBALL_DIR=%OPEN_FOOTBALL_DIR% >> "%LOG_FILE%"
echo ============================================================ >> "%LOG_FILE%"

echo.
echo [INFO] Log: "%LOG_FILE%"
echo [INFO] Running from: "%OPEN_FOOTBALL_DIR%"
echo.

pushd "%OPEN_FOOTBALL_DIR%"
if errorlevel 1 (
    echo [FAIL] Cannot enter Open Football directory.
    >> "%LOG_FILE%" echo [FAIL] Cannot enter Open Football directory.
    pause
    exit /b 3
)

set "FMT_EXIT=0"
set "KEEPER_EXIT=0"
set "GOAL_KICK_EXIT=0"
set "RESTART_EXIT=0"

echo [1/4] Checking Rust formatting...
echo.>> "%LOG_FILE%"
echo [1/4] cargo fmt --all -- --check>> "%LOG_FILE%"
cargo fmt --all -- --check >> "%LOG_FILE%" 2>&1
set "FMT_EXIT=%ERRORLEVEL%"
echo [RESULT] FORMAT_EXIT_CODE=%FMT_EXIT%
>> "%LOG_FILE%" echo [RESULT] FORMAT_EXIT_CODE=%FMT_EXIT%

echo.
echo [2/4] Running 10 keeper_* regression modules...
echo.>> "%LOG_FILE%"
echo [2/4] cargo test -p core --features match-logs keeper_ -- --test-threads=8>> "%LOG_FILE%"
cargo test -p core --features match-logs keeper_ -- --test-threads=8 >> "%LOG_FILE%" 2>&1
set "KEEPER_EXIT=%ERRORLEVEL%"
echo [RESULT] KEEPER_EXIT_CODE=%KEEPER_EXIT%
>> "%LOG_FILE%" echo [RESULT] KEEPER_EXIT_CODE=%KEEPER_EXIT%

echo.
echo [3/4] Running goal_kick_tests...
echo.>> "%LOG_FILE%"
echo [3/4] cargo test -p core --features match-logs goal_kick_tests -- --test-threads=8>> "%LOG_FILE%"
cargo test -p core --features match-logs goal_kick_tests -- --test-threads=8 >> "%LOG_FILE%" 2>&1
set "GOAL_KICK_EXIT=%ERRORLEVEL%"
echo [RESULT] GOAL_KICK_EXIT_CODE=%GOAL_KICK_EXIT%
>> "%LOG_FILE%" echo [RESULT] GOAL_KICK_EXIT_CODE=%GOAL_KICK_EXIT%

echo.
echo [4/4] Running restart_law_tests...
echo.>> "%LOG_FILE%"
echo [4/4] cargo test -p core --features match-logs restart_law_tests -- --test-threads=8>> "%LOG_FILE%"
cargo test -p core --features match-logs restart_law_tests -- --test-threads=8 >> "%LOG_FILE%" 2>&1
set "RESTART_EXIT=%ERRORLEVEL%"
echo [RESULT] RESTART_EXIT_CODE=%RESTART_EXIT%
>> "%LOG_FILE%" echo [RESULT] RESTART_EXIT_CODE=%RESTART_EXIT%

popd

set "OVERALL=PASS"
if not "%FMT_EXIT%"=="0" set "OVERALL=FAIL"
if not "%KEEPER_EXIT%"=="0" set "OVERALL=FAIL"
if not "%GOAL_KICK_EXIT%"=="0" set "OVERALL=FAIL"
if not "%RESTART_EXIT%"=="0" set "OVERALL=FAIL"

echo.>> "%LOG_FILE%"
echo ============================================================>> "%LOG_FILE%"
echo FORMAT_EXIT_CODE=%FMT_EXIT%>> "%LOG_FILE%"
echo KEEPER_EXIT_CODE=%KEEPER_EXIT%>> "%LOG_FILE%"
echo GOAL_KICK_EXIT_CODE=%GOAL_KICK_EXIT%>> "%LOG_FILE%"
echo RESTART_EXIT_CODE=%RESTART_EXIT%>> "%LOG_FILE%"
echo OVERALL_RESULT=%OVERALL%>> "%LOG_FILE%"
echo ============================================================>> "%LOG_FILE%"

echo.
echo ============================================================
echo OVERALL_RESULT=%OVERALL%
echo FORMAT_EXIT_CODE=%FMT_EXIT%
echo KEEPER_EXIT_CODE=%KEEPER_EXIT%
echo GOAL_KICK_EXIT_CODE=%GOAL_KICK_EXIT%
echo RESTART_EXIT_CODE=%RESTART_EXIT%
echo.
echo [INFO] Full output saved to:
echo "%LOG_FILE%"
echo ============================================================
echo.
pause

if "%OVERALL%"=="PASS" exit /b 0
exit /b 1

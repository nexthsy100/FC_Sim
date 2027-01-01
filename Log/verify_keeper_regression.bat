@echo off
setlocal EnableExtensions
chcp 65001 >nul

rem ============================================================
rem FC_Sim - Open Football goalkeeper regression verification
rem All Cargo commands run from the project root.
rem Workspace-wide formatting differences are classified separately;
rem this gate checks only the eight audited goalkeeper/restart files.
rem ============================================================

set "LOG_DIR=%~dp0"
for %%I in ("%LOG_DIR%..") do set "PROJECT_DIR=%%~fI"
set "OPEN_FOOTBALL_DIR=%PROJECT_DIR%\vendor\open-football"
set "CORE_MANIFEST=%OPEN_FOOTBALL_DIR%\src\core\Cargo.toml"

if not exist "%CORE_MANIFEST%" (
    echo [FAIL] Core Cargo.toml not found: "%CORE_MANIFEST%"
    exit /b 2
)

for /f %%T in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%T"
if not defined STAMP set "STAMP=%RANDOM%_%RANDOM%"
set "LOG_FILE=%LOG_DIR%verify_keeper_regression_%STAMP%.txt"

set "FAILED=0"
set "FMT_EXIT=0"

> "%LOG_FILE%" echo ============================================================
>>"%LOG_FILE%" echo FC_Sim Open Football goalkeeper regression verification
>>"%LOG_FILE%" echo DATE=%DATE% %TIME%
>>"%LOG_FILE%" echo PROJECT_DIR=%PROJECT_DIR%
>>"%LOG_FILE%" echo OPEN_FOOTBALL_DIR=%OPEN_FOOTBALL_DIR%
>>"%LOG_FILE%" echo CORE_MANIFEST=%CORE_MANIFEST%
>>"%LOG_FILE%" echo ============================================================

pushd "%PROJECT_DIR%"
if errorlevel 1 (
    >>"%LOG_FILE%" echo [FATAL] Cannot enter project root.
    echo [FAIL] Cannot enter project root.
    exit /b 3
)

>>"%LOG_FILE%" echo [ENV] Cargo working directory:
cd >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo [ENV] Rust toolchain:
rustc -Vv >>"%LOG_FILE%" 2>&1
cargo -V >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo.

echo.
echo [INFO] Log: "%LOG_FILE%"
echo [INFO] Cargo working directory: "%PROJECT_DIR%"
echo [INFO] Running keeper-scope formatting check and all 12 regression modules.
echo.

echo [1/13] Keeper-scope Rust formatting check...
>>"%LOG_FILE%" echo [1/13] rustfmt --check --edition 2024 on expanded keeper/save/state/restart audit files
rustfmt --check --edition 2024 ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\goalkeepers\states\shared\release.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\shared\players\ops\skill\goalkeeper_skill.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\keeper_motion_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\keeper_release_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\keeper_save_contact_tests.rs" ^
 "vendor\open-football\src\core\src\match\result\keeper_motion.rs" ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\contest\body.rs" ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\contest\save.rs" ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\resolve\save_credit.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\state.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\player.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\resolve\set_piece.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\goalkeepers\states\shared\goal_kick.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\goal_kick_tests.rs" >>"%LOG_FILE%" 2>&1
set "FMT_EXIT=%ERRORLEVEL%"
>>"%LOG_FILE%" echo [RESULT] KEEPER_FORMAT_EXIT_CODE=%FMT_EXIT%
if not "%FMT_EXIT%"=="0" set "FAILED=1"
echo [RESULT] KEEPER_FORMAT_EXIT_CODE=%FMT_EXIT%

echo.
echo [2/13] keeper_body_tests
call :RUN_MODULE keeper_body_tests

echo.
echo [3/13] keeper_census_tests
call :RUN_MODULE keeper_census_tests

echo.
echo [4/13] keeper_law_tests
call :RUN_MODULE keeper_law_tests

echo.
echo [5/13] keeper_motion_tests
call :RUN_MODULE keeper_motion_tests

echo.
echo [6/13] keeper_punt_tests
call :RUN_MODULE keeper_punt_tests

echo.
echo [7/13] keeper_read_tests
call :RUN_MODULE keeper_read_tests

echo.
echo [8/13] keeper_release_tests
call :RUN_MODULE keeper_release_tests

echo.
echo [9/13] keeper_save_contact_tests
call :RUN_MODULE keeper_save_contact_tests

echo.
echo [10/13] keeper_space_tests
call :RUN_MODULE keeper_space_tests

echo.
echo [11/13] keeper_tip_over_tests
call :RUN_MODULE keeper_tip_over_tests

echo.
echo [12/13] goal_kick_tests
call :RUN_MODULE goal_kick_tests

echo.
echo [13/13] restart_law_tests
call :RUN_MODULE restart_law_tests

popd

set "OVERALL=PASS"
if not "%FAILED%"=="0" set "OVERALL=FAIL"

>>"%LOG_FILE%" echo.
>>"%LOG_FILE%" echo ============================================================
>>"%LOG_FILE%" echo KEEPER_FORMAT_EXIT_CODE=%FMT_EXIT%
>>"%LOG_FILE%" echo FAILED_MODULE_OR_STAGE=%FAILED%
>>"%LOG_FILE%" echo OVERALL_RESULT=%OVERALL%
>>"%LOG_FILE%" echo ============================================================

echo.
echo ============================================================
echo OVERALL_RESULT=%OVERALL%
echo KEEPER_FORMAT_EXIT_CODE=%FMT_EXIT%
echo FAILED_MODULE_OR_STAGE=%FAILED%
echo [INFO] Full output saved to:
echo "%LOG_FILE%"
echo ============================================================

if "%OVERALL%"=="PASS" exit /b 0
exit /b 1

:RUN_MODULE
set "MODULE=%~1"
>>"%LOG_FILE%" echo.
>>"%LOG_FILE%" echo [MODULE] %MODULE%
>>"%LOG_FILE%" echo COMMAND: cargo test --manifest-path "%CORE_MANIFEST%" --features match-logs --lib "%MODULE%::" -- --test-threads=8
cargo test --manifest-path "%CORE_MANIFEST%" --features match-logs --lib "%MODULE%::" -- --test-threads=8 >>"%LOG_FILE%" 2>&1
set "MODULE_EXIT=%ERRORLEVEL%"
>>"%LOG_FILE%" echo [RESULT] MODULE_RESULT %MODULE% EXIT_CODE=%MODULE_EXIT%
echo [RESULT] MODULE_RESULT %MODULE% EXIT_CODE=%MODULE_EXIT%
if not "%MODULE_EXIT%"=="0" set "FAILED=1"
exit /b 0

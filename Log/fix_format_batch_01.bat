@echo off
setlocal EnableExtensions
chcp 65001 >nul
cd /d "%~dp0.."
if errorlevel 1 exit /b 2

for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=manual"
set "LOG=%~dp0fix_format_batch_01_%STAMP%.txt"
set "CORE=vendor\open-football\src\core\Cargo.toml"
set "FAILED=0"

> "%LOG%" echo ============================================================
>>"%LOG%" echo FC_Sim Open Football Format Batch 01 - Match Flow and Restarts
>>"%LOG%" echo DATE=%DATE% %TIME%
>>"%LOG%" echo REPO=%CD%
>>"%LOG%" echo BRANCH:
git branch --show-current >>"%LOG%" 2>&1
>>"%LOG%" echo HEAD:
git rev-parse HEAD >>"%LOG%" 2>&1

echo [1/5] Verify Rust toolchain
where rustfmt >>"%LOG%" 2>&1
if errorlevel 1 goto :fail
rustfmt --version >>"%LOG%" 2>&1
rustc -Vv >>"%LOG%" 2>&1
cargo -V >>"%LOG%" 2>&1

echo [2/5] Format batch 01 (18 files: match flow, officiating, restarts and focused tests)
rustfmt --edition 2024 ^
 "vendor\open-football\src\core\src\match\engine\engine\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\run\lifecycle.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\run\shootout.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\tick\driver.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\types\clock.rs" ^
 "vendor\open-football\src\core\src\match\engine\flow\touchline\changeover.rs" ^
 "vendor\open-football\src\core\src\match\engine\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\officiating\referee.rs" ^
 "vendor\open-football\src\core\src\match\engine\officiating\restart_shape.rs" ^
 "vendor\open-football\src\core\src\match\engine\substitution\substitutions.rs" ^
 "vendor\open-football\src\core\src\match\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\corner_setup_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\dead_ball_kick_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\restart_law_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\restart_shape_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\run_out_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\substitution_break_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\throw_in_tests.rs" >>"%LOG%" 2>&1
set "FORMAT_EXIT=%ERRORLEVEL%"
>>"%LOG%" echo BATCH_01_FORMAT_EXIT_CODE=%FORMAT_EXIT%
if not "%FORMAT_EXIT%"=="0" goto :fail

echo [3/5] Verify formatting and run seven focused regression modules
rustfmt --check --edition 2024 ^
 "vendor\open-football\src\core\src\match\engine\engine\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\run\lifecycle.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\run\shootout.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\tick\driver.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\types\clock.rs" ^
 "vendor\open-football\src\core\src\match\engine\flow\touchline\changeover.rs" ^
 "vendor\open-football\src\core\src\match\engine\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\officiating\referee.rs" ^
 "vendor\open-football\src\core\src\match\engine\officiating\restart_shape.rs" ^
 "vendor\open-football\src\core\src\match\engine\substitution\substitutions.rs" ^
 "vendor\open-football\src\core\src\match\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\corner_setup_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\dead_ball_kick_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\restart_law_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\restart_shape_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\run_out_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\substitution_break_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\throw_in_tests.rs" >>"%LOG%" 2>&1
set "BATCH_FMT_EXIT=%ERRORLEVEL%"
>>"%LOG%" echo BATCH_01_RUSTFMT_CHECK_EXIT_CODE=%BATCH_FMT_EXIT%
if not "%BATCH_FMT_EXIT%"=="0" goto :fail

call :TEST_MODULE corner_setup_tests
call :TEST_MODULE dead_ball_kick_tests
call :TEST_MODULE restart_law_tests
call :TEST_MODULE restart_shape_tests
call :TEST_MODULE run_out_tests
call :TEST_MODULE substitution_break_tests
call :TEST_MODULE throw_in_tests
if not "%FAILED%"=="0" goto :fail

echo [4/5] Rebuild Windows Release DLL, compare SHA-256, and verify Godot 4.7.2 native runtime
call tools\verify_native_release_freshness.bat >>"%LOG%" 2>&1
set "NATIVE_EXIT=%ERRORLEVEL%"
>>"%LOG%" echo NATIVE_RELEASE_AND_RUNTIME_EXIT_CODE=%NATIVE_EXIT%
if not "%NATIVE_EXIT%"=="0" goto :fail

echo [5/5] Record remaining workspace formatting baseline (classification only)
call Log\verify_keeper_format_scope.bat >>"%LOG%" 2>&1
set "SCOPE_EXIT=%ERRORLEVEL%"
>>"%LOG%" echo EXISTING_KEEPER_SCOPE_VERIFY_EXIT_CODE=%SCOPE_EXIT%
if not "%SCOPE_EXIT%"=="0" goto :fail

>>"%LOG%" echo RESULT=BATCH_01_PASS
>>"%LOG%" echo EXIT_CODE=0
echo [PASS] Batch 01 formatting, focused regressions, Release DLL and Godot runtime.
echo LOG=%LOG%
exit /b 0

:TEST_MODULE
set "MODULE=%~1"
echo [TEST] %MODULE%
>>"%LOG%" echo [TEST] cargo test --manifest-path "%CORE%" --features match-logs --lib "%MODULE%::" -- --test-threads=8
cargo test --manifest-path "%CORE%" --features match-logs --lib "%MODULE%::" -- --test-threads=8 >>"%LOG%" 2>&1
set "TEST_EXIT=%ERRORLEVEL%"
>>"%LOG%" echo MODULE_%MODULE%_EXIT_CODE=%TEST_EXIT%
if not "%TEST_EXIT%"=="0" set "FAILED=1"
exit /b 0

:fail
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" set "RC=1"
>>"%LOG%" echo RESULT=BATCH_01_FAIL
>>"%LOG%" echo FAILED_FLAG=%FAILED%
>>"%LOG%" echo EXIT_CODE=%RC%
echo [FAIL] Batch 01 stopped. Review the log before proceeding.
echo LOG=%LOG%
exit /b %RC%

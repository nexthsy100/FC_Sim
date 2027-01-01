@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 exit /b 2

for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=manual"
set "LOG=%~dp0fix_keeper_format_scope_%STAMP%.txt"

set "RELEASE=vendor\open-football\src\core\src\match\engine\player\strategies\goalkeepers\states\shared\release.rs"
set "SKILL=vendor\open-football\src\core\src\match\engine\player\strategies\shared\players\ops\skill\goalkeeper_skill.rs"
set "MOTION_TESTS=vendor\open-football\src\core\src\match\engine\tests\keeper_motion_tests.rs"
set "RELEASE_TESTS=vendor\open-football\src\core\src\match\engine\tests\keeper_release_tests.rs"
set "SAVE_TESTS=vendor\open-football\src\core\src\match\engine\tests\keeper_save_contact_tests.rs"
set "MOTION_RESULT=vendor\open-football\src\core\src\match\result\keeper_motion.rs"
set "KEEPER_BODY=vendor\open-football\src\core\src\match\engine\ball\ball\contest\body.rs"
set "KEEPER_SAVE=vendor\open-football\src\core\src\match\engine\ball\ball\contest\save.rs"
set "KEEPER_BALL=vendor\open-football\src\core\src\match\engine\ball\ball\mod.rs"
set "KEEPER_CREDIT=vendor\open-football\src\core\src\match\engine\engine\resolve\save_credit.rs"
set "KEEPER_STATE=vendor\open-football\src\core\src\match\engine\player\state.rs"
set "KEEPER_PLAYER=vendor\open-football\src\core\src\match\engine\player\player.rs"
set "KEEPER_SET_PIECE=vendor\open-football\src\core\src\match\engine\engine\resolve\set_piece.rs"

> "%LOG%" echo ============================================================
>> "%LOG%" echo FC_Sim Keeper Scoped Formatting and Regression
>> "%LOG%" echo DATE=%DATE% %TIME%
>> "%LOG%" echo REPO=%CD%
>> "%LOG%" echo BRANCH:
git branch --show-current >> "%LOG%" 2>&1
>> "%LOG%" echo HEAD:
git rev-parse HEAD >> "%LOG%" 2>&1

echo [1/5] Verify Rust formatter
where rustfmt >> "%LOG%" 2>&1
if errorlevel 1 goto :fail
rustfmt --version >> "%LOG%" 2>&1
rustc -Vv >> "%LOG%" 2>&1

echo [2/5] Format all six audited keeper files with confirmed formatter diffs
rustfmt --edition 2024 "%RELEASE%" "%SKILL%" "%MOTION_TESTS%" "%RELEASE_TESTS%" "%SAVE_TESTS%" "%MOTION_RESULT%" "%KEEPER_BODY%" "%KEEPER_SAVE%" "%KEEPER_BALL%" "%KEEPER_CREDIT%" "%KEEPER_STATE%" "%KEEPER_PLAYER%" "%KEEPER_SET_PIECE%" >> "%LOG%" 2>&1
if errorlevel 1 goto :fail
>> "%LOG%" echo TARGETED_FORMAT=PASS

echo [3/5] Verify keeper scope and classify workspace-wide formatting baseline
call Log\verify_keeper_format_scope.bat >> "%LOG%" 2>&1
set "SCOPE_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo FORMAT_SCOPE_SCRIPT_EXIT_CODE=%SCOPE_EXIT%
if not "%SCOPE_EXIT%"=="0" goto :fail

echo [4/5] Run all 12 keeper regression modules
call Log\verify_keeper_regression.bat >> "%LOG%" 2>&1
set "REGRESSION_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo REGRESSION_SCRIPT_EXIT_CODE=%REGRESSION_EXIT%
if not "%REGRESSION_EXIT%"=="0" goto :fail

echo [5/5] Rebuild latest Windows RELEASE DLL and verify Godot 4.7.2 runtime
call tools\verify_native_release_freshness.bat >> "%LOG%" 2>&1
set "NATIVE_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo NATIVE_FRESHNESS_EXIT_CODE=%NATIVE_EXIT%
if not "%NATIVE_EXIT%"=="0" goto :fail

>> "%LOG%" echo RESULT=KEEPER_FORMAT_12_MODULE_REGRESSION_AND_NATIVE_RUNTIME_PASS
>> "%LOG%" echo EXIT_CODE=0
echo [PASS] Keeper scope, all 12 regression modules, and native Release runtime passed.
echo LOG=%LOG%
exit /b 0

:fail
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" set "RC=1"
>> "%LOG%" echo RESULT=FAIL
>> "%LOG%" echo EXIT_CODE=%RC%
echo [FAIL] Keeper formatting, regression, or native verification failed. EXIT_CODE=%RC%
echo LOG=%LOG%
exit /b %RC%

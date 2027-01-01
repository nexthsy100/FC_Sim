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

> "%LOG%" echo ============================================================
>> "%LOG%" echo FC_Sim Keeper Scoped Formatting and Regression
>> "%LOG%" echo DATE=%DATE% %TIME%
>> "%LOG%" echo REPO=%CD%
>> "%LOG%" echo BRANCH:
git branch --show-current >> "%LOG%" 2>&1
>> "%LOG%" echo HEAD:
git rev-parse HEAD >> "%LOG%" 2>&1

echo [1/4] Verify Rust formatter
where rustfmt >> "%LOG%" 2>&1
if errorlevel 1 goto :fail
rustfmt --version >> "%LOG%" 2>&1
rustc -Vv >> "%LOG%" 2>&1

echo [2/4] Format only files with confirmed keeper-scope diffs
rustfmt --edition 2024 "%SKILL%" "%MOTION_TESTS%" "%RELEASE_TESTS%" "%SAVE_TESTS%" >> "%LOG%" 2>&1
if errorlevel 1 goto :fail
>> "%LOG%" echo TARGETED_FORMAT=PASS

echo [3/4] Check all six keeper-related files
rustfmt --check --edition 2024 "%RELEASE%" "%SKILL%" "%MOTION_TESTS%" "%RELEASE_TESTS%" "%SAVE_TESTS%" "%MOTION_RESULT%" >> "%LOG%" 2>&1
if errorlevel 1 goto :fail
>> "%LOG%" echo KEEPER_FORMAT_CHECK=PASS

echo [4/4] Run all 12 keeper regression modules
call Log\verify_keeper_regression.bat >> "%LOG%" 2>&1
set "REGRESSION_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo REGRESSION_SCRIPT_EXIT_CODE=%REGRESSION_EXIT%
if not "%REGRESSION_EXIT%"=="0" goto :fail

>> "%LOG%" echo RESULT=SCOPED_FORMAT_AND_12_MODULE_REGRESSION_PASS
>> "%LOG%" echo EXIT_CODE=0
echo [PASS] Scoped keeper formatting and all 12 regression modules passed.
echo LOG=%LOG%
exit /b 0

:fail
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" set "RC=1"
>> "%LOG%" echo RESULT=FAIL
>> "%LOG%" echo EXIT_CODE=%RC%
echo [FAIL] Keeper scoped formatting or regression failed. EXIT_CODE=%RC%
echo LOG=%LOG%
exit /b %RC%

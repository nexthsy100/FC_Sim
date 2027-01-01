@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 exit /b 1

set "LOG=%~dp0fix_keeper_format_scope.txt"
set "CORE=vendor\open-football\src\core"
set "KEEPER=vendor\open-football\src\core\src\match\engine\player\strategies\goalkeepers\states\shared\goal_kick.rs"
set "TEST=vendor\open-football\src\core\src\match\engine\tests\goal_kick_tests.rs"

> "%LOG%" echo [1/4] Repository and toolchain
>> "%LOG%" echo DATE=%DATE% %TIME%
where rustfmt >> "%LOG%" 2>&1
if errorlevel 1 goto :fail
rustfmt --version >> "%LOG%" 2>&1

>> "%LOG%" echo [2/4] Format only the two goalkeeper-scope files
rustfmt --edition 2024 "%KEEPER%" "%TEST%" >> "%LOG%" 2>&1
if errorlevel 1 goto :fail

>> "%LOG%" echo [3/4] Verify the two formatted files
rustfmt --check --edition 2024 "%KEEPER%" "%TEST%" >> "%LOG%" 2>&1
if errorlevel 1 goto :fail

>> "%LOG%" echo [4/4] Run all 12 goalkeeper regression modules
call Log\verify_keeper_regression.bat
set "REGRESSION_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo REGRESSION_SCRIPT_EXIT_CODE=%REGRESSION_EXIT%
if not "%REGRESSION_EXIT%"=="0" goto :fail

>> "%LOG%" echo RESULT=SCOPED_FORMAT_AND_REGRESSION_PASS
echo RESULT=SCOPED_FORMAT_AND_REGRESSION_PASS
echo LOG=%LOG%
exit /b 0

:fail
set "RC=%ERRORLEVEL%"
>> "%LOG%" echo RESULT=FAIL
>> "%LOG%" echo EXIT_CODE=%RC%
echo RESULT=FAIL
echo EXIT_CODE=%RC%
echo LOG=%LOG%
exit /b %RC%

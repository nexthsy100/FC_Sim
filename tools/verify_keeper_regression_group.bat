@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=PROJECT_ROOT EXIT_CODE=1 CAUSE=Cannot enter project root.
    exit /b 1
)

set "STAGE=BRANCH_CHECK"
set "LOG=Log\keeper_regression_group.txt"
if not exist "Log" mkdir "Log"
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="main" (
    set "EXIT_CODE=2"
    set "CAUSE=Expected branch main but found %CURRENT_BRANCH%."
    goto :fail
)

> "%LOG%" echo ===== FC_Sim Keeper Regression Group =====
>> "%LOG%" echo Branch: %CURRENT_BRANCH%
>> "%LOG%" echo Started: %DATE% %TIME%
>> "%LOG%" echo Command: cargo test --manifest-path vendor\open-football\src\core\Cargo.toml --features match-logs keeper_
>> "%LOG%" echo Test scheduling: Cargo default parallel execution

echo [1/3] Branch check: PASS (%CURRENT_BRANCH%)
echo [2/3] Running keeper-related tests in parallel. Live output and log: %LOG%
set "STAGE=KEEPER_CARGO_TEST"
rem Keep this command identical to the GitHub Actions keeper regression step.
rem Cargo's default test scheduling runs independent tests in parallel.
cmd /d /c "cargo test --manifest-path vendor\open-football\src\core\Cargo.toml --features match-logs keeper_ >> %LOG% 2>&1"
set "EXIT_CODE=%ERRORLEVEL%"
type "%LOG%"
if not "%EXIT_CODE%"=="0" (
    set "CAUSE=Cargo keeper test group failed."
    goto :fail
)

set "STAGE=RESULT_CHECK"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content '%LOG%' -Raw; $m = [regex]::Matches($s, 'test result: (ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;'); if ($m.Count -eq 0) { Write-Error 'No completed Cargo test summary found.'; exit 3 }; $passed = 0; $failed = 0; $ignored = 0; foreach ($x in $m) { $passed += [int]$x.Groups[2].Value; $failed += [int]$x.Groups[3].Value; $ignored += [int]$x.Groups[4].Value }; if ($passed -eq 0) { Write-Error 'Keeper filter matched no executed tests.'; exit 4 }; if ($failed -ne 0 -or $s -match 'test result: FAILED\.') { Write-Error 'One or more keeper tests failed.'; exit 5 }; Write-Host ('Keeper group result: passed={0} failed={1} ignored={2} summaries={3}' -f $passed, $failed, $ignored, $m.Count)"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
    set "CAUSE=Test summary validation failed."
    goto :fail
)

echo [3/3] Keeper regression group: PASS
echo Log: %CD%\%LOG%
exit /b 0

:fail
echo.
echo ===== VERIFICATION FAILED =====
echo STAGE=%STAGE%
echo EXIT_CODE=%EXIT_CODE%
echo CAUSE=%CAUSE%
echo ----- LOG TAIL (last 40 lines) -----
if exist "%LOG%" powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 40"
echo ----- END LOG TAIL -----
echo Full log: %CD%\%LOG%
exit /b %EXIT_CODE%

@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=PROJECT_ROOT EXIT_CODE=1 CAUSE=Cannot enter project root.
    exit /b 1
)

set "STAGE=BRANCH_CHECK"
set "LOG=Log\corner_shot_regression.txt"
if not exist "Log" mkdir "Log"
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" (
    set "EXIT_CODE=2"
    set "CAUSE=Expected branch balance/match-balance but found %CURRENT_BRANCH%."
    goto :fail
)

> "%LOG%" echo ===== FC_Sim Corner Shot Regression =====
>> "%LOG%" echo Branch: %CURRENT_BRANCH%
>> "%LOG%" echo Started: %DATE% %TIME%
>> "%LOG%" echo Command: cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --lib corners_bring_shots_without_the_keeper_owning_the_box -- --test-threads=1 --nocapture

echo [1/3] Branch check: PASS (%CURRENT_BRANCH%)
echo [2/3] Running corner shot regression. Output will be saved to %LOG%
set "STAGE=CORNER_CARGO_TEST"
rem Run through cmd so native cargo/rustc output is captured without PowerShell
rem converting stderr into NativeCommandError records.
cmd /d /c "cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --lib corners_bring_shots_without_the_keeper_owning_the_box -- --test-threads=1 --nocapture >> %LOG% 2>&1"
set "EXIT_CODE=%ERRORLEVEL%"
>> "%LOG%" echo.
>> "%LOG%" echo CARGO_EXIT_CODE=%EXIT_CODE%
type "%LOG%"
if not "%EXIT_CODE%"=="0" (
    set "CAUSE=Cargo corner shot regression test failed."
    goto :fail
)

set "STAGE=RESULT_CHECK"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content '%LOG%' -Raw; if ($s -notmatch 'test result: ok\.') { Write-Error 'Cargo summary missing or not successful.'; exit 3 }; if ($s -match 'running 0 tests') { Write-Error 'Unexpected zero-test run detected.'; exit 4 }; $m = [regex]::Matches($s, 'test result: ok\. (\d+) passed; (\d+) failed; (\d+) ignored;'); if ($m.Count -eq 0) { Write-Error 'No completed test summary found.'; exit 5 }; $last = $m[$m.Count-1]; Write-Host ('Corner regression result: passed={0} failed={1} ignored={2}' -f $last.Groups[1].Value, $last.Groups[2].Value, $last.Groups[3].Value)"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
    set "CAUSE=Test summary validation failed."
    goto :fail
)

echo [3/3] Corner shot regression: PASS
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

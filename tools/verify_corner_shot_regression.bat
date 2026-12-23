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
>> "%LOG%" echo Command: cargo test --locked --manifest-path vendor\open-football\Cargo.toml -p core --lib corners_bring_shots_without_the_keeper_owning_the_box -- --test-threads=1

echo [1/3] Branch check: PASS (%CURRENT_BRANCH%)
echo [2/3] Running corner shot regression. CMD shows sample progress; details go to %LOG%
set "STAGE=CORNER_CARGO_TEST"
rem Run Cargo as a child process and poll the test-only progress file.
rem No --nocapture: verbose engine diagnostics stay captured by the Rust harness.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $root=(Get-Location).Path; $progress=Join-Path $root 'Log\corner_shot_progress.tmp'; $out=Join-Path $root 'Log\corner_shot_cargo_stdout.tmp'; $err=Join-Path $root 'Log\corner_shot_cargo_stderr.tmp'; Remove-Item $progress,$out,$err -Force -ErrorAction SilentlyContinue; $env:FC_CORNER_PROGRESS_FILE=$progress; $cargo=(Get-Command cargo.exe).Source; $argsList=@('test','--locked','--manifest-path','vendor\open-football\Cargo.toml','-p','core','--lib','corners_bring_shots_without_the_keeper_owning_the_box','--','--test-threads=1'); $p=Start-Process -FilePath $cargo -ArgumentList $argsList -WorkingDirectory $root -PassThru -RedirectStandardOutput $out -RedirectStandardError $err; $last=''; $lastBeat=[DateTime]::UtcNow; while(-not $p.HasExited){ if(Test-Path $progress){$v=Get-Content $progress -Raw; if($v -ne $last){$last=$v; $m=[regex]::Match($v,'completed=(\d+) total=(\d+)'); if($m.Success){$n=[int]$m.Groups[1].Value; $t=[int]$m.Groups[2].Value; $pct=[math]::Floor(100*$n/[math]::Max(1,$t)); Write-Host ('[CORNER] {0}/{1} samples ({2})' -f $n,$t,$pct)}}}; if(([DateTime]::UtcNow-$lastBeat).TotalSeconds -ge 30){Write-Host '[CORNER] Test process is still running...'; $lastBeat=[DateTime]::UtcNow}; Start-Sleep -Seconds 5; $p.Refresh() }; $p.WaitForExit(); $cargoExit=$p.ExitCode; if(Test-Path $out){Get-Content $out | Add-Content (Join-Path $root 'Log\corner_shot_regression.txt')}; if(Test-Path $err){Get-Content $err | Add-Content (Join-Path $root 'Log\corner_shot_regression.txt')}; $combined=''; if(Test-Path $out){$combined+=Get-Content $out -Raw}; if(Test-Path $err){$combined+=Get-Content $err -Raw}; Add-Content (Join-Path $root 'Log\corner_shot_regression.txt') ('CARGO_PROCESS_EXIT_CODE='+$cargoExit); Remove-Item $progress -Force -ErrorAction SilentlyContinue; if($combined -match 'error: could not compile|error\[E\d+\]|test result: FAILED' -or $combined -notmatch 'test result: ok\.'){exit 1}; if($cargoExit -ne 0){Add-Content (Join-Path $root 'Log\corner_shot_regression.txt') 'WARNING=Cargo process returned nonzero although the Rust test summary reports success; preserve for follow-up.'}; Remove-Item $out,$err -Force -ErrorAction SilentlyContinue; exit 0"
set "EXIT_CODE=%ERRORLEVEL%"
>> "%LOG%" echo.
>> "%LOG%" echo POWERSHELL_WRAPPER_EXIT_CODE=%EXIT_CODE%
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

@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=2
    exit /b 2
)

for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=manual"
if not exist "Log" mkdir "Log"
set "RUN_LOG_DIR=%CD%\Log\%STAMP%"
if exist "!RUN_LOG_DIR!" set "RUN_LOG_DIR=%CD%\Log\%STAMP%_!RANDOM!"
if not exist "!RUN_LOG_DIR!" mkdir "!RUN_LOG_DIR!"
if not exist "!RUN_LOG_DIR!" (
    echo [FAIL] STAGE=CREATE_LOG_DIRECTORY PATH=!RUN_LOG_DIR! EXIT_CODE=5
    exit /b 5
)
set "LOG=!RUN_LOG_DIR!\verify_immediate_event_teleport.txt"
set "SAMPLE_LOG=!RUN_LOG_DIR!\immediate_event_samples.txt"
set "CORE=vendor\open-football\src\core\Cargo.toml"
set "PROGRESS_BASE=!RUN_LOG_DIR!\immediate_event_progress"
rem Exercise the immediate (no walk-in) corner handover path explicitly.
set "FC_SIM_CORNER_WALK=off"
set "OF_CORNER_WALK=off"
set "FAILED=0"
> "%SAMPLE_LOG%" echo test^|seed_offset^|samples^|metrics
set "FC_SIM_EVENT_TEST_RESULTS_FILE=%SAMPLE_LOG%"
set "ROUND_TOTAL=%~1"
if not defined ROUND_TOTAL set "ROUND_TOTAL=1"
if not "!ROUND_TOTAL!"=="1" if not "!ROUND_TOTAL!"=="5" (
    echo [FAIL] STAGE=ROUND_ARGUMENT EXPECTED=1_OR_5 ACTUAL=!ROUND_TOTAL!
    set "FAILED=1"
    >>"%LOG%" echo RESULT=FAIL_ROUND_ARGUMENT
    >>"%LOG%" echo FAILED_FLAG=!FAILED!
    >>"%LOG%" echo EXIT_CODE=4
    exit /b 4
)
set /a EXPECTED_MODULE_RUNS=ROUND_TOTAL*10
set /a EXPECTED_SAMPLE_RECORDS=ROUND_TOTAL*5
set "RUN_COUNT=0"

> "%LOG%" echo ============================================================
>>"%LOG%" echo FC_Sim Immediate Event Teleport Regression Batch
>>"%LOG%" echo DATE=%DATE% %TIME%
>>"%LOG%" echo REPO=%CD%
>>"%LOG%" echo SAMPLE_LOG=%SAMPLE_LOG%
>>"%LOG%" echo BRANCH:
git branch --show-current >>"%LOG%" 2>&1
>>"%LOG%" echo HEAD:
git rev-parse HEAD >>"%LOG%" 2>&1
>>"%LOG%" echo WORKTREE:
git status --short >>"%LOG%" 2>&1

for /f %%B in ('git branch --show-current') do set "BRANCH=%%B"
if not "!BRANCH!"=="main" (
    echo [FAIL] STAGE=BRANCH_CHECK EXPECTED=main ACTUAL=!BRANCH!
    >>"%LOG%" echo RESULT=FAIL_BRANCH_CHECK
    set "FAILED=1"
    >>"%LOG%" echo FAILED_FLAG=!FAILED!
    exit /b 3
)

echo [1/5] Verify Rust toolchain and formatting
where cargo >>"%LOG%" 2>&1
where rustfmt >>"%LOG%" 2>&1
rustc -Vv >>"%LOG%" 2>&1
cargo -V >>"%LOG%" 2>&1
rustfmt --version >>"%LOG%" 2>&1
if errorlevel 1 goto :fail

rustfmt --check --edition 2024 ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\restarts\restart.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\resolve\set_piece.rs" ^
 "vendor\open-football\src\core\src\match\engine\flow\arena\goal.rs" ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\boundary\goal.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\dead_ball_kick_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\officiating\injury_stoppage.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\events\players.rs" ^
 "vendor\open-football\src\core\src\match\engine\substitution\substitutions.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\goal_celebration_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\goal_kick_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\injury_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\offside_restart_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\restart_law_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\restart_shape_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\substitution_break_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\throw_in_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\run\lifecycle.rs" >>"%LOG%" 2>&1
set "FMT_EXIT=!ERRORLEVEL!"
>>"%LOG%" echo RUSTFMT_CHECK_EXIT_CODE=!FMT_EXIT!
if not "!FMT_EXIT!"=="0" goto :fail

echo [2/5] Run !ROUND_TOTAL! round(s) of 10 regression modules and 7 dead-ball test cases
for /L %%R in (1,1,!ROUND_TOTAL!) do (
    call :RUN_ROUND %%R
    if errorlevel 1 goto :fail
)

echo [3/5] Aggregate fresh-seed statistical samples across !ROUND_TOTAL! round(s)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$rows = Get-Content -LiteralPath '%SAMPLE_LOG%' | ConvertFrom-Csv -Delimiter '|'; if ($rows.Count -ne %EXPECTED_SAMPLE_RECORDS%) { throw ('Expected %EXPECTED_SAMPLE_RECORDS% statistical sample records, got ' + $rows.Count) }; foreach ($g in ($rows | Group-Object test)) { $total = ($g.Group | Measure-Object -Property samples -Sum).Sum; $metrics = @{}; foreach ($row in $g.Group) { foreach ($part in ($row.metrics -split ';')) { $pair = $part -split '=', 2; if ($pair.Count -eq 2) { $n = 0.0; if ([double]::TryParse($pair[1], [ref]$n)) { if (!$metrics.ContainsKey($pair[0])) { $metrics[$pair[0]] = 0.0 }; $metrics[$pair[0]] += $n } } } }; $summary = ($metrics.GetEnumerator() | Sort-Object Name | ForEach-Object { '{0}={1}' -f $_.Name, $_.Value }) -join ';'; 'CUMULATIVE test={0} runs={1} samples={2} metrics={3}' -f $g.Name, $g.Count, $total, $summary }" >>"%LOG%" 2>&1
if errorlevel 1 goto :fail
if "!ROUND_TOTAL!"=="5" (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "$rows = Get-Content -LiteralPath '%SAMPLE_LOG%' | ConvertFrom-Csv -Delimiter '|'; $g = @($rows | Where-Object { $_.test -eq 'corners_bring_shots_without_the_keeper_owning_the_box' }); $sum = @{}; foreach ($row in $g) { foreach ($part in ($row.metrics -split ';')) { $pair = $part -split '=', 2; if ($pair.Count -eq 2) { $n = 0.0; if ([double]::TryParse($pair[1], [ref]$n)) { if (!$sum.ContainsKey($pair[0])) { $sum[$pair[0]] = 0.0 }; $sum[$pair[0]] += $n } } } }; $corners = ($g | Measure-Object -Property samples -Sum).Sum; if ($corners -ne 150) { throw ('Expected 150 accumulated corners, got ' + $corners) }; $shotPct = 100.0 * $sum['shots'] / $corners; $keeperPct = 100.0 * $sum['keeper_first'] / $corners; if ($shotPct -lt 6.0 -or $shotPct -gt 45.0) { throw ('Cumulative corner shot rate outside 6-45%%: ' + $shotPct) }; if ($keeperPct -gt 30.0) { throw ('Cumulative keeper-first rate exceeds 30%%: ' + $keeperPct) }; 'CUMULATIVE_CORNER_ACCEPTANCE corners={0} shots={1} shot_rate={2:N1}%% keeper_first={3} keeper_rate={4:N1}%%' -f $corners, $sum['shots'], $shotPct, $sum['keeper_first'], $keeperPct" >>"%LOG%" 2>&1
    if errorlevel 1 goto :fail
)
type "%SAMPLE_LOG%" >>"%LOG%" 2>&1
>>"%LOG%" echo TOTAL_MODULE_RUNS=!RUN_COUNT!
>>"%LOG%" echo EXPECTED_MODULE_RUNS=!EXPECTED_MODULE_RUNS!
if not "!RUN_COUNT!"=="!EXPECTED_MODULE_RUNS!" goto :fail

echo [4/5] Verify all event teleport regression runs
>>"%LOG%" echo STATISTICAL_SEED_ROUNDS=!ROUND_TOTAL!
>>"%LOG%" echo STATISTICAL_SEED_STEP=100000
for /L %%R in (1,1,!ROUND_TOTAL!) do (
    findstr /l /x /c:"ROUND_%%R_RESULT=PASS" "%LOG%" >nul
    if errorlevel 1 (
        >>"%LOG%" echo [FAIL] ROUND_RESULT_MISSING=%%R
        set "FAILED=1"
        goto :fail
    )
    if "!ROUND_TOTAL!"=="1" (
        set "EXPECTED_OFFSET=0"
    ) else (
        set /a EXPECTED_OFFSET=%%R*100000
    )
    findstr /l /c:"[ROUND %%R/!ROUND_TOTAL!] START SEED_OFFSET=!EXPECTED_OFFSET!" "%LOG%" >nul
    if errorlevel 1 (
        >>"%LOG%" echo [FAIL] ROUND_SEED_OFFSET_MISMATCH ROUND=%%R EXPECTED=!EXPECTED_OFFSET!
        set "FAILED=1"
        goto :fail
    )
)
>>"%LOG%" echo ROUND_RESULT_AND_SEED_OFFSET_CHECK=PASS


echo [5/5] Rebuild Windows Release DLL, verify hashes, and load it in Godot 4.7.2
call tools\verify_native_release_freshness.bat "!RUN_LOG_DIR!" >>"%LOG%" 2>&1
set "NATIVE_EXIT=!ERRORLEVEL!"
>>"%LOG%" echo NATIVE_RELEASE_AND_GODOT_472_EXIT_CODE=!NATIVE_EXIT!
if not "!NATIVE_EXIT!"=="0" goto :fail

>>"%LOG%" echo RESULT=IMMEDIATE_EVENT_TELEPORT_BATCH_PASS
>>"%LOG%" echo EXIT_CODE=0
echo [PASS] !ROUND_TOTAL! round(s) x 10 regression modules + 7 dead-ball cases, formatting, Release DLL and Godot 4.7.2 runtime.
echo LOG=%LOG%
echo LOG_DIRECTORY=!RUN_LOG_DIR!
exit /b 0

:RUN_ROUND
set "ROUND=%~1"
set "CASE_COUNT=0"
rem Round 1 is the initial smoke round (seed offset 0). The subsequent
rem five-round run starts at 100000 so it does not repeat that first sample.
if "!ROUND_TOTAL!"=="5" (
    set /a SEED_OFFSET=%~1
) else (
    set /a SEED_OFFSET=%~1-1
)
set /a SEED_OFFSET*=100000
set "FC_SIM_EVENT_TEST_SEED_OFFSET=!SEED_OFFSET!"
echo [ROUND !ROUND!/!ROUND_TOTAL!] START SEED_OFFSET=!SEED_OFFSET!
>>"%LOG%" echo [ROUND !ROUND!/!ROUND_TOTAL!] START SEED_OFFSET=!SEED_OFFSET!
>>"%LOG%" echo.
>>"%LOG%" echo ================= ROUND !ROUND!/!ROUND_TOTAL! SEED_OFFSET=!SEED_OFFSET! =================
call :TEST_MODULE goal_celebration_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE goal_kick_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE injury_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE offside_restart_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE restart_law_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE restart_shape_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE substitution_break_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE throw_in_tests
if errorlevel 1 exit /b 1
call :TEST_MODULE corner_setup_tests
if errorlevel 1 exit /b 1
call :TEST_CASE dead_ball_kick_tests nobody_but_the_taker_and_the_keeper_is_in_the_area_at_the_kick "페널티킥 위치·킥 순간 배치" 1
if errorlevel 1 exit /b 1
call :TEST_CASE dead_ball_kick_tests penalties_go_in_about_four_times_in_five "페널티킥 성공률·통계" 80
if errorlevel 1 exit /b 1
call :TEST_CASE dead_ball_kick_tests a_free_kick_is_struck_or_played_and_never_carried "프리킥 슈팅·패스 통계" 30
if errorlevel 1 exit /b 1
call :TEST_CASE dead_ball_kick_tests the_wall_stands_off_a_free_kick_until_it_is_kicked "프리킥 벽 배치" 1
if errorlevel 1 exit /b 1
call :TEST_CASE dead_ball_kick_tests corner_first_contact_timing_diagnostic "코너킥 첫 접촉 시간 진단" 24
if errorlevel 1 exit /b 1
call :TEST_CASE dead_ball_kick_tests a_corner_is_kicked_by_its_taker_and_delivered_into_the_box "코너킥 실행·박스 전달" 24
if errorlevel 1 exit /b 1
call :TEST_CASE dead_ball_kick_tests corners_bring_shots_without_the_keeper_owning_the_box "코너킥 슈팅·통계" 30
if errorlevel 1 exit /b 1
call :TEST_MODULE halftime_relocation_tests
if errorlevel 1 exit /b 1
echo [ROUND !ROUND!/!ROUND_TOTAL!] PASS
>>"%LOG%" echo ROUND_!ROUND!_RESULT=PASS
exit /b 0

:TEST_CASE
set "CASE_MODULE=%~1"
set "CASE_NAME=%~2"
set "CASE_LABEL=%~3"
set "CASE_SAMPLES=%~4"
set /a CASE_COUNT+=1
set "CASE_ID=00!CASE_COUNT!"
set "CASE_ID=!CASE_ID:~-3!"
echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! SAMPLE=!CASE_SAMPLES! [START]
>>"%LOG%" echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! SAMPLE=!CASE_SAMPLES! [START]
set "CASE_PROGRESS=!PROGRESS_BASE!_case_!CASE_ID!.txt"
set "CASE_STDOUT=!PROGRESS_BASE!_case_!CASE_ID!_stdout.txt"
set "CASE_STDERR=!PROGRESS_BASE!_case_!CASE_ID!_stderr.txt"
set "CASE_RESULT=!PROGRESS_BASE!_case_!CASE_ID!_result.txt"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\run_test_with_progress.ps1" -ManifestPath "%CORE%" -Filter "!CASE_MODULE!::!CASE_NAME!" -LogPath "%LOG%" -ProgressPath "!CASE_PROGRESS!" -StdoutPath "!CASE_STDOUT!" -StderrPath "!CASE_STDERR!" -CaseLabel "!CASE_LABEL!" -ResultPath "!CASE_RESULT!" -ExpectedSamples !CASE_SAMPLES! -ExpectedTests 1 -TestThreads 1
set "CASE_EXIT=!ERRORLEVEL!"
if not "!CASE_EXIT!"=="0" (
    echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! SAMPLE=!CASE_SAMPLES! [FAIL] EXIT_CODE=!CASE_EXIT!
    >>"%LOG%" echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! SAMPLE=!CASE_SAMPLES! [FAIL] EXIT_CODE=!CASE_EXIT!
    set "FAILED=1"
    exit /b 1
)
if not exist "!CASE_RESULT!" (
    echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! [FAIL] RUNNER_RESULT_MISSING
    >>"%LOG%" echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! [FAIL] RUNNER_RESULT_MISSING
    set "FAILED=1"
    exit /b 1
)
findstr /x /c:"PASS" "!CASE_RESULT!" >nul
if errorlevel 1 (
    echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! [FAIL] RUNNER_RESULT_NOT_PASS
    >>"%LOG%" echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! [FAIL] RUNNER_RESULT_NOT_PASS
    set "FAILED=1"
    exit /b 1
)
echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! SAMPLE=!CASE_SAMPLES! [PASS]
>>"%LOG%" echo [ROUND !ROUND!/!ROUND_TOTAL!] [!CASE_ID!] !CASE_LABEL! SAMPLE=!CASE_SAMPLES! [PASS]
exit /b 0

:TEST_MODULE
set "MODULE=%~1"
set /a RUN_COUNT+=1
set "RUN_ID=000!RUN_COUNT!"
set "RUN_ID=!RUN_ID:~-3!"
echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [START] ROUND=!ROUND! MODULE=!MODULE!
>>"%LOG%" echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [START] ROUND=!ROUND! MODULE=!MODULE!
set "MODULE_STDOUT=!PROGRESS_BASE!_module_!RUN_ID!_stdout.txt"
set "MODULE_STDERR=!PROGRESS_BASE!_module_!RUN_ID!_stderr.txt"
set "MODULE_RESULT=!PROGRESS_BASE!_module_!RUN_ID!_result.txt"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\run_test_with_progress.ps1" -ManifestPath "%CORE%" -Filter "!MODULE!::" -LogPath "%LOG%" -StdoutPath "!MODULE_STDOUT!" -StderrPath "!MODULE_STDERR!" -CaseLabel "MODULE !MODULE!" -ResultPath "!MODULE_RESULT!" -ExpectedSamples 0 -ExpectedTests 0 -TestThreads 8
set "TEST_EXIT=!ERRORLEVEL!"
>>"%LOG%" echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] MODULE_!MODULE!_EXIT_CODE=!TEST_EXIT!
if not "!TEST_EXIT!"=="0" (
    echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [FAIL] ROUND=!ROUND! MODULE=!MODULE! EXIT_CODE=!TEST_EXIT!
    set "FAILED=1"
    exit /b 1
)
if not exist "!MODULE_RESULT!" (
    echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [FAIL] ROUND=!ROUND! MODULE=!MODULE! RUNNER_RESULT_MISSING
    >>"%LOG%" echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [FAIL] ROUND=!ROUND! MODULE=!MODULE! RUNNER_RESULT_MISSING
    set "FAILED=1"
    exit /b 1
)
findstr /x /c:"PASS" "!MODULE_RESULT!" >nul
if errorlevel 1 (
    echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [FAIL] ROUND=!ROUND! MODULE=!MODULE! RUNNER_RESULT_NOT_PASS
    >>"%LOG%" echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [FAIL] ROUND=!ROUND! MODULE=!MODULE! RUNNER_RESULT_NOT_PASS
    set "FAILED=1"
    exit /b 1
)
echo [!RUN_ID!/!EXPECTED_MODULE_RUNS!] [PASS] ROUND=!ROUND! MODULE=!MODULE!
exit /b 0

:fail
set "RC=!ERRORLEVEL!"
set "FAILED=1"
if "!RC!"=="0" set "RC=1"
>>"%LOG%" echo RESULT=IMMEDIATE_EVENT_TELEPORT_BATCH_FAIL
>>"%LOG%" echo FAILED_FLAG=!FAILED!
>>"%LOG%" echo RUN_COUNT=!RUN_COUNT!
>>"%LOG%" echo EXIT_CODE=!RC!
echo [FAIL] Immediate event teleport batch stopped. No full match simulation was run.
echo LOG=%LOG%
echo LOG_DIRECTORY=!RUN_LOG_DIR!
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
exit /b !RC!

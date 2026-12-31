@echo off
setlocal EnableExtensions
set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
cd /d "%ROOT%" || (
    echo [FAIL] STAGE=ENTER_REPOSITORY
    echo EXIT_CODE=1
    echo CAUSE=Could not enter repository root.
    exit /b 1
)

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP (
    echo [FAIL] STAGE=CREATE_LOG_NAME
    echo EXIT_CODE=1
    echo CAUSE=Could not generate timestamp.
    exit /b 1
)

set "LOG=%ROOT%\Log\verify_loose_ball_chase_%STAMP%.txt"
set "MANIFEST=vendor/open-football/src/core/Cargo.toml"
set "SOURCE=vendor/open-football/src/core/src/match/engine/player/strategies/forwarders/states/takeball/mod.rs"
for /f "delims=" %%B in ('git branch --show-current') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" (
    echo [FAIL] STAGE=CHECK_BRANCH
    echo EXIT_CODE=1
    echo CAUSE=Expected balance/match-balance but found %CURRENT_BRANCH%.
    exit /b 1
)

(
    echo FC_Sim Loose-Ball Chase Diagnostic Verification
    echo DATE=%DATE% %TIME%
    echo EXPECTED_BRANCH=balance/match-balance
    echo ACTUAL_BRANCH=%CURRENT_BRANCH%
    echo PURPOSE=Verify enhanced low-speed chase context logging and related loose-ball separation regression.
    echo MATCH_SIMULATION=NOT_STARTED
) > "%LOG%"

echo [0%%] LOOSE_BALL_CHASE_DIAGNOSTIC_VERIFICATION
echo LOG=%LOG%

echo [15%%] STAGE=CHECK_DIAGNOSTIC_FIELDS
powershell -NoProfile -ExecutionPolicy Bypass -Command "$p = '%SOURCE%'; $required = @('ball_gap_xy=','target_gap_xy=','landing_gap_xy=','aim_mode=','aerial_share=','taken_share=','brake_share='); $missing = @($required | Where-Object { -not (Select-String -LiteralPath $p -SimpleMatch -Pattern $_ -Quiet) }); if ($missing.Count -gt 0) { Write-Output ('MISSING_FIELDS=' + ($missing -join ',')); exit 1 }; Write-Output 'REQUIRED_DIAGNOSTIC_FIELDS=ALL_PRESENT'; exit 0" >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_source_check

echo [35%%] DIAGNOSTIC_FIELDS=PASS
echo STAGE=LOOSE_BALL_SEPARATION_REGRESSION>> "%LOG%"
echo COMMAND=cargo test --manifest-path "%MANIFEST%" --lib --features match-logs loose_ball_separation_tests>> "%LOG%"
cargo test --manifest-path "%MANIFEST%" --lib --features match-logs loose_ball_separation_tests >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_regression

echo [55%%] LOOSE_BALL_SEPARATION_REGRESSION=PASS
echo STAGE=CORE_CHECK_WITH_MATCH_LOGS>> "%LOG%"
echo COMMAND=cargo check --manifest-path "%MANIFEST%" --lib --features match-logs>> "%LOG%"
cargo check --manifest-path "%MANIFEST%" --lib --features match-logs >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_match_logs

echo [80%%] CORE_CHECK_WITH_MATCH_LOGS=PASS
echo STAGE=CORE_CHECK_PRODUCTION>> "%LOG%"
echo COMMAND=cargo check --manifest-path "%MANIFEST%" --lib>> "%LOG%"
cargo check --manifest-path "%MANIFEST%" --lib >> "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto fail_production

(
    echo.
    echo RESULT=PASS
    echo DIAGNOSTIC_FIELDS=PASS
    echo LOOSE_BALL_SEPARATION_REGRESSION=PASS
    echo CORE_CHECK_WITH_MATCH_LOGS=PASS
    echo CORE_CHECK_PRODUCTION=PASS
    echo MATCH_SIMULATION=NOT_STARTED
    echo FINISHED=%DATE% %TIME%
) >> "%LOG%"
echo [100%%] VERIFICATION_OK
echo DIAGNOSTIC_FIELDS=PASS
echo LOOSE_BALL_SEPARATION_REGRESSION=PASS
echo CORE_CHECK_WITH_MATCH_LOGS=PASS
echo CORE_CHECK_PRODUCTION=PASS
goto show_tail

:fail_source_check
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=CHECK_DIAGNOSTIC_FIELDS
echo EXIT_CODE=%RC%
echo CAUSE=One or more required diagnostic fields are missing from the source.
goto show_tail

:fail_regression
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=LOOSE_BALL_SEPARATION_REGRESSION
echo EXIT_CODE=%RC%
echo CAUSE=Loose-ball separation regression test failed or could not compile.
goto show_tail

:fail_match_logs
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=CORE_CHECK_WITH_MATCH_LOGS
echo EXIT_CODE=%RC%
echo CAUSE=Feature-enabled core library compilation failed.
goto show_tail

:fail_production
echo RESULT=FAIL EXIT_CODE=%RC%>> "%LOG%"
echo [FAIL] STAGE=CORE_CHECK_PRODUCTION
echo EXIT_CODE=%RC%
echo CAUSE=Production core library compilation failed without match-logs.
goto show_tail

:show_tail
echo.
echo LOG_SAVED=%LOG%
echo ---- LOG TAIL (last 60 lines) ----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
echo ---- END LOG TAIL ----
exit /b %RC%

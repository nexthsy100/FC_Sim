@echo off
setlocal EnableExtensions
cd /d "%~dp0.."

if not exist "vendor\open-football\Cargo.toml" (
    echo [ERROR] Open Football workspace was not found.
    pause
    exit /b 1
)
if not exist "native\Cargo.toml" (
    echo [ERROR] FC_Sim native manifest was not found.
    pause
    exit /b 1
)
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\dismissed_player_exclusion_verify.txt"

> "%LOG%" echo ===== Dismissed Player Exclusion Verification =====
>> "%LOG%" echo Project: %CD%
>> "%LOG%" echo Date: %DATE% %TIME%
>> "%LOG%" echo Scope: focused core regression test and native integration compile
>> "%LOG%" echo No match simulation is run.
>> "%LOG%" echo.

echo.
echo ============================================================
echo  Dismissed Player Exclusion Verification
echo ============================================================
echo [LOG] Log file created:
echo       "%LOG%"
echo [LOG] A separate live log window will show new output.
echo.

start "Dismissed Player Verification - LIVE LOG" powershell.exe -NoProfile -NoExit -Command "Write-Host 'Live verification log: %LOG%' -ForegroundColor Cyan; Get-Content -LiteralPath '%LOG%' -Wait"

>> "%LOG%" echo [1/2] START Focused regression test
echo [1/2] Focused regression test - RUNNING
echo       Log is being updated continuously in the separate window.
echo.

cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core dismissed_players_are_excluded_from_roster_join_and_spatial_grid >> "%LOG%" 2>&1
set "STAGE_EXIT=%ERRORLEVEL%"
if not "%STAGE_EXIT%"=="0" goto failed
>> "%LOG%" echo [1/2] PASS Focused regression test
echo [1/2] PASS

>> "%LOG%" echo.
>> "%LOG%" echo [2/2] START FC_Sim native integration compile
echo.
echo [2/2] FC_Sim native integration compile - RUNNING
cargo check --manifest-path "native\Cargo.toml" >> "%LOG%" 2>&1
set "STAGE_EXIT=%ERRORLEVEL%"
if not "%STAGE_EXIT%"=="0" goto failed
>> "%LOG%" echo [2/2] PASS FC_Sim native integration compile
>> "%LOG%" echo.
>> "%LOG%" echo RESULT: PASS

echo.
echo ============================================================
echo  RESULT: PASS
echo ============================================================
echo Both verification stages completed successfully.
echo Log: "%LOG%"
echo Upload Log\dismissed_player_exclusion_verify.txt for review.
pause
exit /b 0

:failed
>> "%LOG%" echo.
>> "%LOG%" echo RESULT: FAIL - exit code %STAGE_EXIT%
echo.
echo ============================================================
echo  RESULT: FAIL - exit code %STAGE_EXIT%
echo ============================================================
echo The live log window shows the error immediately.
echo Log: "%LOG%"
pause
exit /b 1

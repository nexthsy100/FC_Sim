@echo off
setlocal
cd /d "%~dp0"
if not exist "Log" mkdir "Log"
set "LOG_FILE=Log\keeper_linkage_check_latest.txt"
echo ========================================== > "%LOG_FILE%"
echo FC_Sim single-match goalkeeper linkage check >> "%LOG_FILE%"
echo ========================================== >> "%LOG_FILE%"
echo. >> "%LOG_FILE%"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=(Resolve-Path 'native\run_keeper_linkage_check.ps1').Path; $t=$null; $e=$null; [System.Management.Automation.Language.Parser]::ParseFile($p,[ref]$t,[ref]$e) | Out-Null; if ($e.Count -gt 0) { $e | ForEach-Object { Write-Output ('SYNTAX Line {0}: {1}' -f $_.Extent.StartLineNumber,$_.Message) }; exit 2 }; Write-Output 'POWERSHELL_SYNTAX: PASS'" >> "%LOG_FILE%" 2>&1
if errorlevel 1 (
    echo [FAIL] PowerShell syntax check failed. >> "%LOG_FILE%"
    type "%LOG_FILE%"
    pause
    exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "native\run_keeper_linkage_check.ps1" -HomeTeam SUWON_FC -AwayTeam JEONBUK_MOTORS -MatchId keeper-linkage-sample-001 -Seed 2027121801 >> "%LOG_FILE%" 2>&1
set "RUN_EXIT=%ERRORLEVEL%"
echo. >> "%LOG_FILE%"
echo RUN_EXIT_CODE=%RUN_EXIT% >> "%LOG_FILE%"
for %%F in ("%LOG_FILE%") do set "LOG_BYTES=%%~zF"
echo LOG_BYTES=%LOG_BYTES% >> "%LOG_FILE%"
type "%LOG_FILE%"
echo.
echo Log saved: %LOG_FILE%
if not "%RUN_EXIT%"=="0" (
    echo [FAIL] Check failed. Review the log.
    pause
    exit /b %RUN_EXIT%
)
echo [PASS] Single-match linkage diagnostic completed.
pause
exit /b 0

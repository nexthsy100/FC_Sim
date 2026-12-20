@echo off
setlocal
cd /d "%~dp0"

echo ==========================================
echo FC_Sim PowerShell syntax check
echo ==========================================
echo.

set "SCRIPT=native\run_kleague_20_match_local.ps1"
set "LOG_DIR=Log"
set "LOG_FILE=%LOG_DIR%\keeper_diagnostics_syntax_latest.txt"

if not exist "%SCRIPT%" (
    echo [FAIL] Script not found: %SCRIPT%
    pause
    exit /b 1
)

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=(Resolve-Path '%SCRIPT%').Path; $t=$null; $e=$null; [System.Management.Automation.Language.Parser]::ParseFile($p,[ref]$t,[ref]$e) | Out-Null; if ($e.Count -eq 0) { Write-Output 'POWERSHELL_SYNTAX: PASS'; exit 0 } else { Write-Output 'POWERSHELL_SYNTAX: FAIL'; foreach ($item in $e) { Write-Output ('Line {0}: {1}' -f $item.Extent.StartLineNumber,$item.Message) }; exit 1 }" > "%LOG_FILE%" 2>&1

set "CHECK_EXIT=%ERRORLEVEL%"

type "%LOG_FILE%"
echo.
echo Log saved: %LOG_FILE%

if not "%CHECK_EXIT%"=="0" (
    echo [FAIL] Syntax errors found. See the log above.
    pause
    exit /b %CHECK_EXIT%
)

echo [PASS] No PowerShell syntax errors found.
pause
exit /b 0

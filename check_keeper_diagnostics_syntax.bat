@echo off
setlocal
cd /d "%~dp0"

echo ==========================================
echo FC_Sim PowerShell syntax check
echo ==========================================
echo.

set "SCRIPT=native\run_kleague_20_match_local.ps1"

if not exist "%SCRIPT%" (
    echo [FAIL] Script not found: %SCRIPT%
    echo Run this batch file from the FC_Sim repository root.
    pause
    exit /b 1
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=(Resolve-Path '%SCRIPT%').Path; $t=$null; $e=$null; [System.Management.Automation.Language.Parser]::ParseFile($p,[ref]$t,[ref]$e) ^| Out-Null; if ($e.Count -eq 0) { Write-Host 'POWERSHELL_SYNTAX: PASS' -ForegroundColor Green; exit 0 } else { Write-Host 'POWERSHELL_SYNTAX: FAIL' -ForegroundColor Red; $e ^| ForEach-Object { Write-Host ('Line {0}: {1}' -f $_.Extent.StartLineNumber,$_.Message) }; exit 1 }"

if errorlevel 1 (
    echo.
    echo [FAIL] Syntax errors found. See messages above.
    pause
    exit /b 1
)

echo.
echo [PASS] No PowerShell syntax errors found.
pause
exit /b 0

@echo off
setlocal EnableExtensions
cd /d "%~dp0"
if errorlevel 1 exit /b 1

if not exist "Log" mkdir "Log"
set "LOG_FILE=Log\keeper_diagnostics_syntax_latest.txt"
set "CHECK_EXIT=0"

> "%LOG_FILE%" echo FC_Sim PowerShell syntax validation
echo [진행률 0%%] 검사 준비
echo [진행률 10%%] 검사 대상 확인
for %%S in ("native\run_kleague_20_match_local.ps1" "native\run_keeper_linkage_check.ps1") do (
    if not exist "%%~S" (
        echo [FAIL] Script not found: %%~S
        >> "%LOG_FILE%" echo [FAIL] Script not found: %%~S
        set "CHECK_EXIT=1"
    )
)
if not "%CHECK_EXIT%"=="0" goto :failed

echo [진행률 30%%] PowerShell 구문 검사 중
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$files=@('native/run_kleague_20_match_local.ps1','native/run_keeper_linkage_check.ps1'); $bad=0; foreach($f in $files){ $t=$null; $e=$null; [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $f).Path,[ref]$t,[ref]$e) | Out-Null; if($e.Count -eq 0){ Write-Output ('SYNTAX_PASS=' + $f) } else { $bad++; foreach($x in $e){ Write-Output ('SYNTAX_FAIL=' + $f + ';LINE=' + $x.Extent.StartLineNumber + ';ERROR=' + $x.Message) } } }; if($bad -gt 0){exit 1}else{Write-Output 'POWERSHELL_SYNTAX: PASS';exit 0}" >> "%LOG_FILE%" 2>&1
set "CHECK_EXIT=%ERRORLEVEL%"
if not "%CHECK_EXIT%"=="0" goto :failed

echo [진행률 90%%] 결과 저장 및 확인
type "%LOG_FILE%"
echo [진행률 100%%] 구문 검사 완료
echo [PASS] PowerShell syntax checks passed.
echo Log: %LOG_FILE%
pause
exit /b 0

:failed
echo [진행률 100%%] 검사 실패
type "%LOG_FILE%"
echo [FAIL] Syntax validation failed. Exit=%CHECK_EXIT%
pause
exit /b %CHECK_EXIT%

@echo off
setlocal EnableExtensions
cd /d "%~dp0"
if errorlevel 1 exit /b 1
if not exist "Log" mkdir "Log"
set "LOG_FILE=Log\keeper_linkage_check_latest.txt"
set "RUN_EXIT=0"

> "%LOG_FILE%" echo FC_Sim single-match goalkeeper linkage check
>> "%LOG_FILE%" echo Match=SUWON_FC vs JEONBUK_MOTORS
>> "%LOG_FILE%" echo Seed=2027121801
echo [진행률 0%%] 단일 경기 연결성 검사 준비

if not exist "native\run_keeper_linkage_check.ps1" (
  >> "%LOG_FILE%" echo [FAIL] PowerShell script not found.
  set "RUN_EXIT=1"
  goto :failed
)
if not exist "native\target\release\open_football_standalone.exe" (
  >> "%LOG_FILE%" echo [FAIL] Standalone executable not found. Build open_football_standalone first.
  set "RUN_EXIT=1"
  goto :failed
)

echo [진행률 10%%] PowerShell 구문 검사
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=(Resolve-Path 'native\run_keeper_linkage_check.ps1').Path; $t=$null; $e=$null; [System.Management.Automation.Language.Parser]::ParseFile($p,[ref]$t,[ref]$e) | Out-Null; if($e.Count){$e|ForEach-Object{Write-Output ('SYNTAX Line {0}: {1}' -f $_.Extent.StartLineNumber,$_.Message)};exit 2};Write-Output 'POWERSHELL_SYNTAX: PASS'" >> "%LOG_FILE%" 2>&1
if errorlevel 1 (
  set "RUN_EXIT=2"
  goto :failed
)

echo [진행률 20%%] 경기 시뮬레이션 시작
echo [진행률 20%%] 경기 시뮬레이션 실행 중 - 엔진 종료 전까지 이 단계로 표시됩니다.
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "native\run_keeper_linkage_check.ps1" -HomeTeam SUWON_FC -AwayTeam JEONBUK_MOTORS -MatchId keeper-linkage-sample-001 -Seed 2027121801 >> "%LOG_FILE%" 2>&1
set "RUN_EXIT=%ERRORLEVEL%"
if not "%RUN_EXIT%"=="0" goto :failed

echo [진행률 100%%] 진단 완료
>> "%LOG_FILE%" echo RUN_EXIT_CODE=0
for %%F in ("%LOG_FILE%") do set "LOG_BYTES=%%~zF"
>> "%LOG_FILE%" echo LOG_BYTES=%LOG_BYTES%
type "%LOG_FILE%"
echo.
echo [PASS] Single-match linkage diagnostic completed.
echo Log: %LOG_FILE%
pause
exit /b 0

:failed
>> "%LOG_FILE%" echo RUN_EXIT_CODE=%RUN_EXIT%
echo [진행률 100%%] 실패 - 로그 확인 필요
type "%LOG_FILE%"
echo [FAIL] Diagnostic failed. Exit=%RUN_EXIT%
pause
exit /b %RUN_EXIT%

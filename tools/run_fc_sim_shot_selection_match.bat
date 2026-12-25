@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Shot Selection - One Match Capture

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE="

cd /d "%ROOT%" || (
 set "STAGE=ENTER_PROJECT"
 set "CAUSE=Could not enter project root."
 goto :failed
)
if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=latest"
set "LOG=%ROOT%\Log\fc_sim_shot_selection_match_%STAMP%.txt"

echo [0%%] FC_SIM_SHOT_SELECTION_ONE_MATCH_CAPTURE
echo ROOT=%ROOT%
echo LOG=%LOG%

set "STAGE=CHECK_BRANCH"
echo [10%%] CHECK_BRANCH
for /f %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "%CURRENT_BRANCH%"=="balance/match-balance" (
 set "CAUSE=Expected branch balance/match-balance; found %CURRENT_BRANCH%."
 goto :failed
)

set "STAGE=CHECK_GODOT_AND_DLL"
echo [20%%] CHECK_GODOT_AND_DLL
if not exist "%GODOT_EXE%" (
 set "CAUSE=Godot 4.7.2 not found at %GODOT_EXE%."
 goto :failed
)
if not exist "dll\fc_sim_native.dll" (
 set "CAUSE=Release DLL missing: dll\fc_sim_native.dll"
 goto :failed
)
if not exist "dll\fc_sim_native.gdextension" (
 set "CAUSE=GDExtension config missing: dll\fc_sim_native.gdextension"
 goto :failed
)
for %%F in ("dll\fc_sim_native.dll") do set "DLL_SIZE=%%~zF"
for %%F in ("dll\fc_sim_native.dll") do set "DLL_TIME=%%~tF"
if "%DLL_SIZE%"=="0" (
 set "CAUSE=Release DLL is empty."
 goto :failed
)

> "%LOG%" echo [FC_Sim] Shot selection one-match runtime capture
>> "%LOG%" echo [INFO] branch=%CURRENT_BRANCH%
>> "%LOG%" echo [INFO] dll_size_bytes=%DLL_SIZE%
>> "%LOG%" echo [INFO] dll_modified=%DLL_TIME%
>> "%LOG%" echo [INFO] target=one manually started and completed match
>> "%LOG%" echo [INFO] no automatic match simulation is triggered by this launcher

echo [30%%] PRECHECK_OK DLL_SIZE=%DLL_SIZE% DLL_MODIFIED=%DLL_TIME%
echo.
echo [40%%] LAUNCHING_GAME
echo 게임에서 다음 일정의 경기를 정확히 1회 시작하고 종료해 줘.
echo 경기를 시작하기 전에는 자동 진행되지 않아.
echo 경기 종료 후 게임 창을 닫으면 로그 분석이 시작돼.
echo.
set "STAGE=ONE_MATCH_SESSION"
"%GODOT_EXE%" --path "%ROOT%" 2>&1 | findstr /I /C:"ShotLaunch" /C:"ShotFate" /C:"ShotBar" /C:"shot_bar" /C:"Hold" /C:"[FC_Sim]" /C:"LIVE_MATCH" /C:"ERROR" /C:"WARNING" /C:"SCRIPT ERROR" /C:"GDExtension" >> "%LOG%"
set "PIPE_RC=%ERRORLEVEL%"

echo [85%%] ANALYZING_SHOT_EVENTS
>> "%LOG%" echo.
>> "%LOG%" echo [INFO] game process closed; filtered runtime capture complete
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$p='%LOG%'; $t=Get-Content -LiteralPath $p; $launch=($t | Select-String -SimpleMatch 'ShotLaunch').Count; $fate=($t | Select-String -SimpleMatch 'ShotFate').Count; $hold=($t | Select-String -SimpleMatch 'Hold').Count; Add-Content -LiteralPath $p -Value ('[SUMMARY] ShotLaunch='+$launch+' ShotFate='+$fate+' HoldTaggedLines='+$hold); Write-Output ('ShotLaunch='+$launch); Write-Output ('ShotFate='+$fate); Write-Output ('HoldTaggedLines='+$hold)"
if errorlevel 1 (
 set "EXIT_CODE=9"
 set "CAUSE=Could not summarize captured runtime log."
 goto :failed
)

echo [100%%] CAPTURE_COMPLETE
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo ----- SHOT SUMMARY -----
findstr /L /C:"[SUMMARY]" "%LOG%"
echo ----- END SUMMARY -----
echo.
echo 로그를 올려주면 이전 1회 슈팅 경기와 비교해 슈팅 선택 빈도 변화를 분석할게.
exit /b 0

:failed
echo.
echo [FAIL] FC_SIM_SHOT_SELECTION_ONE_MATCH_CAPTURE
echo STAGE=%STAGE%
echo EXIT_CODE=%EXIT_CODE%
echo CAUSE=%CAUSE%
if defined LOG if exist "%LOG%" (
 echo ----- LOG TAIL -----
 powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 40"
 echo ----- END LOG TAIL -----
)
exit /b %EXIT_CODE%

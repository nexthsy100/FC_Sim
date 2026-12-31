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
>> "%LOG%" echo [INFO] FC_SIM_SHOT_BAR=%FC_SIM_SHOT_BAR%
>> "%LOG%" echo [INFO] OF_SHOT_BAR=%OF_SHOT_BAR%

echo [30%%] PRECHECK_OK DLL_SIZE=%DLL_SIZE% DLL_MODIFIED=%DLL_TIME%
echo.
echo [40%%] LAUNCHING_GAME
echo 게임에서 다음 일정의 경기를 정확히 1회 시작하고 종료해 줘.
echo 경기 시작 전에는 자동 진행되지 않아.
echo 경기 종료 후 게임 창을 닫으면 로그 분석이 시작돼.
echo.
set "STAGE=ONE_MATCH_SESSION"
"%GODOT_EXE%" --path "%ROOT%" 2>&1 | findstr /I /L ^
 /C:"ShotLaunch" ^
 /C:"ShotFate" ^
 /C:"ShotDecisionConfig" ^
 /C:"MatchBalanceApplied" ^
 /C:"ForwardShotDecisionDiag" ^
 /C:"ForwardShotBlindGateDiag" ^
 /C:"ForwardShotDistanceBand" ^
 /C:"ForwardShotFactorByDistance" ^
 /C:"ForwardShotOpportunityBand" ^
 /C:"ForwardShotOpportunityTrace" ^
 /C:"ForwardShotHoldSummary" ^
 /C:"ForwardShotHoldTrace" ^
 /C:"FC_SIM_SHOT_" ^
 /C:"LIVE_MATCH" ^
 /C:"NativeEngineStage" ^
 /C:"GDExtension" ^
 /C:"SCRIPT ERROR" ^
 /C:"ERROR" ^
 /C:"WARNING" >> "%LOG%"
set "PIPE_RC=%ERRORLEVEL%"

echo [85%%] ANALYZING_SHOT_EVENTS
>> "%LOG%" echo.
>> "%LOG%" echo [INFO] game process closed; filtered diagnostic capture complete
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$p='%LOG%'; $t=Get-Content -LiteralPath $p; $count={param($q) ($t | Select-String -SimpleMatch $q).Count}; $prefix={param($q) @($t | Where-Object { $_.StartsWith($q) }).Count}; $launch=&$count 'ShotLaunch'; $fate=&$count 'ShotFate'; $config=&$prefix '[FC_Sim][ShotDecisionConfig]'; $applied=&$prefix '[FC_Sim][MatchBalanceApplied]'; $missing=@(); $balanceKeys=@('shot_bar_base','shot_settle_ms','box_approach','box_strike','evasion_offset','evasion_edge','marking_read_span'); $balanceCounts=@{}; foreach($k in $balanceKeys){$balanceCounts[$k]=@($t | Where-Object { $_.StartsWith('[FC_Sim][MatchBalanceApplied]') -and $_.Contains('key='+$k+' ') }).Count; if($balanceCounts[$k] -lt 1){$missing+='MatchBalanceApplied:'+ $k}}; $decision=&$prefix '[FC_Sim][ForwardShotDecisionDiag]'; $bands=&$prefix '[FC_Sim][ForwardShotDistanceBand]'; $factors=&$prefix '[FC_Sim][ForwardShotFactorByDistance]'; $holdSummary=&$prefix '[FC_Sim][ForwardShotHoldSummary]'; $holdTrace=&$prefix '[FC_Sim][ForwardShotHoldTrace]'; $started=&$prefix '[FC_Sim][LIVE_MATCH_STARTED]'; $finished=&$prefix '[FC_Sim][LIVE_MATCH_FINISHED]'; $finalized=&$prefix '[FC_Sim][LIVE_MATCH_FINALIZED]'; if($config -lt 1){$missing+='ShotDecisionConfig'}; if($applied -lt 7){$missing+='MatchBalanceApplied(7_KEYS)'}; if($decision -lt 1){$missing+='ForwardShotDecisionDiag'}; if($bands -lt 6){$missing+='ForwardShotDistanceBand(6)'}; if($factors -lt 1){$missing+='ForwardShotFactorByDistance'}; if($holdSummary -lt 1){$missing+='ForwardShotHoldSummary'}; if($holdTrace -lt 1){$missing+='ForwardShotHoldTrace'}; if($started -lt 1){$missing+='LIVE_MATCH_STARTED'}; if($finished -lt 1){$missing+='LIVE_MATCH_FINISHED'}; if($finalized -lt 1){$missing+='LIVE_MATCH_FINALIZED'}; Add-Content -LiteralPath $p -Value ('[SUMMARY] STARTED='+$started+' FINISHED='+$finished+' FINALIZED='+$finalized+' MatchBalanceApplied='+$applied+' BalanceKeys='+(($balanceKeys | ForEach-Object { $_+'='+$balanceCounts[$_] }) -join ',')+' ShotLaunch='+$launch+' ShotFate='+$fate+' ShotDecisionConfig='+$config+' DecisionDiag='+$decision+' DistanceBands='+$bands+' FactorBands='+$factors+' HoldSummary='+$holdSummary+' HoldTrace='+$holdTrace+' MISSING='+($missing -join ',')); Write-Output ('LIVE_MATCH_STARTED='+$started); Write-Output ('LIVE_MATCH_FINISHED='+$finished); Write-Output ('LIVE_MATCH_FINALIZED='+$finalized); Write-Output ('MatchBalanceApplied='+$applied); foreach($k in $balanceKeys){Write-Output ('BALANCE_'+$k+'='+$balanceCounts[$k])}; Write-Output ('ShotLaunch='+$launch); Write-Output ('ShotFate='+$fate); Write-Output ('ShotDecisionConfig='+$config); Write-Output ('DecisionDiag='+$decision); Write-Output ('DistanceBands='+$bands); Write-Output ('FactorBands='+$factors); Write-Output ('HoldSummary='+$holdSummary); Write-Output ('HoldTrace='+$holdTrace); if($missing.Count -gt 0){Write-Output ('[FAIL] REQUIRED_MARKERS_MISSING='+($missing -join ',')); exit 12}"
if errorlevel 1 (
 set "EXIT_CODE=12"
 set "CAUSE=Required live shot diagnostics or match terminal markers are missing. See [SUMMARY] MISSING and log tail."
 goto :failed
)

echo [100%%] PASS: REQUIRED_DIAGNOSTICS_AND_MATCH_END_MARKERS_PRESENT
echo STAGE=COMPLETE
echo EXIT_CODE=0
echo LOG=%LOG%
echo ----- SHOT AND MATCH SUMMARY -----
findstr /L /C:"[SUMMARY]" "%LOG%"
echo ----- END SUMMARY -----
echo.
echo 로그를 올려주면 실제 Shot/Hold 선택 문턱과 결과를 비교 분석할게.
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

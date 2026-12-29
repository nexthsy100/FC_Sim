@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Dead-Ball Match Capture

cd /d "%~dp0.." || exit /b 1
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE="
set "EXPECTED_BRANCH=upgrade/open-football-2.0.0"
set "GODOT_EXE=D:\godot\Godot_v472.exe"

if not exist "Log" mkdir "Log"
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=unknown"
set "SUMMARY_LOG=%CD%\Log\dead_ball_match_capture_%STAMP%.txt"
set "ENGINE_LOG=%CD%\Log\dead_ball_engine_%STAMP%.txt"

echo [0/5] FC_SIM DEAD-BALL LIVE MATCH CAPTURE
echo [INFO] SUMMARY_LOG=!SUMMARY_LOG!
echo [INFO] ENGINE_LOG=!ENGINE_LOG!
> "!SUMMARY_LOG!" echo [FC_Sim] Dead-ball live match capture
>> "!SUMMARY_LOG!" echo [INFO] branch_expected=!EXPECTED_BRANCH!
>> "!SUMMARY_LOG!" echo [INFO] started=%DATE% %TIME%

echo.
echo [1/5] CHECK_BRANCH
for /f %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if not "!CURRENT_BRANCH!"=="!EXPECTED_BRANCH!" (
 set "EXIT_CODE=2"
 set "CAUSE=Expected branch !EXPECTED_BRANCH!; found !CURRENT_BRANCH!."
 goto :failed
)
>> "!SUMMARY_LOG!" echo [INFO] branch=!CURRENT_BRANCH!

echo [2/5] CHECK_GODOT_AND_NATIVE_DLL
if not exist "!GODOT_EXE!" (
 set "EXIT_CODE=3"
 set "CAUSE=Godot 4.7.2 not found at !GODOT_EXE!."
 goto :failed
)
if not exist "dll\fc_sim_native.dll" (
 set "EXIT_CODE=4"
 set "CAUSE=Release DLL missing at dll\fc_sim_native.dll."
 goto :failed
)
if not exist "dll\fc_sim_native.gdextension" (
 set "EXIT_CODE=5"
 set "CAUSE=GDExtension config missing."
 goto :failed
)
for %%F in ("dll\fc_sim_native.dll") do set "DLL_SIZE=%%~zF"
for %%F in ("dll\fc_sim_native.dll") do set "DLL_TIME=%%~tF"
if "!DLL_SIZE!"=="0" (
 set "EXIT_CODE=6"
 set "CAUSE=Release DLL is empty."
 goto :failed
)
>> "!SUMMARY_LOG!" echo [INFO] dll_size_bytes=!DLL_SIZE!
>> "!SUMMARY_LOG!" echo [INFO] dll_modified=!DLL_TIME!
>> "!SUMMARY_LOG!" echo [INFO] commit=
git rev-parse HEAD >> "!SUMMARY_LOG!" 2>&1

echo [3/5] READY
echo.
echo 게임에서 다음 일정의 경기를 시작하고 직접 플레이해 줘.
echo 골킥, 코너킥, 스로인, 프리킥 상황을 가능한 한 모두 확인해 줘.
echo 경기 종료 후 결과 저장을 확인하고 게임 창을 정상적으로 닫아 줘.
echo 게임을 닫을 때까지 이 창은 자동으로 기다려.
echo.
echo [4/5] LAUNCH_GAME_AND_CAPTURE_FULL_LOG
>> "!SUMMARY_LOG!" echo [INFO] game_launch=%DATE% %TIME%
"!GODOT_EXE!" --log-file "!ENGINE_LOG!" --path "%CD%"
set "EXIT_CODE=!ERRORLEVEL!"
if not "!EXIT_CODE!"=="0" (
 set "CAUSE=Godot exited with code !EXIT_CODE!. Engine log is preserved for analysis."
 goto :failed
)
if not exist "!ENGINE_LOG!" (
 set "EXIT_CODE=7"
 set "CAUSE=Godot closed but the engine log file was not created."
 goto :failed
)

echo [5/5] SUMMARIZE_RESTART_DIAGNOSTICS
>> "!SUMMARY_LOG!" echo [INFO] game_closed=%DATE% %TIME%
for %%F in ("!ENGINE_LOG!") do set "ENGINE_SIZE=%%~zF"
>> "!SUMMARY_LOG!" echo [INFO] engine_log_size_bytes=!ENGINE_SIZE!
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$p='!ENGINE_LOG!'; $s='!SUMMARY_LOG!'; $patterns=@('[RestartAwardDiag]','[RestartCensus]','[FC_SIM_LOG_PHASE] MATCH_FINISHED','[FC_SIM_LOG_PHASE] HALF_TIME','[FC_SIM_NATIVE_LOAD]','SCRIPT ERROR','ERROR'); foreach($q in $patterns){$n=@(Select-String -LiteralPath $p -SimpleMatch $q -ErrorAction SilentlyContinue).Count; Add-Content -LiteralPath $s -Encoding UTF8 -Value ('[COUNT] '+$q+'='+$n); Write-Output ($q+'='+$n)}; Add-Content -LiteralPath $s -Encoding UTF8 -Value '[RESULT] CAPTURE_COMPLETE'"
if errorlevel 1 (
 set "EXIT_CODE=8"
 set "CAUSE=Log summary generation failed; the full engine log is still preserved."
 goto :failed
)

echo.
echo [PASS] GAME_CLOSED_AND_FULL_LOG_SAVED
echo SUMMARY_LOG=!SUMMARY_LOG!
echo ENGINE_LOG=!ENGINE_LOG!
echo.
echo 이제 ENGINE_LOG 파일을 GitHub의 Log 폴더에 올려줘.
exit /b 0

:failed
if defined SUMMARY_LOG >> "!SUMMARY_LOG!" echo [FAIL] STAGE=!STAGE! EXIT_CODE=!EXIT_CODE! CAUSE=!CAUSE!
echo.
echo [FAIL] STAGE=!STAGE!
echo [FAIL] EXIT_CODE=!EXIT_CODE!
echo [FAIL] CAUSE=!CAUSE!
if defined ENGINE_LOG if exist "!ENGINE_LOG!" echo [INFO] ENGINE_LOG=!ENGINE_LOG!
if defined SUMMARY_LOG if exist "!SUMMARY_LOG!" echo [INFO] SUMMARY_LOG=!SUMMARY_LOG!
exit /b !EXIT_CODE!

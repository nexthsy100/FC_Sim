@echo off
setlocal EnableExtensions
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "apply_shot_hold_diagnostics.ps1"
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "apply_goal_sight_diagnostics.ps1"
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "apply_shot_hold_linked_diagnostics.ps1"
if errorlevel 1 exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "apply_shot_hold_factor_diagnostics.ps1"
if errorlevel 1 exit /b 1

if not exist "..\Log" mkdir "..\Log"
set "MATCH_INDEX=0"
set "TOTAL_MATCHES=21"
set "PROGRESS_STATE=..\Log\home_advantage_decomp_progress_state.txt"
if exist "%PROGRESS_STATE%" del /q "%PROGRESS_STATE%"
echo [전체 진행률] 홈 어드밴티지 분해 검증 시작: 총 21경기
 echo [진행 단계] 진단 패치 적용 완료 후 7개 조건 x 3 seeds 실행
set "OF_SHOT_SETTLE_MS="
set "OF_SHOT_BAR=0.80"
set "OF_HOME_FLAT="
set "OF_HOME_AROUSAL="
set "OF_HOME_TACTICS_FLAT="
set "OF_HOME_REFEREE_FLAT="

echo.
echo ============================================================
echo ARM 1/7 - ALL HOME ADVANTAGE CHANNELS ON
echo ============================================================
call :run3 "all_on" "SUWON_BLUEWINGS" "FC_SEOUL"
if errorlevel 1 exit /b 1

echo.
echo ============================================================
echo ARM 2/7 - ALL HOME ADVANTAGE CHANNELS FLAT
echo ============================================================
set "OF_HOME_FLAT=1"
call :run3 "all_flat" "SUWON_BLUEWINGS" "FC_SEOUL"
if errorlevel 1 exit /b 1
set "OF_HOME_FLAT="

echo.
echo ============================================================
echo ARM 3/7 - SKILL CHANNEL ONLY
echo ============================================================
set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT=1"
call :run3 "skill_only" "SUWON_BLUEWINGS" "FC_SEOUL"
if errorlevel 1 exit /b 1
set "OF_HOME_TACTICS_FLAT="
set "OF_HOME_REFEREE_FLAT="

echo.
echo ============================================================
echo ARM 4/7 - TACTICAL CHANNEL ONLY
echo ============================================================
set "OF_HOME_AROUSAL=0,0"
set "OF_HOME_REFEREE_FLAT=1"
call :run3 "tactics_only" "SUWON_BLUEWINGS" "FC_SEOUL"
if errorlevel 1 exit /b 1
set "OF_HOME_AROUSAL="
set "OF_HOME_REFEREE_FLAT="

echo.
echo ============================================================
echo ARM 5/7 - REFEREE CHANNEL ONLY
echo ============================================================
set "OF_HOME_AROUSAL=0,0"
set "OF_HOME_TACTICS_FLAT=1"
call :run3 "referee_only" "SUWON_BLUEWINGS" "FC_SEOUL"
if errorlevel 1 exit /b 1
set "OF_HOME_AROUSAL="
set "OF_HOME_TACTICS_FLAT="

echo.
echo ============================================================
echo ARM 6/7 - SWAPPED TEAMS, ALL CHANNELS ON
echo ============================================================
call :run3 "swapped_on" "FC_SEOUL" "SUWON_BLUEWINGS"
if errorlevel 1 exit /b 1

echo.
echo ============================================================
echo ARM 7/7 - SWAPPED TEAMS, ALL CHANNELS FLAT
echo ============================================================
set "OF_HOME_FLAT=1"
call :run3 "swapped_flat" "FC_SEOUL" "SUWON_BLUEWINGS"
if errorlevel 1 exit /b 1

set "OF_HOME_FLAT="
echo.
echo [전체 진행률] 21/21경기 완료 (100%%)
echo All 21 home-advantage decomposition matches completed.
echo Logs are in Log\home_advantage_decomp_*.txt
exit /b 0

:run3
set "ARM=%~1"
set "HOME_ID=%~2"
set "AWAY_ID=%~3"
set /a MATCH_INDEX+=1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_decomp_%ARM%_seed01.txt" -ShotBar "0.80" -Label "%ARM% seed01" -Seed "7045471627906345729" -HomeTeamId "%HOME_ID%" -AwayTeamId "%AWAY_ID%" -FixtureId "fc-sim-home-advantage-decomp-2027" -ProgressIndex "%MATCH_INDEX%" -TotalMatches "%TOTAL_MATCHES%" -ArmName "%ARM%"
if errorlevel 1 exit /b 1
set /a MATCH_INDEX+=1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_decomp_%ARM%_seed02.txt" -ShotBar "0.80" -Label "%ARM% seed02" -Seed "7045471627906345730" -HomeTeamId "%HOME_ID%" -AwayTeamId "%AWAY_ID%" -FixtureId "fc-sim-home-advantage-decomp-2027" -ProgressIndex "%MATCH_INDEX%" -TotalMatches "%TOTAL_MATCHES%" -ArmName "%ARM%"
if errorlevel 1 exit /b 1
set /a MATCH_INDEX+=1
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_decomp_%ARM%_seed03.txt" -ShotBar "0.80" -Label "%ARM% seed03" -Seed "7045471627906345731" -HomeTeamId "%HOME_ID%" -AwayTeamId "%AWAY_ID%" -FixtureId "fc-sim-home-advantage-decomp-2027" -ProgressIndex "%MATCH_INDEX%" -TotalMatches "%TOTAL_MATCHES%" -ArmName "%ARM%"
if errorlevel 1 exit /b 1
exit /b 0

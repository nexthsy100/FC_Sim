@echo off
setlocal EnableExtensions
cd /d "%~dp0"

if not exist "..\Log" mkdir "..\Log"

rem Keep the baseline run free of inherited home-advantage overrides.
set "OF_HOME_FLAT="
set "OF_HOME_AROUSAL="
set "OF_HOME_TACTICS_FLAT="
set "OF_HOME_REFEREE_FLAT="

echo [1/3] 이전 10경기 로그 정리 및 검증 준비...
powershell -NoProfile -ExecutionPolicy Bypass -File "verify_10_match_validation_logs.ps1" -Prepare
if errorlevel 1 goto :failed

echo.
echo [2/3] 10경기 로컬 Release 시뮬레이션 시작...
echo 각 seed마다 홈/원정 팀을 서로 바꾸어 총 5쌍, 10경기를 실행합니다.
echo GitHub Actions는 사용하지 않습니다.

call :run 1 "SUWON_BLUEWINGS" "FC_SEOUL" "7045471627906345729"
if errorlevel 1 goto :run_failed
call :run 2 "FC_SEOUL" "SUWON_BLUEWINGS" "7045471627906345729"
if errorlevel 1 goto :run_failed
call :run 3 "SUWON_BLUEWINGS" "FC_SEOUL" "7045471627906345730"
if errorlevel 1 goto :run_failed
call :run 4 "FC_SEOUL" "SUWON_BLUEWINGS" "7045471627906345730"
if errorlevel 1 goto :run_failed
call :run 5 "SUWON_BLUEWINGS" "FC_SEOUL" "7045471627906345731"
if errorlevel 1 goto :run_failed
call :run 6 "FC_SEOUL" "SUWON_BLUEWINGS" "7045471627906345731"
if errorlevel 1 goto :run_failed
call :run 7 "SUWON_BLUEWINGS" "FC_SEOUL" "7045471627906345732"
if errorlevel 1 goto :run_failed
call :run 8 "FC_SEOUL" "SUWON_BLUEWINGS" "7045471627906345732"
if errorlevel 1 goto :run_failed
call :run 9 "SUWON_BLUEWINGS" "FC_SEOUL" "7045471627906345733"
if errorlevel 1 goto :run_failed
call :run 10 "FC_SEOUL" "SUWON_BLUEWINGS" "7045471627906345733"
if errorlevel 1 goto :run_failed

echo.
echo [3/3] 10개 로그 최종 검증...
powershell -NoProfile -ExecutionPolicy Bypass -File "verify_10_match_validation_logs.ps1"
if errorlevel 1 goto :failed

echo.
echo [SUCCESS] 10경기 실행 및 로그 검증 완료.
echo 결과 로그: ..\Log\match_validation_10_*.txt
exit /b 0

:run
set "INDEX=%~1"
set "INDEX_PAD=0%~1"
set "INDEX_PAD=%INDEX_PAD:~-2%"
set "HOME_ID=%~2"
set "AWAY_ID=%~3"
set "SEED=%~4"
echo.
echo ============================================================
echo MATCH %INDEX%/10 - %HOME_ID% vs %AWAY_ID% - SEED %SEED%
echo ============================================================
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\match_validation_10_%INDEX_PAD%.txt" -ShotBar "0.80" -Label "10-match baseline %INDEX%/10" -Seed "%SEED%" -HomeTeamId "%HOME_ID%" -AwayTeamId "%AWAY_ID%" -FixtureId "fc-sim-kleague-2027-baseline-10" -ProgressIndex "%INDEX%" -TotalMatches "10" -ArmName "baseline"
exit /b %ERRORLEVEL%

:run_failed
echo.
echo [WARNING] 개별 경기 실행이 실패했습니다. 생성된 로그를 확인합니다.
powershell -NoProfile -ExecutionPolicy Bypass -File "verify_10_match_validation_logs.ps1"
exit /b 1

:failed
echo.
echo [ERROR] 10경기 로그 검증이 완료되지 않았습니다.
exit /b 1

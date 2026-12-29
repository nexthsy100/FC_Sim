@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "LOG=%CD%\Log\player_body_attribute_match_snapshot_verify.txt"
set "TEST_LOG=%CD%\Log\player_body_attribute_match_snapshot_test.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1
if exist "%TEST_LOG%" del "%TEST_LOG%" >nul 2>&1

echo [0%%] FC_Sim career body -> Open Football MatchPlayer snapshot verification
echo [INFO] PROJECT=%CD%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo [INFO] RELEASE_DLL_REBUILD=NOT_REQUIRED
echo [INFO] GODOT_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED

echo.
echo ============================================================
echo [20%%] STAGE=RUST_MATCH_PLAYER_SNAPSHOT_TEST
echo [INFO] Player -> MatchPlayer 변환에서 키/몸무게와 경기 능력치가 유지되는지 검사합니다.
echo ============================================================
pushd "%CD%\native"
cargo test --lib career_player_body_attributes_reach_open_football_match_player_snapshot > "%TEST_LOG%" 2>&1
set "TEST_RC=%ERRORLEVEL%"
popd

(
  echo FC_SIM CAREER BODY MATCH PLAYER SNAPSHOT VERIFICATION
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo RELEASE_DLL_REBUILD=NOT_REQUIRED
  echo GODOT_LAUNCH=NOT_REQUIRED
  echo MATCH_SIMULATION=NOT_EXECUTED
  echo TEST_EXIT_CODE=%TEST_RC%
  echo.
  type "%TEST_LOG%"
) > "%LOG%"

if not "%TEST_RC%"=="0" goto test_failed
findstr /C:"career_player_body_attributes_reach_open_football_match_player_snapshot ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto marker_failed

echo.
echo [100%%] PASS: CAREER_BODY_MATCH_PLAYER_SNAPSHOT_VERIFIED
echo [PASS] height_cm=200 weight_kg=110 retained in MatchPlayer
echo [PASS] acceleration/agility/balance/jumping/strength/heading retained
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
echo LOG=%LOG%
echo TEST_LOG=%TEST_LOG%
exit /b 0

:test_failed
echo FAILED STAGE: RUST_MATCH_PLAYER_SNAPSHOT_TEST
echo EXIT_CODE: %TEST_RC%
echo CAUSE: MatchPlayer snapshot test failed.
echo LOG: %TEST_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%TEST_LOG%' -Tail 80"
exit /b %TEST_RC%

:marker_failed
echo FAILED STAGE: TEST_RESULT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected MatchPlayer snapshot PASS marker is missing.
echo LOG: %TEST_LOG%
exit /b 1

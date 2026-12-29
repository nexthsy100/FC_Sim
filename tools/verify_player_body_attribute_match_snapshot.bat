@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "LOG=%CD%\Log\player_body_attribute_match_snapshot_verify.txt"
set "TEST_LOG=%CD%\Log\player_body_attribute_match_snapshot_test.txt"
set "DUEL_RC=0"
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
echo [15%%] STAGE=RUST_BODY_DERIVED_LIVE_DUEL_TEST
echo [INFO] 신체 조건으로 조정된 physical skills가 실제 1v1 경기 판정에 반영되는지 검사합니다.
echo ============================================================
pushd "%CD%\native"
cargo test --lib body_derived_strength_balance_and_agility_change_live_duel_scores > "%TEST_LOG%" 2>&1
set "DUEL_RC=%ERRORLEVEL%"
if not "%DUEL_RC%"=="0" goto duel_failed
findstr /C:"body_derived_strength_balance_and_agility_change_live_duel_scores ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto duel_marker_failed

echo.>> "%TEST_LOG%"
echo ============================================================>> "%TEST_LOG%"
echo MATCH PLAYER SNAPSHOT + AERIAL REACH>> "%TEST_LOG%"
cargo test --lib career_player_body_attributes_reach_open_football_match_player_snapshot >> "%TEST_LOG%" 2>&1
set "TEST_RC=%ERRORLEVEL%"
popd

(
  echo FC_SIM CAREER BODY MATCH PLAYER SNAPSHOT VERIFICATION
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo RELEASE_DLL_REBUILD=NOT_REQUIRED
  echo GODOT_LAUNCH=NOT_REQUIRED
  echo MATCH_SIMULATION=NOT_EXECUTED
  echo DUEL_TEST_EXIT_CODE=%DUEL_RC%
  echo SNAPSHOT_TEST_EXIT_CODE=%TEST_RC%
  echo.
  type "%TEST_LOG%"
) > "%LOG%"

if not "%TEST_RC%"=="0" goto test_failed
findstr /C:"career_player_body_attributes_reach_open_football_match_player_snapshot ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto marker_failed

echo.
echo [100%%] PASS: CAREER_BODY_MATCH_DECISION_PATH_VERIFIED
echo [PASS] body-derived strength/balance/agility/acceleration change live 1v1 duel score and beat probability
echo [PASS] height_cm=200 weight_kg=110 retained in MatchPlayer
echo [PASS] jumping skill changes live aerial reach ceiling
echo [PASS] acceleration/agility/balance/jumping/strength/heading retained
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
echo LOG=%LOG%
echo TEST_LOG=%TEST_LOG%
exit /b 0

:duel_failed
echo FAILED STAGE: RUST_BODY_DERIVED_LIVE_DUEL_TEST
echo EXIT_CODE: %DUEL_RC%
echo CAUSE: Body-derived physical skills did not pass the live duel test.
echo LOG: %TEST_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%TEST_LOG%' -Tail 80"
exit /b %DUEL_RC%

:duel_marker_failed
echo FAILED STAGE: BODY_DERIVED_DUEL_RESULT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected live duel PASS marker is missing.
echo LOG: %TEST_LOG%
exit /b 1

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

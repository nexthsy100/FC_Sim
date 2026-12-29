@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "LOG=%CD%\Log\player_body_attribute_match_snapshot_verify.txt"
set "TEST_LOG=%CD%\Log\player_body_attribute_match_snapshot_test.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1
if exist "%TEST_LOG%" del "%TEST_LOG%" >nul 2>&1

echo [0%%] FC_Sim career body -> Open Football match decision verification
echo [INFO] PROJECT=%CD%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo [INFO] RELEASE_DLL_REBUILD=NOT_REQUIRED
echo [INFO] GODOT_LAUNCH=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED

echo.
echo ============================================================
echo [20%%] STAGE=NATIVE_MATCH_PLAYER_SNAPSHOT_TEST
echo [INFO] Career Player -> MatchPlayer 전달 및 실제 공중볼 도달 높이 계산을 검사합니다.
echo ============================================================
pushd "%CD%\native"
cargo test --lib career_player_body_attributes_reach_open_football_match_player_snapshot > "%TEST_LOG%" 2>&1
set "SNAPSHOT_RC=%ERRORLEVEL%"
popd
if not "%SNAPSHOT_RC%"=="0" goto snapshot_failed
findstr /C:"career_player_body_attributes_reach_open_football_match_player_snapshot ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto snapshot_marker_failed

echo.
echo ============================================================
echo [55%%] STAGE=OPEN_FOOTBALL_LIVE_DUEL_BODY_SKILL_TEST
echo [INFO] 신체 A/B 조건에서 드리블, 공중볼/헤딩, 출발 가속 및 방향 전환 이동을 검증합니다.
echo ============================================================
cargo test --manifest-path "vendor\open-football\Cargo.toml" -p core body_ >> "%TEST_LOG%" 2>&1
set "DUEL_RC=%ERRORLEVEL%"
if not "%DUEL_RC%"=="0" goto duel_failed
findstr /C:"body_derived_strength_balance_and_agility_change_live_duel_scores ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto duel_marker_failed
findstr /C:"body_derived_heading_jumping_strength_balance_change_live_aerial_duel_score ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto duel_marker_failed
findstr /C:"body_weight_ab_changes_repeated_live_dribble_duel_success_rate ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto duel_marker_failed
findstr /C:"body_measurement_ab_changes_aerial_duel_and_header_composites ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto duel_marker_failed
findstr /C:"body_acceleration_ab_changes_standing_start_distance ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto duel_marker_failed
findstr /C:"body_agility_ab_changes_braking_and_direction_change ... ok" "%TEST_LOG%" >nul
if errorlevel 1 goto duel_marker_failed

(
  echo FC_SIM CAREER BODY MATCH DECISION VERIFICATION
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo RELEASE_DLL_REBUILD=NOT_REQUIRED
  echo GODOT_LAUNCH=NOT_REQUIRED
  echo MATCH_SIMULATION=NOT_EXECUTED
  echo SNAPSHOT_TEST_EXIT_CODE=%SNAPSHOT_RC%
  echo LIVE_DUEL_TEST_EXIT_CODE=%DUEL_RC%
  echo.
  type "%TEST_LOG%"
) > "%LOG%"

echo.
echo [100%%] PASS: CAREER_BODY_MATCH_DECISION_PATH_VERIFIED
echo [PASS] height_cm=200 weight_kg=110 retained in MatchPlayer
echo [PASS] body-adjusted jumping changes live aerial reach ceiling
echo [PASS] body-derived strength/balance/agility/acceleration change live 1v1 duel score and beat probability
echo [PASS] body-derived heading/jumping/strength/balance change live aerial duel score
echo [PASS] 10,000 paired rolls measure body-weight impact on dribble attacker-win frequency
echo [PASS] height/weight A/B deltas change aerial-duel and header-finish composites
echo [PASS] acceleration 6 vs 18 changes first-second standing-start distance
echo [PASS] agility 6 vs 18 changes braking and direction-change response
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
echo LOG=%LOG%
echo TEST_LOG=%TEST_LOG%
exit /b 0

:snapshot_failed
set "FAIL_RC=%SNAPSHOT_RC%"
echo FAILED STAGE: NATIVE_MATCH_PLAYER_SNAPSHOT_TEST
echo EXIT_CODE: %SNAPSHOT_RC%
echo CAUSE: Career MatchPlayer snapshot or aerial reach test failed.
goto show_failure

:snapshot_marker_failed
set "FAIL_RC=1"
echo FAILED STAGE: SNAPSHOT_RESULT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected MatchPlayer snapshot PASS marker is missing.
goto show_failure

:duel_failed
set "FAIL_RC=%DUEL_RC%"
echo FAILED STAGE: OPEN_FOOTBALL_LIVE_DUEL_BODY_SKILL_TEST
echo EXIT_CODE: %DUEL_RC%
echo CAUSE: Body-derived physical skills did not pass the Open Football live duel test.
goto show_failure

:duel_marker_failed
set "FAIL_RC=1"
echo FAILED STAGE: LIVE_DUEL_RESULT_MARKER
echo EXIT_CODE: 1
echo CAUSE: Expected live duel PASS marker is missing.
goto show_failure

:show_failure
echo LOG: %TEST_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%TEST_LOG%' -Tail 100"
exit /b %FAIL_RC%

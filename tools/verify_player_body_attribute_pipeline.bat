@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "LOG=%CD%\Log\player_body_attribute_pipeline_verify.txt"
set "GAME_LOG=%CD%\Log\player_body_attribute_pipeline_game.txt"
set "VERIFY_LOG=%CD%\Log\player_body_attribute_pipeline_headless.txt"
set "NATIVE_TEST_LOG=%CD%\Log\player_body_attribute_native_test.txt"
set "NATIVE_BUILD_LOG=%CD%\Log\player_body_attribute_native_build.txt"

rem Prevent a failed early stage from displaying a previous run's combined log.
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] Player body attribute pipeline interactive verification
if not exist "%GODOT_EXE%" goto godot_missing

echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] PROJECT=%CD%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo.
echo ============================================================
echo [5%%] STAGE=NATIVE_RELEASE_BUILD
echo [INFO] 최신 Rust 변경을 Godot에서 사용할 release DLL에 반영합니다.
echo ============================================================
call "native\build_windows.bat" > "%NATIVE_BUILD_LOG%" 2>&1
set "NATIVE_BUILD_RC=%ERRORLEVEL%"
cd /d "%~dp0.."
echo [INFO] NATIVE_BUILD_EXIT_CODE=%NATIVE_BUILD_RC%
if not "%NATIVE_BUILD_RC%"=="0" goto native_build_failed

echo.
echo ============================================================
echo [15%%] STAGE=INTERACTIVE_GAME
echo [INFO] 게임을 실행합니다.
echo [INFO] 선수 커리어에 진입해 훈련을 최소 1회 진행한 뒤 선수 정보 화면에서 키/몸무게를 수정하고 저장하세요.
echo [INFO] 사진 변경도 확인할 수 있습니다.
echo [INFO] 수정 및 저장을 마친 뒤 게임을 정상 종료하면 자동 검증을 시작합니다.
echo [INFO] MATCH_SIMULATION=NOT_REQUIRED
echo ============================================================

"%GODOT_EXE%" --path "%CD%" > "%GAME_LOG%" 2>&1
set "GAME_RC=%ERRORLEVEL%"
echo [INFO] GAME_EXIT_CODE=%GAME_RC%

echo.
echo ============================================================
echo [65%%] STAGE=POST_EXIT_PIPELINE_VERIFY
echo [INFO] 게임 종료 후 저장된 커리어 데이터를 검증합니다.
echo ============================================================
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_player_body_attribute_pipeline.gd" > "%VERIFY_LOG%" 2>&1
set "VERIFY_RC=%ERRORLEVEL%"
echo [INFO] VERIFY_EXIT_CODE=%VERIFY_RC%

echo.
echo ============================================================
echo [85%%] STAGE=RUST_BODY_SKILL_MAPPING_TEST
echo [INFO] Open Football 능력치 변환 및 신체 정보 네이티브 객체 전달 테스트를 실행합니다.
echo ============================================================
pushd "%CD%\native"
cargo test --lib body_attribute > "%NATIVE_TEST_LOG%" 2>&1
set "NATIVE_TEST_RC=%ERRORLEVEL%"
popd
echo [INFO] NATIVE_TEST_EXIT_CODE=%NATIVE_TEST_RC%

(

  echo FC_SIM PLAYER BODY ATTRIBUTE PIPELINE
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo GAME_EXIT_CODE=%GAME_RC%
  echo VERIFY_EXIT_CODE=%VERIFY_RC%
  echo NATIVE_BUILD_EXIT_CODE=%NATIVE_BUILD_RC%
  echo NATIVE_TEST_EXIT_CODE=%NATIVE_TEST_RC%
  echo.
  echo ==================== GAME RUNTIME LOG ====================
  echo ==================== NATIVE RELEASE BUILD ====================
  type "%NATIVE_BUILD_LOG%"
  echo.
  type "%GAME_LOG%"
  echo.
  echo ==================== POST-EXIT VERIFICATION LOG ====================
  type "%VERIFY_LOG%"
  echo.
  echo ==================== RUST BODY SKILL TEST ====================
  type "%NATIVE_TEST_LOG%"
) > "%LOG%"

if not "%GAME_RC%"=="0" goto game_failed
if not "%VERIFY_RC%"=="0" goto verify_failed
if not "%NATIVE_TEST_RC%"=="0" goto native_test_failed
findstr /C:"training_growth_preserved=true" "%GAME_LOG%" >nul
if errorlevel 1 goto body_edit_marker_failed
findstr /C:"training_sessions=0 attribute_xp_keys=0 history_entries=0" "%GAME_LOG%" >nul
if not errorlevel 1 goto growth_fixture_missing
findstr /C:"CareerBodySkillRuntimeObject" "%VERIFY_LOG%" >nul
if errorlevel 1 goto native_body_skill_marker_failed
powershell -NoProfile -ExecutionPolicy Bypass -Command "$raw=Get-Content -LiteralPath '%VERIFY_LOG%' -Raw; $expected=[regex]::Match($raw,'\[PlayerBodyPipeline\] PLAYER .*?height_cm=(\d+) weight_kg=(\d+)'); $actual=[regex]::Match($raw,'\[FC_Sim\]\[CareerBodySkillRuntimeObject\] .*?height_cm=(\d+) weight_kg=(\d+)'); if (!$expected.Success -or !$actual.Success -or $expected.Groups[1].Value -ne $actual.Groups[1].Value -or $expected.Groups[2].Value -ne $actual.Groups[2].Value) { exit 1 }"
if errorlevel 1 goto native_body_measurement_mismatch
findstr /C:"RESULT=PASS" "%VERIFY_LOG%" >nul
if errorlevel 1 goto marker_failed

echo.
echo [100%%] PLAYER_BODY_ATTRIBUTE_PIPELINE_VERIFY_OK
echo [PASS] 게임 종료 후 저장 데이터 검증 완료
echo LOG=%LOG%
echo GAME_LOG=%GAME_LOG%
echo VERIFY_LOG=%VERIFY_LOG%
echo NATIVE_TEST_LOG=%NATIVE_TEST_LOG%
exit /b 0

:godot_missing
echo FAILED STAGE: GODOT_DISCOVERY
echo EXIT_CODE: 2
echo CAUSE: Godot 4.7.2 executable not found: %GODOT_EXE%
exit /b 2

:game_failed
echo FAILED STAGE: INTERACTIVE_GAME
echo EXIT_CODE: %GAME_RC%
echo CAUSE: 게임이 정상 종료 코드로 끝나지 않았습니다.
echo LOG: %LOG%
call :show_tail
exit /b %GAME_RC%

:verify_failed
echo FAILED STAGE: POST_EXIT_PIPELINE_VERIFY
echo EXIT_CODE: %VERIFY_RC%
echo CAUSE: 게임 종료 후 저장된 선수 데이터 검증에 실패했습니다.
echo LOG: %LOG%
call :show_tail
exit /b %VERIFY_RC%

:marker_failed
echo FAILED STAGE: VERIFY_RESULT
echo EXIT_CODE: 1
echo CAUSE: Success marker missing.
echo LOG: %LOG%
call :show_tail
exit /b 1

:show_tail
if exist "%LOG%" powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 100"
exit /b 0

:native_build_failed
echo FAILED STAGE: NATIVE_RELEASE_BUILD
echo EXIT_CODE: %NATIVE_BUILD_RC%
echo CAUSE: Native release DLL build failed.
echo LOG: %NATIVE_BUILD_LOG%
if exist "%NATIVE_BUILD_LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%NATIVE_BUILD_LOG%' -Tail 60"
exit /b %NATIVE_BUILD_RC%

:native_test_failed
echo FAILED STAGE: RUST_BODY_ATTRIBUTE_HYDRATION_TEST
echo EXIT_CODE: %NATIVE_TEST_RC%
echo CAUSE: Open Football body attribute mapping or native player hydration test failed.
echo LOG: %NATIVE_TEST_LOG%
call :show_tail
exit /b %NATIVE_TEST_RC%

:body_edit_marker_failed
echo FAILED STAGE: INTERACTIVE_BODY_EDIT
echo EXIT_CODE: 1
echo CAUSE: No PLAYER_BODY_EDIT_SAVED marker found. Edit and save height/weight before closing the game.
echo LOG: %GAME_LOG%
call :show_tail
exit /b 1

:native_body_measurement_mismatch
echo FAILED STAGE: NATIVE_BODY_MEASUREMENT_MATCH
echo EXIT_CODE: 1
echo CAUSE: Saved career height/weight differ from the final native Open Football Player object.
echo LOG: %VERIFY_LOG%
call :show_tail
exit /b 1

:native_body_skill_marker_failed
echo FAILED STAGE: NATIVE_BODY_SKILL_RUNTIME
echo EXIT_CODE: 1
echo CAUSE: Native runtime did not emit the final career body skill values.
echo LOG: %VERIFY_LOG%
call :show_tail
exit /b 1

:growth_fixture_missing
echo FAILED STAGE: TRAINING_GROWTH_FIXTURE
echo EXIT_CODE: 1
echo CAUSE: No prior training XP/history was present during the body edit. Complete at least one training session, then edit and save height/weight.
echo LOG: %GAME_LOG%
call :show_tail
exit /b 1

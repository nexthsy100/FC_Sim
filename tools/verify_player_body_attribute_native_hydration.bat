@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"

set "GODOT_EXE=D:\godot\Godot_v472.exe"
set "LOG=%CD%\Log\player_body_attribute_native_hydration_verify.txt"
set "VERIFY_LOG=%CD%\Log\player_body_attribute_native_hydration_headless.txt"
set "NATIVE_TEST_LOG=%CD%\Log\player_body_attribute_native_hydration_test.txt"
set "NATIVE_BUILD_LOG=%CD%\Log\player_body_attribute_native_hydration_build.txt"
set "BODY_CHECK_LOG=%CD%\Log\player_body_attribute_native_hydration_body_check.txt"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] Native career body hydration verification
if not exist "%GODOT_EXE%" goto godot_missing

echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] PROJECT=%CD%
echo [INFO] BRANCH=upgrade/open-football-2.0.0
echo [INFO] INTERACTIVE_GAME=NOT_REQUIRED
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED

echo.
echo ============================================================
echo [10%%] STAGE=NATIVE_RELEASE_BUILD
echo [INFO] Rust 네이티브 변경을 release DLL에 반영합니다.
echo ============================================================
call "native\build_windows.bat" > "%NATIVE_BUILD_LOG%" 2>&1
set "BUILD_RC=%ERRORLEVEL%"
cd /d "%~dp0.."
echo [INFO] BUILD_EXIT_CODE=%BUILD_RC%
if not "%BUILD_RC%"=="0" goto build_failed

echo.
echo ============================================================
echo [45%%] STAGE=HEADLESS_NATIVE_BODY_VERIFY
echo [INFO] 저장된 커리어의 키/몸무게를 실제 네이티브 Player 객체와 비교합니다.
echo ============================================================
"%GODOT_EXE%" --headless --path "%CD%" --script "res://tools/verify_player_body_attribute_pipeline.gd" > "%VERIFY_LOG%" 2>&1
set "VERIFY_RC=%ERRORLEVEL%"
echo [INFO] VERIFY_EXIT_CODE=%VERIFY_RC%

echo.
echo ============================================================
echo [75%%] STAGE=RUST_BODY_ATTRIBUTE_TESTS
echo [INFO] 능력치 변환과 float JSON 신체정보의 네이티브 객체 전달을 검증합니다.
echo ============================================================
pushd "%CD%\native"
cargo test --lib body_attribute > "%NATIVE_TEST_LOG%" 2>&1
set "TEST_RC=%ERRORLEVEL%"
popd
echo [INFO] TEST_EXIT_CODE=%TEST_RC%

(
  echo FC_SIM NATIVE CAREER BODY HYDRATION VERIFICATION
  echo DATE=%DATE% TIME=%TIME%
  echo BRANCH=upgrade/open-football-2.0.0
  echo INTERACTIVE_GAME=NOT_REQUIRED
  echo MATCH_SIMULATION=NOT_EXECUTED
  echo BUILD_EXIT_CODE=%BUILD_RC%
  echo VERIFY_EXIT_CODE=%VERIFY_RC%
  echo TEST_EXIT_CODE=%TEST_RC%
  echo.
  echo ==================== NATIVE RELEASE BUILD ====================
  type "%NATIVE_BUILD_LOG%"
  echo.
  echo ==================== HEADLESS NATIVE BODY VERIFICATION ====================
  type "%VERIFY_LOG%"
  echo.
  echo ==================== RUST BODY ATTRIBUTE TESTS ====================
  type "%NATIVE_TEST_LOG%"
  echo.
  echo ==================== SAVED PROFILE VS NATIVE PLAYER BODY CHECK ====================
  if exist "%BODY_CHECK_LOG%" type "%BODY_CHECK_LOG%"
) > "%LOG%"

if not "%VERIFY_RC%"=="0" goto verify_failed
if not "%TEST_RC%"=="0" goto test_failed
findstr /C:"NATIVE_PAYLOAD_BODY_MATCH=PASS" "%VERIFY_LOG%" >nul
if errorlevel 1 goto payload_body_marker_failed
findstr /C:"CareerBodySkillRuntimeObject" "%VERIFY_LOG%" >nul
if errorlevel 1 goto native_object_marker_failed
powershell -NoProfile -ExecutionPolicy Bypass -Command "$raw=Get-Content -LiteralPath '%VERIFY_LOG%' -Raw; $expected=[regex]::Match($raw,'\[PlayerBodyPipeline\] PLAYER .*?height_cm=(\d+) weight_kg=(\d+)'); $actual=[regex]::Match($raw,'\[FC_Sim\]\[CareerBodySkillRuntimeObject\] .*?height_cm=(\d+) weight_kg=(\d+)'); if (($expected.Success -eq $false) -or ($actual.Success -eq $false) -or ($expected.Groups[1].Value -ne $actual.Groups[1].Value) -or ($expected.Groups[2].Value -ne $actual.Groups[2].Value)) { Write-Output 'BODY_MEASUREMENT_MATCH=FAIL'; exit 1 }; Write-Output ('BODY_MEASUREMENT_MATCH=PASS height_cm=' + $actual.Groups[1].Value + ' weight_kg=' + $actual.Groups[2].Value)" > "%BODY_CHECK_LOG%" 2>&1
findstr /C:"BODY_MEASUREMENT_MATCH=PASS" "%BODY_CHECK_LOG%" >nul
if errorlevel 1 goto body_measurement_mismatch
type "%BODY_CHECK_LOG%" >> "%LOG%"
findstr /C:"career_player_body_attribute_float_values_survive_native_roster_injection ... ok" "%NATIVE_TEST_LOG%" >nul
if errorlevel 1 goto integration_test_missing
findstr /C:"career_player_body_attributes_reach_open_football_match_player_snapshot ... ok" "%NATIVE_TEST_LOG%" >nul
if errorlevel 1 goto match_player_snapshot_test_missing
findstr /C:"RESULT=PASS" "%VERIFY_LOG%" >nul
if errorlevel 1 goto result_marker_missing

echo.
echo [100%%] PASS: NATIVE_CAREER_BODY_HYDRATION_VERIFIED
echo [PASS] 저장된 신체정보와 Open Football 네이티브 Player 객체 일치
echo [PASS] Rust body attribute mapping and float-JSON integration tests
echo [INFO] MATCH_SIMULATION=NOT_EXECUTED
echo LOG=%LOG%
echo VERIFY_LOG=%VERIFY_LOG%
echo NATIVE_TEST_LOG=%NATIVE_TEST_LOG%
exit /b 0

:godot_missing
echo FAILED STAGE: GODOT_DISCOVERY
echo EXIT_CODE: 2
echo CAUSE: Godot 4.7.2 executable not found: %GODOT_EXE%
exit /b 2

:build_failed
echo FAILED STAGE: NATIVE_RELEASE_BUILD
echo EXIT_CODE: %BUILD_RC%
echo CAUSE: Release DLL rebuild failed.
echo LOG: %NATIVE_BUILD_LOG%
if exist "%NATIVE_BUILD_LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%NATIVE_BUILD_LOG%' -Tail 60"
exit /b %BUILD_RC%

:verify_failed
echo FAILED STAGE: HEADLESS_NATIVE_BODY_VERIFY
echo EXIT_CODE: %VERIFY_RC%
echo CAUSE: Saved profile/payload/native lineup verification failed.
echo LOG: %VERIFY_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%VERIFY_LOG%' -Tail 80"
exit /b %VERIFY_RC%

:test_failed
echo FAILED STAGE: RUST_BODY_ATTRIBUTE_TESTS
echo EXIT_CODE: %TEST_RC%
echo CAUSE: Rust body attribute or native hydration test failed.
echo LOG: %NATIVE_TEST_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%NATIVE_TEST_LOG%' -Tail 80"
exit /b %TEST_RC%

:payload_body_marker_failed
echo FAILED STAGE: NATIVE_PAYLOAD_BODY
echo EXIT_CODE: 1
echo CAUSE: Career body measurements did not survive the Godot native payload.
echo LOG: %VERIFY_LOG%
exit /b 1

:native_object_marker_failed
echo FAILED STAGE: NATIVE_PLAYER_OBJECT
echo EXIT_CODE: 1
echo CAUSE: Final Open Football Player object diagnostic is missing.
echo LOG: %VERIFY_LOG%
exit /b 1

:body_measurement_mismatch
echo FAILED STAGE: BODY_MEASUREMENT_MATCH
echo EXIT_CODE: 1
echo CAUSE: Saved career height/weight differ from the final native Player object.
echo LOG: %VERIFY_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%VERIFY_LOG%' -Tail 80"
exit /b 1

:integration_test_missing
echo FAILED STAGE: RUST_BODY_HYDRATION_INTEGRATION_TEST
echo EXIT_CODE: 1
echo CAUSE: Float JSON body measurement integration test did not pass.
echo LOG: %NATIVE_TEST_LOG%
exit /b 1

:match_player_snapshot_test_missing
echo FAILED STAGE: MATCH_PLAYER_BODY_SNAPSHOT_TEST
echo EXIT_CODE: 1
echo CAUSE: Career body attributes did not pass through the Open Football Player-to-MatchPlayer conversion test.
echo LOG: %NATIVE_TEST_LOG%
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%NATIVE_TEST_LOG%' -Tail 80"
exit /b 1

:result_marker_missing
echo FAILED STAGE: HEADLESS_VERIFY_RESULT
echo EXIT_CODE: 1
echo CAUSE: Headless verification success marker missing.
echo LOG: %VERIFY_LOG%
exit /b 1

@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
    exit /b 1
)
if not exist "Log" mkdir "Log"
set "START_LOG=%CD%\Log\project_launch_smoke.txt"
set "PREP_LOG=%CD%\Log\project_match_preparation_smoke.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

echo [0%%] FC_Sim 실제 프로젝트 실행 스모크 테스트 시작
echo [INFO] 실제 저장 프로필/일정을 읽지만 파일을 변경하지 않습니다.
echo [INFO] 경기 시뮬레이션, 경기 시계 진행, 경기 결과 저장은 실행하지 않습니다.
if not defined GODOT_EXE (
    set "RC=2"
    set "FAIL_STAGE=GODOT_DISCOVERY"
    set "FAIL_CAUSE=Godot 4.7.2 실행 파일을 찾지 못했습니다. GODOT_EXE 환경변수를 지정하세요."
    goto :fail
)
if not exist "%GODOT_EXE%" (
    set "RC=2"
    set "FAIL_STAGE=GODOT_PATH_CHECK"
    set "FAIL_CAUSE=Godot 실행 파일이 없습니다: %GODOT_EXE%"
    goto :fail
)
if not exist "tools\verify_project_match_preparation.gd" (
    set "RC=2"
    set "FAIL_STAGE=SMOKE_SCRIPT_CHECK"
    set "FAIL_CAUSE=경기 준비 스모크 테스트 스크립트를 찾지 못했습니다."
    goto :fail
)

echo [15%%] STAGE=PROJECT_MAIN_SCENE_BOOT
> "%START_LOG%" echo [FC_Sim] Actual project main-scene startup smoke test
"%GODOT_EXE%" --headless --path "%CD%" --quit-after 60 >> "%START_LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    set "FAIL_STAGE=PROJECT_MAIN_SCENE_BOOT"
    set "FAIL_CAUSE=Godot가 메인 프로젝트 장면 실행 중 비정상 종료했습니다."
    goto :fail_start
)
findstr /C:"[CareerUI] GAME_START_READY" "%START_LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    set "FAIL_STAGE=GAME_START_READY_MARKER"
    set "FAIL_CAUSE=게임 시작 화면 준비 완료 마커가 없습니다."
    goto :fail_start
)
echo [45%%] PROJECT_MAIN_SCENE_BOOT_OK

echo [55%%] STAGE=CAREER_AND_MATCH_PREPARATION
> "%PREP_LOG%" echo [FC_Sim] Career data and match-preparation smoke test
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_project_match_preparation.gd" >> "%PREP_LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    set "FAIL_STAGE=CAREER_AND_MATCH_PREPARATION"
    set "FAIL_CAUSE=커리어 데이터, 선발 미리보기 또는 경기 준비 화면 검증이 실패했습니다."
    goto :fail_prep
)
findstr /C:"PROJECT_MATCH_PREPARATION_OK" "%PREP_LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    set "FAIL_STAGE=MATCH_PREPARATION_SUCCESS_MARKER"
    set "FAIL_CAUSE=경기 준비 스모크 테스트 성공 마커가 없습니다."
    goto :fail_prep
)
echo [100%%] PROJECT_LAUNCH_SMOKE_OK
echo [INFO] 메인 화면, 커리어/일정 데이터, Open Football 선발 미리보기, 11명 배치, 경기 준비 버튼을 확인했습니다.
echo [INFO] 실제 경기는 시작하지 않았습니다.
echo MAIN_LOG=%START_LOG%
echo PREPARATION_LOG=%PREP_LOG%
exit /b 0

:fail_start
echo.
echo ========================================
echo FAILED STAGE: !FAIL_STAGE!
echo EXIT_CODE: !RC!
echo CAUSE: !FAIL_CAUSE!
echo ----- MAIN LOG TAIL (last 50 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%START_LOG%' -Tail 50"
echo ========================================
exit /b !RC!

:fail_prep
echo.
echo ========================================
echo FAILED STAGE: !FAIL_STAGE!
echo EXIT_CODE: !RC!
echo CAUSE: !FAIL_CAUSE!
echo ----- PREPARATION LOG TAIL (last 70 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%PREP_LOG%' -Tail 70"
echo ========================================
exit /b !RC!

:fail
echo [FAIL] STAGE=!FAIL_STAGE! EXIT_CODE=!RC! CAUSE=!FAIL_CAUSE!
exit /b !RC!

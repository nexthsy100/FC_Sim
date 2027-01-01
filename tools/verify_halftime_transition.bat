@echo off
setlocal EnableExtensions
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
    exit /b 1
)
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=manual"
if not exist "Log" mkdir "Log"
set "RUN_LOG_DIR=%CD%\Log\%STAMP%"
if exist "%RUN_LOG_DIR%" set "RUN_LOG_DIR=%CD%\Log\%STAMP%_%RANDOM%"
if not exist "%RUN_LOG_DIR%" mkdir "%RUN_LOG_DIR%"
if not exist "%RUN_LOG_DIR%" (
    echo [FAIL] STAGE=CREATE_LOG_DIRECTORY EXIT_CODE=5 CAUSE=Cannot create timestamped Log folder
    exit /b 5
)
echo [0%%] 전반 종료 - 하프타임 팝업 연결 검증 시작
echo [INFO] 전체 경기 시뮬레이션과 경기 시간 진행은 실행하지 않습니다.
echo [INFO] LOG_DIRECTORY=%RUN_LOG_DIR%
echo [20%%] STAGE=ENGINE_FIRST_HALF_TO_HALFTIME
call tools\verify_halftime_engine_tests.bat "%RUN_LOG_DIR%"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo [FAIL] STAGE=ENGINE_FIRST_HALF_TO_HALFTIME EXIT_CODE=%RC% CAUSE=엔진 전반 종료 상태 전환 테스트 실패
    exit /b %RC%
)
echo [70%%] STAGE=GODOT_HALFTIME_POPUP
call tools\verify_halftime_transition_ui.bat "%RUN_LOG_DIR%"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo [FAIL] STAGE=GODOT_HALFTIME_POPUP EXIT_CODE=%RC% CAUSE=하프타임 팝업 UI 연결 테스트 실패
    exit /b %RC%
)
echo [100%%] HALFTIME_TRANSITION_VERIFICATION_OK
echo [INFO] 엔진 FirstHalf -> HalfTime 전환 및 실제 경기 화면 팝업 연결을 각각 검증했습니다.
echo [INFO] 엔진 테스트와 UI 테스트는 독립 검증이며, 실제 경기 플레이는 실행하지 않았습니다.
echo LOG_DIRECTORY=%RUN_LOG_DIR%
exit /b 0

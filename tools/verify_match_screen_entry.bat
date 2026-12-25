@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
    exit /b 1
)
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\match_screen_entry_smoke.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

echo [0%%] 경기 화면 진입 초기화/렌더링 스모크 테스트
echo [INFO] 실제 경기 세션을 생성하지 않으며 경기 시뮬레이션/시계 진행/결과 저장을 실행하지 않습니다.
if not defined GODOT_EXE (
    set "RC=2"
    set "FAIL_STAGE=GODOT_DISCOVERY"
    set "FAIL_CAUSE=Godot 4.7.2 실행 파일을 찾지 못했습니다. GODOT_EXE를 지정하세요."
    goto :fail
)
if not exist "%GODOT_EXE%" (
    set "RC=2"
    set "FAIL_STAGE=GODOT_PATH_CHECK"
    set "FAIL_CAUSE=Godot 실행 파일이 없습니다: %GODOT_EXE%"
    goto :fail
)
if not exist "tools\verify_match_screen_entry.gd" (
    set "RC=2"
    set "FAIL_STAGE=SCRIPT_CHECK"
    set "FAIL_CAUSE=경기 화면 진입 검증 스크립트가 없습니다."
    goto :fail
)

echo [15%%] STAGE=MATCH_SCREEN_ENTRY
> "%LOG%" echo [FC_Sim] Match screen entry initialization and rendering smoke test
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_match_screen_entry.gd" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    set "FAIL_STAGE=MATCH_SCREEN_ENTRY"
    set "FAIL_CAUSE=경기 화면 초기화/선발 렌더링/초기 상태 검증이 실패했습니다."
    goto :fail_log
)
findstr /C:"MATCH_SCREEN_ENTRY_OK" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    set "FAIL_STAGE=SUCCESS_MARKER"
    set "FAIL_CAUSE=경기 화면 진입 성공 마커가 없습니다."
    goto :fail_log
)
echo [100%%] MATCH_SCREEN_ENTRY_SMOKE_OK
echo [INFO] 경기 화면, 선발 11명, 포지션 좌표, 실시간 API, 공/시계/점수 초기값을 확인했습니다.
echo [INFO] 실제 킥오프와 경기 세션 생성은 실행하지 않았습니다.
echo LOG=%LOG%
exit /b 0

:fail_log
echo.
echo ========================================
echo FAILED STAGE: !FAIL_STAGE!
echo EXIT_CODE: !RC!
echo CAUSE: !FAIL_CAUSE!
echo ----- LOG TAIL (last 70 lines) -----
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 70"
echo ========================================
exit /b !RC!

:fail
echo [FAIL] STAGE=!FAIL_STAGE! EXIT_CODE=!RC! CAUSE=!FAIL_CAUSE!
exit /b !RC!

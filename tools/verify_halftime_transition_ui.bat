@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
    echo [FAIL] STAGE=REPO_ROOT EXIT_CODE=1 CAUSE=Cannot enter repository root
    exit /b 1
)
set "RUN_LOG_DIR=%~1"
if not defined RUN_LOG_DIR (
    for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
    if not defined STAMP set "STAMP=manual"
    if not exist "Log" mkdir "Log"
    set "RUN_LOG_DIR=%CD%\Log\%STAMP%"
    if exist "!RUN_LOG_DIR!" set "RUN_LOG_DIR=%CD%\Log\%STAMP%_!RANDOM!"
)
if not exist "!RUN_LOG_DIR!" mkdir "!RUN_LOG_DIR!"
if not exist "!RUN_LOG_DIR!" (
    echo [FAIL] STAGE=CREATE_LOG_DIRECTORY EXIT_CODE=5 CAUSE=Cannot create timestamped Log folder
    exit /b 5
)
set "LOG=!RUN_LOG_DIR!\halftime_transition_ui.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"
> "%LOG%" echo [FC_Sim] Half-time engine-to-popup UI transition verification
>> "%LOG%" echo [INFO] No match simulation is run; a synthetic halftime snapshot is passed to the real screen handler.
echo [0%%] 하프타임 UI 연결 검증 시작
if not defined GODOT_EXE (
    set "RC=2"
    call :fail GODOT_DISCOVERY !RC! "Godot 4.7.2 실행 파일을 찾지 못했습니다. GODOT_EXE 환경변수를 지정하세요."
    exit /b !RC!
)
if not exist "%GODOT_EXE%" (
    set "RC=2"
    call :fail GODOT_PATH_CHECK !RC! "Godot 실행 파일이 없습니다: %GODOT_EXE%"
    exit /b !RC!
)
if not exist "tools\verify_halftime_transition_ui.gd" (
    set "RC=2"
    call :fail UI_TEST_SCRIPT_CHECK !RC! "하프타임 UI 검증 스크립트를 찾지 못했습니다."
    exit /b !RC!
)
echo [25%%] STAGE=GODOT_HALFTIME_UI_TRANSITION
echo [INFO] GODOT_EXE=%GODOT_EXE%
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_halftime_transition_ui.gd" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    call :fail GODOT_HALFTIME_UI_TRANSITION !RC! "실제 경기 화면의 하프타임 팝업 처리 검증이 실패했습니다."
    exit /b !RC!
)
findstr /C:"HALFTIME_UI_TRANSITION_OK" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail UI_SUCCESS_MARKER !RC! "하프타임 UI 성공 마커가 없습니다."
    exit /b !RC!
)
echo [100%%] HALFTIME_UI_TRANSITION_OK
echo [INFO] 팝업 표시, 선수 이동 중 시작 버튼 비활성, 중복 팝업 방지를 확인했습니다.
echo LOG=%LOG%
echo LOG_DIRECTORY=!RUN_LOG_DIR!
exit /b 0

:fail
set "FAIL_STAGE=%~1"
set "FAIL_CODE=%~2"
set "FAIL_CAUSE=%~3"
>> "%LOG%" echo [FAIL] STAGE=!FAIL_STAGE! EXIT_CODE=!FAIL_CODE! CAUSE=!FAIL_CAUSE!
echo.
echo ========================================
echo FAILED STAGE: !FAIL_STAGE!
echo EXIT_CODE: !FAIL_CODE!
echo CAUSE: !FAIL_CAUSE!
echo ----- LOG TAIL (last 50 lines) -----
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
echo ========================================
exit /b !FAIL_CODE!

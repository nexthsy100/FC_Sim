@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if not exist "Log" mkdir "Log"
set "LOG=%CD%\Log\halftime_godot_parse_verify.txt"
set "GODOT_EXE=%GODOT_EXE%"
if not defined GODOT_EXE if exist "D:\godot\Godot_v472.exe" set "GODOT_EXE=D:\godot\Godot_v472.exe"
if not defined GODOT_EXE if exist "D:\Godot_v472.exe" set "GODOT_EXE=D:\Godot_v472.exe"
if not defined GODOT_EXE for %%G in (godot.exe) do set "GODOT_EXE=%%~$PATH:G"

> "%LOG%" echo [FC_Sim] Half-time Godot script parse verification
>> "%LOG%" echo [INFO] Editor headless scan only. No match scene or simulation is started.
echo [0%%] 하프타임 Godot 스크립트 검사 시작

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
if not exist "scripts\screens\match_start.gd" (
    set "RC=2"
    call :fail TARGET_SCRIPT_CHECK !RC! "scripts\screens\match_start.gd 파일을 찾지 못했습니다."
    exit /b !RC!
)

echo [25%%] STAGE=GODOT_HEADLESS_EDITOR_SCAN
echo [INFO] GODOT_EXE=%GODOT_EXE%
echo [INFO] 프로젝트 클래스 캐시 및 리소스 스캔
echo [INFO] 경기 시뮬레이션은 실행하지 않습니다.
"%GODOT_EXE%" --headless --editor --path "%CD%" --quit > "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    call :fail GODOT_HEADLESS_EDITOR_SCAN !RC! "Godot 프로젝트 스캔이 비정상 종료했습니다."
    exit /b !RC!
)

echo [60%%] STAGE=EXPLICIT_TARGET_SCRIPT_LOAD
"%GODOT_EXE%" --headless --path "%CD%" --script "tools/verify_halftime_godot_parse.gd" >> "%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if not "!RC!"=="0" (
    call :fail EXPLICIT_TARGET_SCRIPT_LOAD !RC! "match_start.gd 명시적 ResourceLoader 파싱/로드에 실패했습니다."
    exit /b !RC!
)
findstr /C:"HALFTIME_TARGET_SCRIPT_LOAD_OK" "%LOG%" >nul
if errorlevel 1 (
    set "RC=1"
    call :fail TARGET_SCRIPT_SUCCESS_MARKER !RC! "대상 스크립트의 명시적 로드 성공 마커가 없습니다."
    exit /b !RC!
)

echo [85%%] STAGE=GDSCRIPT_PARSE_ERROR_SCAN
findstr /I /C:"SCRIPT ERROR:" /C:"Parse Error" /C:"Failed to load script" "%LOG%" >nul
if not errorlevel 1 (
    set "RC=1"
    call :fail GDSCRIPT_PARSE_ERROR_SCAN !RC! "Godot 로그에서 스크립트 파싱 또는 로드 오류가 발견됐습니다."
    exit /b !RC!
)

echo [100%%] HALFTIME_GODOT_PARSE_CHECK_OK
echo LOG=%LOG%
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

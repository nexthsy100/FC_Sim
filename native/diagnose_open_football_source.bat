@echo off
setlocal EnableExtensions EnableDelayedExpansion

rem FC_Sim Open Football source diagnostic. No DLL build or match simulation.
pushd "%~dp0.." || (
    echo [ERROR] STAGE=ENTER_PROJECT EXIT_CODE=1 CAUSE=Cannot enter project root.
    exit /b 1
)
set "PROJECT=%CD%"
set "LOG_DIR=%PROJECT%\Log"
set "LOG_FILE=%LOG_DIR%\open_football_source_diagnostic.txt"
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%" >nul 2>&1

call :main > "%LOG_FILE%" 2>&1
set "RC=%ERRORLEVEL%"
type "%LOG_FILE%"
echo.
if not "%RC%"=="0" (
    echo [ERROR] STAGE=OPEN_FOOTBALL_SOURCE_DIAGNOSTIC EXIT_CODE=%RC%
    echo [ERROR] DETAILS=%LOG_FILE%
) else (
    echo [PASS] STAGE=OPEN_FOOTBALL_SOURCE_DIAGNOSTIC
)
echo [INFO] LOG=%LOG_FILE%
popd
echo.
pause
exit /b %RC%

:main
echo [0%%] FC_Sim Open Football source diagnostic
echo [5%%] STAGE=PROJECT_ROOT
echo PROJECT=%PROJECT%
echo EXPECTED_VENDOR=%PROJECT%\vendor\open-football
echo.

echo [15%%] STAGE=SUBMODULE_STATUS
git -C "%PROJECT%" submodule status -- vendor/open-football
set "SUBMODULE_RC=!ERRORLEVEL!"
if not "!SUBMODULE_RC!"=="0" echo [WARN] git submodule status returned !SUBMODULE_RC!.
echo.

echo [25%%] STAGE=VENDOR_DIRECTORY
if not exist "%PROJECT%\vendor\open-football\." (
    echo [ERROR] VENDOR_DIRECTORY_MISSING
    echo [CAUSE] vendor\open-football is absent at repository root.
    echo [NEXT] Run: git submodule update --init --recursive vendor/open-football
    exit /b 2
)
echo [PASS] vendor\open-football directory exists.
git -C "%PROJECT%\vendor\open-football" rev-parse --show-toplevel
if errorlevel 1 (
    echo [ERROR] VENDOR_NOT_INITIALIZED
    echo [CAUSE] Directory exists but is not a valid Git working tree.
    echo [NEXT] Run: git submodule update --init --recursive vendor/open-football
    exit /b 3
)
echo.

echo [40%%] STAGE=VERIFY_LIFECYCLE_PATH
set "LIFECYCLE=%PROJECT%\vendor\open-football\src\core\src\match\engine\engine\run\lifecycle.rs"
echo EXPECTED_LIFECYCLE=%LIFECYCLE%
if not exist "%LIFECYCLE%" (
    echo [ERROR] LIFECYCLE_FILE_MISSING
    echo [INFO] Searching for lifecycle.rs under Open Football match source...
    where /r "%PROJECT%\vendor\open-football\src\core\src\match" lifecycle.rs 2>nul
    exit /b 5
)
echo [PASS] lifecycle.rs exists.
echo.

echo [50%%] STAGE=VERIFY_SESSION_TRACE_MARKER
findstr /n /C:"stage=SESSION_ADVANCE_ENTER" "%LIFECYCLE%"
if errorlevel 1 (
    echo [ERROR] SESSION_TRACE_MARKER_MISSING
    echo [CAUSE] Expected session-boundary trace marker is absent from lifecycle.rs.
    echo [INFO] File path is valid; this is a source revision/content issue, not a path issue.
    exit /b 6
)
echo [PASS] SESSION_ADVANCE_ENTER marker found.
echo.

echo [65%%] STAGE=BUILD_SCRIPT_PATH_AUDIT
if not exist "%PROJECT%\native\build_season1_release.bat" (
    echo [ERROR] BUILD_SCRIPT_MISSING
    exit /b 4
)
findstr /n /i /c:"PROJECT=" /c:"pushd" /c:"popd" /c:"lifecycle.rs" "%PROJECT%\native\build_season1_release.bat"
echo.

echo [80%%] STAGE=GIT_SUBMODULE_CONFIG
if exist "%PROJECT%\.gitmodules" type "%PROJECT%\.gitmodules"
echo.

echo [100%%] RESULT=PASS
echo [INFO] Source path and required session trace marker are both present.
echo [INFO] No DLL build or match simulation was started.
exit /b 0

@echo off
setlocal EnableExtensions EnableDelayedExpansion

rem FC_Sim Open Football source-path diagnostic.
rem This script is diagnostic only: it does NOT build the DLL or run a match.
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
    echo [CAUSE] vendor\open-football is absent at the repository root.
    echo [NEXT] Run: git submodule update --init --recursive vendor/open-football
    exit /b 2
)
echo [PASS] vendor\open-football directory exists.
git -C "%PROJECT%\vendor\open-football" rev-parse --show-toplevel
if errorlevel 1 (
    echo [ERROR] VENDOR_NOT_INITIALIZED
    echo [CAUSE] The directory exists but is not a valid Git working tree.
    echo [NEXT] Run: git submodule update --init --recursive vendor/open-football
    exit /b 3
)
echo.

echo [40%%] STAGE=EXPECTED_LIFECYCLE_PATH
set "LIFECYCLE=%PROJECT%\vendor\open-football\src\core\src\match\engine\engine\run\lifecycle.rs"
echo EXPECTED_LIFECYCLE=%LIFECYCLE%
if exist "%LIFECYCLE%" (
    echo [PASS] Expected lifecycle.rs exists.
) else (
    echo [WARN] Expected lifecycle.rs does not exist at the configured path.
    echo [INFO] Searching Open Football match source tree for lifecycle.rs...
    where /r "%PROJECT%\vendor\open-football\src\core\src\match" lifecycle.rs 2>nul
    if errorlevel 1 echo [INFO] No lifecycle.rs found under src\core\src\match.
)
echo.

echo [65%%] STAGE=BUILD_SCRIPT_PATH_AUDIT
if exist "%PROJECT%\native\build_season1_release.bat" (
    findstr /n /i /c:"PROJECT=" /c:"pushd" /c:"popd" /c:"lifecycle.rs" "%PROJECT%\native\build_season1_release.bat"
) else (
    echo [ERROR] native\build_season1_release.bat is missing.
    exit /b 4
)
echo.

echo [80%%] STAGE=GIT_SUBMODULE_CONFIG
if exist "%PROJECT%\.gitmodules" (
    type "%PROJECT%\.gitmodules"
) else (
    echo [WARN] .gitmodules is missing.
)
echo.

if exist "%LIFECYCLE%" (
    echo [100%%] RESULT=PASS
    exit /b 0
) else (
    echo [100%%] RESULT=SOURCE_PATH_MISSING
    echo [ERROR] STAGE=VERIFY_LIFECYCLE_SOURCE EXIT_CODE=5
    echo [ERROR] CAUSE=Open Football lifecycle.rs was not found at the expected path.
    echo [INFO] No build or simulation was started.
    exit /b 5
)

@echo off
setlocal EnableExtensions
chcp 65001 >nul

set "LOG_DIR=%~dp0"
for %%I in ("%LOG_DIR%..") do set "PROJECT_DIR=%%~fI"
set "OPEN_FOOTBALL_DIR=%PROJECT_DIR%\vendor\open-football"
set "STAMP="
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=unknown_time"
set "LOG_FILE=%LOG_DIR%verify_rust_environment_%STAMP%.txt"

if not exist "%LOG_DIR%" (
    echo [FAIL] Log directory not found: "%LOG_DIR%"
    exit /b 2
)
if not exist "%OPEN_FOOTBALL_DIR%\Cargo.toml" (
    echo [FAIL] Open Football workspace not found: "%OPEN_FOOTBALL_DIR%"
    exit /b 2
)

> "%LOG_FILE%" echo ============================================================
>>"%LOG_FILE%" echo FC_Sim Rust toolchain and lint environment diagnostic
>>"%LOG_FILE%" echo DATE=%DATE% %TIME%
>>"%LOG_FILE%" echo PROJECT_DIR=%PROJECT_DIR%
>>"%LOG_FILE%" echo OPEN_FOOTBALL_DIR=%OPEN_FOOTBALL_DIR%
>>"%LOG_FILE%" echo ============================================================
>>"%LOG_FILE%" echo.

cd /d "%OPEN_FOOTBALL_DIR%"
>>"%LOG_FILE%" echo [1/8] Current directory and project revision
cd >>"%LOG_FILE%" 2>&1
git -C "%PROJECT_DIR%" rev-parse HEAD >>"%LOG_FILE%" 2>&1
git -C "%PROJECT_DIR%" status --short >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo [2/8] where cargo
where cargo >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo [3/8] where rustc
where rustc >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo [4/8] where clippy-driver
where clippy-driver >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo [5/8] RUSTC environment variable
set RUSTC >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo [6/8] RUSTFLAGS environment variable
set RUSTFLAGS >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo [7/8] RUSTC_WORKSPACE_WRAPPER environment variable
set RUSTC_WORKSPACE_WRAPPER >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo [8/8] Compiler and Clippy versions
>>"%LOG_FILE%" echo --- rustc -Vv ---
rustc -Vv >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo RUSTC_VERSION_EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo --- cargo clippy -V ---
cargo clippy -V >>"%LOG_FILE%" 2>&1
>>"%LOG_FILE%" echo CLIPPY_VERSION_EXIT_CODE=%ERRORLEVEL%
>>"%LOG_FILE%" echo.

>>"%LOG_FILE%" echo ============================================================
>>"%LOG_FILE%" echo DIAGNOSTIC_COMPLETE
>>"%LOG_FILE%" echo No source files or environment settings were changed.
>>"%LOG_FILE%" echo ============================================================

echo.
echo Diagnostic log created:
echo "%LOG_FILE%"
echo.
echo Upload this log to GitHub under the repository Log folder.
pause
exit /b 0

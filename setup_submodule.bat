@echo off
setlocal
cd /d "%~dp0"

where git >nul 2>nul
if errorlevel 1 (
    echo [ERROR] Git is not installed or not available in PATH.
    pause
    exit /b 1
)

echo [FC_Sim] Initializing Open Football source...
git submodule update --init --recursive
if errorlevel 1 (
    echo [ERROR] Failed to initialize the Open Football submodule.
    pause
    exit /b 1
)

if not exist "vendor\open-football\src\core\Cargo.toml" (
    echo [ERROR] Open Football core crate was not found.
    pause
    exit /b 1
)

echo [FC_Sim] Checking Rust toolchain...
where cargo >nul 2>nul
if errorlevel 1 (
    echo [ERROR] Cargo was not found. Install Rust stable using rustup.
    pause
    exit /b 1
)

echo [FC_Sim] Building the in-process GDExtension...
call native\build_windows.bat
if errorlevel 1 (
    echo [ERROR] Native extension build failed. Review the compiler output above.
    pause
    exit /b 1
)

echo [FC_Sim] Setup and native extension build completed.
pause

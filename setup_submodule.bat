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

if not exist "vendor\open-football\Cargo.toml" (
    echo [ERROR] Cargo.toml was not found in vendor\open-football.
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

echo [FC_Sim] Building upstream Rust workspace...
cargo check --manifest-path "vendor\open-football\Cargo.toml"
if errorlevel 1 (
    echo [ERROR] Cargo check failed. Review the compiler output above.
    pause
    exit /b 1
)

echo [FC_Sim] Setup and compile check completed.
pause

@echo off
setlocal

rem Build the FC_Sim GDExtension for Android ARM64 (Godot 4.7 / Rust).
rem Requires Rust, rustup, and Android NDK r25+ with the Windows host toolchain.

set "PROJECT_ROOT=%~dp0.."
set "NATIVE_DIR=%~dp0"

rem Resolve the Android SDK location used by Android Studio.
if not defined ANDROID_NDK_HOME if defined ANDROID_NDK_ROOT set "ANDROID_NDK_HOME=%ANDROID_NDK_ROOT%"
if not defined ANDROID_SDK_ROOT if defined ANDROID_HOME set "ANDROID_SDK_ROOT=%ANDROID_HOME%"
if not defined ANDROID_SDK_ROOT if defined LOCALAPPDATA set "ANDROID_SDK_ROOT=%LOCALAPPDATA%\Android\Sdk"

rem If a specific NDK was not supplied, select the newest installed side-by-side NDK.
if not defined ANDROID_NDK_HOME if defined ANDROID_SDK_ROOT (
    for /f "delims=" %%D in ('dir /b /ad "%ANDROID_SDK_ROOT%\ndk" 2^>nul ^| sort /r') do (
        if not defined ANDROID_NDK_HOME set "ANDROID_NDK_HOME=%ANDROID_SDK_ROOT%\ndk\%%D"
    )
)
if not defined ANDROID_NDK_HOME (
    echo ERROR: Android NDK was not found.
    echo Checked: ANDROID_NDK_HOME, ANDROID_NDK_ROOT, ANDROID_SDK_ROOT\ndk,
    echo          ANDROID_HOME\ndk, and %%LOCALAPPDATA%%\Android\Sdk\ndk.
    echo Install "NDK (Side by side)" from Android Studio ^> SDK Manager ^> SDK Tools,
    echo or set ANDROID_NDK_HOME to the installed NDK version directory.
    exit /b 1
)
echo Using Android NDK: %ANDROID_NDK_HOME%

set "TOOLCHAIN=%ANDROID_NDK_HOME%\toolchains\llvm\prebuilt\windows-x86_64"
set "LINKER=%TOOLCHAIN%\bin\aarch64-linux-android24-clang.cmd"
if not exist "%LINKER%" (
    echo ERROR: Android ARM64 linker not found: %LINKER%
    exit /b 1
)

where rustup >nul 2>nul
if errorlevel 1 (
    echo ERROR: rustup is required to install the Android Rust target.
    exit /b 1
)

rustup target add aarch64-linux-android
if errorlevel 1 exit /b 1

set "CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=%LINKER%"
cd /d "%NATIVE_DIR%"

echo Building Android ARM64 debug GDExtension...
cargo build --target aarch64-linux-android --manifest-path Cargo.toml
if errorlevel 1 exit /b 1

echo Building Android ARM64 release GDExtension...
cargo build --release --target aarch64-linux-android --manifest-path Cargo.toml
if errorlevel 1 exit /b 1

if not exist "%PROJECT_ROOT%\bin\android\arm64\debug" mkdir "%PROJECT_ROOT%\bin\android\arm64\debug"
if not exist "%PROJECT_ROOT%\bin\android\arm64\release" mkdir "%PROJECT_ROOT%\bin\android\arm64\release"

copy /Y "%NATIVE_DIR%target\aarch64-linux-android\debug\libfc_sim_native.so" "%PROJECT_ROOT%\bin\android\arm64\debug\libfc_sim_native.so"
if errorlevel 1 exit /b 1
copy /Y "%NATIVE_DIR%target\aarch64-linux-android\release\libfc_sim_native.so" "%PROJECT_ROOT%\bin\android\arm64\release\libfc_sim_native.so"
if errorlevel 1 exit /b 1

echo.
echo SUCCESS: Android ARM64 GDExtension libraries built and copied.
echo Export the project again for Android ARM64.
exit /b 0

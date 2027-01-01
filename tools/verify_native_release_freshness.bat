@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Native Release Freshness Verification

set "ROOT=%~dp0.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
set "LOG_DIR=%ROOT%\Log"
set "RUN_LOG_DIR=%~1"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE="

cd /d "%ROOT%" || (
 set "STAGE=ENTER_PROJECT"
 set "CAUSE=Could not enter project root."
 goto :failed
)
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"
if not defined RUN_LOG_DIR (
 for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
 if not defined STAMP set "STAMP=%RANDOM%_%RANDOM%"
 set "RUN_LOG_DIR=%LOG_DIR%\%STAMP%"
 if exist "%RUN_LOG_DIR%" set "RUN_LOG_DIR=%LOG_DIR%\%STAMP%_%RANDOM%"
)
if not exist "%RUN_LOG_DIR%" mkdir "%RUN_LOG_DIR%"
if not exist "%RUN_LOG_DIR%" (
 set "STAGE=CREATE_LOG_DIRECTORY"
 set "CAUSE=Could not create log directory: %RUN_LOG_DIR%"
 goto :failed
)
set "LOG=%RUN_LOG_DIR%\verify_native_release_freshness.txt"

> "%LOG%" echo ============================================================
>>"%LOG%" echo FC_Sim Native Release DLL Freshness Verification
>>"%LOG%" echo DATE=%DATE% %TIME%
>>"%LOG%" echo ROOT=%ROOT%
>>"%LOG%" echo ============================================================

echo [1/5] Record source revision and working tree
set "STAGE=RECORD_SOURCE_REVISION"
git rev-parse HEAD >> "%LOG%" 2>&1
if errorlevel 1 (
 set "CAUSE=Could not read the current Git commit."
 goto :failed
)
git status --short >> "%LOG%" 2>&1

echo [2/5] Build and copy the latest Windows RELEASE DLL
set "STAGE=WINDOWS_RELEASE_BUILD"
call "%ROOT%\native\build_windows.bat" "%RUN_LOG_DIR%" >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=native\build_windows.bat failed. See the build output in this log and %RUN_LOG_DIR%\native_build_windows.txt."
 goto :failed
)

echo [3/5] Compare release artifact and project DLL SHA-256
set "STAGE=COMPARE_DLL_SHA256"
set "BUILT_DLL=%ROOT%\native\target\release\fc_sim_native.dll"
set "PROJECT_DLL=%ROOT%\dll\fc_sim_native.dll"
if not exist "%BUILT_DLL%" (
 set "CAUSE=Built Release DLL is missing: %BUILT_DLL%"
 goto :failed
)
if not exist "%PROJECT_DLL%" (
 set "CAUSE=Project DLL copy is missing: %PROJECT_DLL%"
 goto :failed
)
for /f %%H in ('powershell -NoProfile -Command "(Get-FileHash -LiteralPath '%BUILT_DLL%' -Algorithm SHA256).Hash"') do set "BUILT_SHA=%%H"
for /f %%H in ('powershell -NoProfile -Command "(Get-FileHash -LiteralPath '%PROJECT_DLL%' -Algorithm SHA256).Hash"') do set "PROJECT_SHA=%%H"
>>"%LOG%" echo BUILT_DLL=%BUILT_DLL%
>>"%LOG%" echo PROJECT_DLL=%PROJECT_DLL%
>>"%LOG%" echo BUILT_SHA256=%BUILT_SHA%
>>"%LOG%" echo PROJECT_SHA256=%PROJECT_SHA%
if not defined BUILT_SHA (
 set "CAUSE=Could not calculate SHA-256 for the built Release DLL."
 goto :failed
)
if not defined PROJECT_SHA (
 set "CAUSE=Could not calculate SHA-256 for the project DLL."
 goto :failed
)
if /I not "%BUILT_SHA%"=="%PROJECT_SHA%" (
 set "CAUSE=SHA-256 mismatch: project DLL is not identical to the newly built Release DLL."
 goto :failed
)

echo [4/5] Verify Godot 4.7.2 loads the expected native build
set "STAGE=GODOT_NATIVE_RUNTIME"
call "%ROOT%\tools\verify_native_dll_runtime.bat" "%RUN_LOG_DIR%" >> "%LOG%" 2>&1
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
 set "CAUSE=Godot 4.7.2 native DLL runtime verification failed. See the runtime section in this log."
 goto :failed
)

echo [5/5] Finalize verification record
>>"%LOG%" echo.
>>"%LOG%" echo SOURCE_COMMIT:
git rev-parse HEAD >> "%LOG%" 2>&1
>>"%LOG%" echo BUILT_SHA256=%BUILT_SHA%
>>"%LOG%" echo PROJECT_SHA256=%PROJECT_SHA%
>>"%LOG%" echo DLL_HASH_MATCH=PASS
>>"%LOG%" echo GODOT_NATIVE_RUNTIME=PASS
>>"%LOG%" echo OVERALL_RESULT=PASS
>>"%LOG%" echo EXIT_CODE=0

echo.
echo [PASS] Native Release DLL rebuilt, hash matched, and loaded by Godot 4.7.2.
echo [INFO] LOG_DIRECTORY=%RUN_LOG_DIR%
echo [INFO] LOG=%LOG%
exit /b 0

:failed
if "%EXIT_CODE%"=="0" set "EXIT_CODE=1"
if not defined CAUSE set "CAUSE=Native Release freshness verification failed."
if not defined LOG set "LOG=%LOG_DIR%\verify_native_release_freshness_failed.txt"
if exist "%LOG%" (
 >>"%LOG%" echo.
 >>"%LOG%" echo FAILED_STAGE=%STAGE%
 >>"%LOG%" echo EXIT_CODE=%EXIT_CODE%
 >>"%LOG%" echo CAUSE=%CAUSE%
 >>"%LOG%" echo OVERALL_RESULT=FAIL
)
echo.
echo [FAIL] STAGE=%STAGE%
echo [FAIL] EXIT_CODE=%EXIT_CODE%
echo [FAIL] CAUSE=%CAUSE%
echo [FAIL] LOG=%LOG%
if exist "%LOG%" powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
exit /b %EXIT_CODE%

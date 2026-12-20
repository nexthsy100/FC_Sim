@echo off
setlocal EnableExtensions
cd /d "%~dp0\.."
if errorlevel 1 exit /b 1

if not exist "Log" mkdir "Log"
set "LOG=Log\keeper_signed_arrival_validation_latest.txt"
> "%LOG%" echo FC_Sim goalkeeper signed-arrival validation
>> "%LOG%" echo Date=%DATE% %TIME%
>> "%LOG%" echo Commit=12ab0341fd4cd3a78f74f82107e73e2453cfa82a

echo [진행률 0%%] 검증 준비
>> "%LOG%" echo [진행률 0%%] 검증 준비

echo [진행률 20%%] 골키퍼 도착 시간 단위 테스트 실행
>> "%LOG%" echo [진행률 20%%] 골키퍼 도착 시간 단위 테스트 실행
cargo test --manifest-path "vendor\open-football\src\core\Cargo.toml" ticks_to_keeper_depth_becomes_negative_after_the_ball_passes --features match-logs >> "%LOG%" 2>&1
if errorlevel 1 goto :fail

echo [진행률 65%%] 단독 경기 실행 파일 빌드
>> "%LOG%" echo [진행률 65%%] 단독 경기 실행 파일 빌드
cargo build --release --manifest-path "native\Cargo.toml" --features standalone --bin open_football_standalone >> "%LOG%" 2>&1
if errorlevel 1 goto :fail

if not exist "native\target\release\open_football_standalone.exe" (
    >> "%LOG%" echo ERROR=Standalone executable was not created
    goto :fail
)

echo [진행률 100%%] 테스트 및 빌드 완료
>> "%LOG%" echo [진행률 100%%] 테스트 및 빌드 완료
>> "%LOG%" echo RESULT=PASS
echo 로그: %LOG%
exit /b 0

:fail
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" set "RC=1"
echo [진행률 중단] 검증 실패 - 로그 확인 필요
>> "%LOG%" echo RESULT=FAIL
>> "%LOG%" echo EXIT_CODE=%RC%
echo 로그: %LOG%
exit /b %RC%

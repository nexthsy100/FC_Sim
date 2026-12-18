@echo off
setlocal
cd /d "%~dp0.."
title Dismissed Player Exclusion Verification

echo ============================================================
echo  Dismissed Player Exclusion Verification
echo ============================================================
echo  퇴장 선수 관련 전체 회귀 테스트 + 네이티브 컴파일
echo  오류 발생 시 즉시 FAIL 및 종료 코드 표시
echo  로그 파일: %CD%\Log\dismissed_player_exclusion_verify.txt
echo.
echo  참고: Cargo는 실제 컴파일 %%를 제공하지 않으므로
echo        실행 중 진행률은 시간 기반 추정치입니다.
echo        성공/실패는 Cargo 종료 코드로 판정합니다.
echo.

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0verify_dismissed_player_exclusion.ps1" -ProjectRoot "%CD%"
set "RESULT=%ERRORLEVEL%"

echo.
if "%RESULT%"=="0" (
    echo ============================================================
    echo  완료: 검증 성공 (100%%)
    echo ============================================================
) else (
    echo ============================================================
    echo  오류: 검증 실패 (종료 코드 %RESULT%%%)
    echo  로그 파일을 확인하세요.
    echo ============================================================
)
echo.
pause
exit /b %RESULT%

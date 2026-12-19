@echo off
setlocal
cd /d "%~dp0.."
title Transfer and Loan History Verification

echo ============================================================
echo  Transfer / Loan / Season History Verification
echo ============================================================
echo  Open Football 기존 이적, 임대, 복귀, 시즌 기록 회귀 테스트
echo  진행률 0~100%% 표시 / 실패 시 실제 종료 코드 표시
echo  경기 시뮬레이션 및 GitHub Actions는 실행하지 않습니다.
echo  로그: %CD%\Log\transfer_loan_history_verify.txt
echo.

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0verify_transfer_loan_history.ps1" -ProjectRoot "%CD%"
set "RESULT=%ERRORLEVEL%"

echo.
if "%RESULT%"=="0" (
    echo ============================================================
    echo  완료: 이적/임대 기록 검증 성공 (100%%)
    echo ============================================================
) else (
    echo ============================================================
    echo  오류: 검증 실패 (종료 코드 %RESULT%)
    echo  로그 파일을 확인하세요.
    echo ============================================================
)
echo.
pause
exit /b %RESULT%

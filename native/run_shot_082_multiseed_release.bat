@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

if not exist "..\Log" mkdir "..\Log"

echo.
echo ============================================================
echo [ShotCalibration] 0.82 기본값 다중 시드 Release 대조군 시작
echo [ShotCalibration] 동일 대진/전술/90분, 시드만 변경
echo [ShotCalibration] OF_SHOT_BAR 환경 변수를 제거하여 원본 기본값 사용
echo ============================================================

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_082_seed01.txt" -ShotBar "default" -Label "0.82 Default Seed 01" -Seed "7045471627906345729"
if errorlevel 1 goto :failed

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_082_seed02.txt" -ShotBar "default" -Label "0.82 Default Seed 02" -Seed "7045471627906345730"
if errorlevel 1 goto :failed

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_082_seed03.txt" -ShotBar "default" -Label "0.82 Default Seed 03" -Seed "7045471627906345731"
if errorlevel 1 goto :failed

echo.
echo ============================================================
echo [ShotCalibration] 0.82 기본값 대조군 완료!
echo [ShotCalibration] 종료 시각: %date% %time%
echo [ShotCalibration] 결과:
echo   Log\shot_release_082_seed01.txt
echo   Log\shot_release_082_seed02.txt
echo   Log\shot_release_082_seed03.txt
echo ============================================================
goto :end

:failed
echo.
echo [ShotCalibration] 대조군 실행이 오류로 중단되었습니다. 생성된 로그와 위 오류를 확인하세요.
exit /b 1

:end
endlocal

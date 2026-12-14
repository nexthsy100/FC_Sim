@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

if not exist "..\Log" mkdir "..\Log"

echo.
echo [ShotCalibration] 1/2 기본 설정 실험을 시작합니다.
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_default.txt" -ShotBar "default" -Label "기본 설정 0.820"
if errorlevel 1 goto :failed

echo.
echo [ShotCalibration] 2/2 실험 설정 0.52를 시작합니다.
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_052.txt" -ShotBar "0.52" -Label "실험 설정 0.52"
if errorlevel 1 goto :failed

echo.
echo ============================================================
echo [ShotCalibration] 전체 실험 완료!
echo [ShotCalibration] 종료 시각: %date% %time%
echo [ShotCalibration] 결과:
echo   Log\shot_release_default.txt
echo   Log\shot_release_052.txt
echo ============================================================
goto :end

:failed
echo.
echo [ShotCalibration] 실험이 오류로 중단되었습니다. 위 메시지와 Log 파일을 확인하세요.
exit /b 1

:end
endlocal

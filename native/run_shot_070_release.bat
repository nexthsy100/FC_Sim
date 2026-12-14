@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

if not exist "..\Log" mkdir "..\Log"

echo.
echo [ShotCalibration] 0.70 중간값 Release 실험을 시작합니다.
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_070.txt" -ShotBar "0.70" -Label "중간 설정 0.70"
if errorlevel 1 goto :failed

echo.
echo ============================================================
echo [ShotCalibration] 0.70 실험 완료!
echo [ShotCalibration] 종료 시각: %date% %time%
echo [ShotCalibration] 결과: Log\shot_release_070.txt
echo ============================================================
goto :end

:failed
echo.
echo [ShotCalibration] 실험이 오류로 중단되었습니다. 위 메시지와 Log 파일을 확인하세요.
exit /b 1

:end
endlocal

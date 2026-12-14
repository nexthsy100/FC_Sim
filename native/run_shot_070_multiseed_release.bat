@echo off
setlocal
cd /d "%~dp0"
if errorlevel 1 exit /b 1

powershell -NoProfile -ExecutionPolicy Bypass -File "apply_open_football_diagnostics.ps1"
if errorlevel 1 exit /b 1

if not exist "..\Log" mkdir "..\Log"

echo.
echo ============================================================
echo [ShotCalibration] 0.70 다중 시드 Release 검증 시작
echo [ShotCalibration] 동일 대진/전술/90분, 시드만 변경
echo ============================================================

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_070_seed01.txt" -ShotBar "0.70" -Label "0.70 Seed 01" -Seed "7045471627906345729"
if errorlevel 1 goto :failed

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_070_seed02.txt" -ShotBar "0.70" -Label "0.70 Seed 02" -Seed "7045471627906345730"
if errorlevel 1 goto :failed

powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\shot_release_070_seed03.txt" -ShotBar "0.70" -Label "0.70 Seed 03" -Seed "7045471627906345731"
if errorlevel 1 goto :failed

echo.
echo ============================================================
echo [ShotCalibration] 다중 시드 검증 완료!
echo [ShotCalibration] 종료 시각: %date% %time%
echo [ShotCalibration] 결과:
echo   Log\shot_release_070_seed01.txt
echo   Log\shot_release_070_seed02.txt
echo   Log\shot_release_070_seed03.txt
echo ============================================================
goto :end

:failed
echo.
echo [ShotCalibration] 검증이 오류로 중단되었습니다. 생성된 로그와 위 오류를 확인하세요.
exit /b 1

:end
endlocal

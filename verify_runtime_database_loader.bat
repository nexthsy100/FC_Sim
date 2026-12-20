@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FC_Sim Runtime Database Loader Check

set "PROJECT=D:\FC\FC_Sim"
set "GODOT=D:\godot\Godot471.exe"
set "LOG=%PROJECT%\Log\runtime_database_loader.txt"

echo [0%%] FC_Sim 런타임 DB 검증 준비
if not exist "%GODOT%" (
    echo [실패] Godot 실행 파일을 찾을 수 없습니다: %GODOT%
    exit /b 1
)
if not exist "%PROJECT%\project.godot" (
    echo [실패] 프로젝트를 찾을 수 없습니다: %PROJECT%
    exit /b 1
)
if not exist "%PROJECT%\Log" mkdir "%PROJECT%\Log"

echo [20%%] 현재 런타임 DB 파일 확인
if not exist "%PROJECT%\data\k_league_2027\runtime_teams.json" goto :missing_data
if not exist "%PROJECT%\data\k_league_2027\runtime_players.json" goto :missing_data

echo [40%%] Godot headless 프로젝트 시작 및 TestDatabase 로드
echo 실행 로그: %LOG%
"%GODOT%" --headless --path "%PROJECT%" --quit-after 2 --verbose > "%LOG%" 2>&1
set "GODOT_EXIT=%ERRORLEVEL%"

echo [70%%] DB 로드 성공 마커 확인
findstr /L /C:"[TestDatabase] 2027 K리그 DB loaded: teams=28" "%LOG%" >nul
if errorlevel 1 goto :db_failed

findstr /L /C:"[FC_Sim][KLeagueDB] loaded teams=28 players=679 K1=14 K2=14" "%LOG%" >nul
if errorlevel 1 goto :summary_failed

echo [100%%] 런타임 DB 검증 성공
echo 결과: 28개 구단 / 선수 679명(실제 661명 + 파주 임시 슬롯 18명)
echo Godot 종료 코드: %GODOT_EXIT%
echo 로그: %LOG%
exit /b 0

:missing_data
echo [실패] 런타임 DB 파일이 없습니다. git pull 및 submodule/data 상태를 확인하세요.
exit /b 1

:db_failed
echo [실패] TestDatabase 로드 성공 마커를 찾지 못했습니다.
echo Godot 종료 코드: %GODOT_EXIT%
echo 로그 마지막 50줄:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
exit /b 1

:summary_failed
echo [실패] 메인 화면의 DB 요약 마커가 일치하지 않습니다.
echo Godot 종료 코드: %GODOT_EXIT%
echo 로그 마지막 50줄:
powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 50"
exit /b 1

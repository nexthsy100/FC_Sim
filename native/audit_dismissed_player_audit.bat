@echo off
setlocal EnableExtensions
cd /d "%~dp0.."

if not exist "project.godot" (
    echo [ERROR] FC_Sim project root was not found.
    echo Expected project.godot in: %CD%
    pause
    exit /b 1
)

if not exist "Log" mkdir "Log"
set "LOG=Log\dismissed_player_audit_local.txt"

where rg >nul 2>nul
if errorlevel 1 (
    echo [ERROR] ripgrep (rg) is not installed or not in PATH.
    echo Install ripgrep or add it to PATH, then run this file again.
    pause
    exit /b 1
)

> "%LOG%" echo ===== FC_Sim dismissed-player audit =====
>> "%LOG%" echo Project: %CD%
>> "%LOG%" echo Date: %DATE% %TIME%
>> "%LOG%" echo.

echo [1/3] Checking MatchPlayerCollection and off_pitch...
>> "%LOG%" echo ===== MatchPlayerCollection / off_pitch =====
rg -n -C 5 "struct MatchPlayerCollection|impl MatchPlayerCollection|off_pitch" "vendor/open-football/src/core/src/match" >> "%LOG%" 2>&1

echo [2/3] Checking RosterJoin and player iterators...
>> "%LOG%" echo.
>> "%LOG%" echo ===== RosterJoin / player iterators =====
rg -n -C 3 "struct RosterJoin|iter_team|iter_other_team|teammates_by_position|opponents_by_position" "vendor/open-football/src/core/src/match" >> "%LOG%" 2>&1

echo [3/3] Checking SpatialGrid...
>> "%LOG%" echo.
>> "%LOG%" echo ===== SpatialGrid =====
rg -n -C 4 "struct SpatialGrid|off_pitch|pub fn update|fn update" "vendor/open-football/src/core/src/match/engine/player/positions" >> "%LOG%" 2>&1

echo.
echo Audit complete.
echo Result: "%CD%\%LOG%"
echo Upload Log\dismissed_player_audit_local.txt for review.
pause
endlocal

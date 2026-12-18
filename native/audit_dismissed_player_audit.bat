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

> "%LOG%" echo ===== FC_Sim dismissed-player audit =====
>> "%LOG%" echo Project: %CD%
>> "%LOG%" echo Date: %DATE% %TIME%
>> "%LOG%" echo Search tool: built-in Windows findstr
>> "%LOG%" echo.

echo [1/3] Checking MatchPlayerCollection and off_pitch...
>> "%LOG%" echo ===== MatchPlayerCollection / off_pitch =====
findstr /s /n /i /c:"struct MatchPlayerCollection" /c:"impl MatchPlayerCollection" /c:"off_pitch" "vendor\open-football\src\core\src\match\*.rs" >> "%LOG%" 2>&1

echo [2/3] Checking RosterJoin and player iterators...
>> "%LOG%" echo.
>> "%LOG%" echo ===== RosterJoin / player iterators =====
findstr /s /n /i /c:"struct RosterJoin" /c:"iter_team" /c:"iter_other_team" /c:"teammates_by_position" /c:"opponents_by_position" "vendor\open-football\src\core\src\match\*.rs" >> "%LOG%" 2>&1

echo [3/3] Checking SpatialGrid...
>> "%LOG%" echo.
>> "%LOG%" echo ===== SpatialGrid =====
findstr /s /n /i /c:"struct SpatialGrid" /c:"off_pitch" /c:"pub fn update" /c:"fn update" "vendor\open-football\src\core\src\match\engine\player\positions\*.rs" >> "%LOG%" 2>&1

echo.
echo Audit complete.
echo Result: "%CD%\%LOG%"
echo Upload Log\dismissed_player_audit_local.txt for review.
pause
endlocal

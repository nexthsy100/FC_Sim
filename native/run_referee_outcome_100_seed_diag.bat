@echo off
setlocal EnableExtensions
cd /d "%~dp0"

if not exist "..\Log" mkdir "..\Log"
set "OF_SHOT_SETTLE_MS="
set "OF_SHOT_BAR=0.80"
set "OF_HOME_FLAT="
set "OF_HOME_AROUSAL=0,0"
set "OF_HOME_TACTICS_FLAT=1"
set "OF_HOME_REFEREE_FLAT="

echo.
echo ============================================================
echo REFEREE CHANNEL SCALE TEST - 100 PAIRED SEEDS / 200 MATCHES
echo ============================================================
echo ON arm: crowd pressure enabled
echo FLAT arm: referee crowd pressure disabled
echo Same seed is used for each ON/FLAT pair.
echo Seed range: 7045471627906345742 - 7045471627906345841
echo Expected logs: 600 (200 main + 200 stdout + 200 stderr)
echo.

call :run_arm "referee_on"
if errorlevel 1 exit /b 1

set "OF_HOME_REFEREE_FLAT=1"
call :run_arm "referee_flat"
if errorlevel 1 exit /b 1

echo.
echo ============================================================
echo Referee scale test completed: 200/200 matches requested.
echo Main/stdout/stderr logs are in ..\Log\home_advantage_referee_100_*.txt
echo Expected files: 600 (200 main + 200 stdout + 200 stderr).
echo ============================================================
exit /b 0

:run_arm
set "ARM=%~1"
if /I "%ARM%"=="referee_on" set "OF_HOME_REFEREE_FLAT="
if /I "%ARM%"=="referee_flat" set "OF_HOME_REFEREE_FLAT=1"
call :run_one "%ARM%" "001" "7045471627906345742" "1"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "002" "7045471627906345743" "2"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "003" "7045471627906345744" "3"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "004" "7045471627906345745" "4"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "005" "7045471627906345746" "5"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "006" "7045471627906345747" "6"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "007" "7045471627906345748" "7"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "008" "7045471627906345749" "8"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "009" "7045471627906345750" "9"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "010" "7045471627906345751" "10"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "011" "7045471627906345752" "11"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "012" "7045471627906345753" "12"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "013" "7045471627906345754" "13"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "014" "7045471627906345755" "14"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "015" "7045471627906345756" "15"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "016" "7045471627906345757" "16"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "017" "7045471627906345758" "17"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "018" "7045471627906345759" "18"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "019" "7045471627906345760" "19"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "020" "7045471627906345761" "20"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "021" "7045471627906345762" "21"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "022" "7045471627906345763" "22"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "023" "7045471627906345764" "23"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "024" "7045471627906345765" "24"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "025" "7045471627906345766" "25"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "026" "7045471627906345767" "26"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "027" "7045471627906345768" "27"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "028" "7045471627906345769" "28"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "029" "7045471627906345770" "29"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "030" "7045471627906345771" "30"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "031" "7045471627906345772" "31"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "032" "7045471627906345773" "32"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "033" "7045471627906345774" "33"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "034" "7045471627906345775" "34"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "035" "7045471627906345776" "35"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "036" "7045471627906345777" "36"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "037" "7045471627906345778" "37"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "038" "7045471627906345779" "38"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "039" "7045471627906345780" "39"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "040" "7045471627906345781" "40"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "041" "7045471627906345782" "41"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "042" "7045471627906345783" "42"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "043" "7045471627906345784" "43"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "044" "7045471627906345785" "44"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "045" "7045471627906345786" "45"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "046" "7045471627906345787" "46"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "047" "7045471627906345788" "47"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "048" "7045471627906345789" "48"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "049" "7045471627906345790" "49"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "050" "7045471627906345791" "50"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "051" "7045471627906345792" "51"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "052" "7045471627906345793" "52"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "053" "7045471627906345794" "53"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "054" "7045471627906345795" "54"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "055" "7045471627906345796" "55"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "056" "7045471627906345797" "56"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "057" "7045471627906345798" "57"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "058" "7045471627906345799" "58"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "059" "7045471627906345800" "59"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "060" "7045471627906345801" "60"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "061" "7045471627906345802" "61"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "062" "7045471627906345803" "62"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "063" "7045471627906345804" "63"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "064" "7045471627906345805" "64"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "065" "7045471627906345806" "65"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "066" "7045471627906345807" "66"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "067" "7045471627906345808" "67"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "068" "7045471627906345809" "68"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "069" "7045471627906345810" "69"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "070" "7045471627906345811" "70"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "071" "7045471627906345812" "71"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "072" "7045471627906345813" "72"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "073" "7045471627906345814" "73"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "074" "7045471627906345815" "74"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "075" "7045471627906345816" "75"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "076" "7045471627906345817" "76"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "077" "7045471627906345818" "77"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "078" "7045471627906345819" "78"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "079" "7045471627906345820" "79"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "080" "7045471627906345821" "80"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "081" "7045471627906345822" "81"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "082" "7045471627906345823" "82"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "083" "7045471627906345824" "83"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "084" "7045471627906345825" "84"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "085" "7045471627906345826" "85"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "086" "7045471627906345827" "86"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "087" "7045471627906345828" "87"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "088" "7045471627906345829" "88"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "089" "7045471627906345830" "89"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "090" "7045471627906345831" "90"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "091" "7045471627906345832" "91"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "092" "7045471627906345833" "92"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "093" "7045471627906345834" "93"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "094" "7045471627906345835" "94"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "095" "7045471627906345836" "95"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "096" "7045471627906345837" "96"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "097" "7045471627906345838" "97"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "098" "7045471627906345839" "98"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "099" "7045471627906345840" "99"
if errorlevel 1 exit /b 1
call :run_one "%ARM%" "100" "7045471627906345841" "100"
if errorlevel 1 exit /b 1
exit /b 0

:run_one
set "ARM=%~1"
set "SEED_LABEL=%~2"
set "SEED_VALUE=%~3"
set "INDEX=%~4"
if /I "%ARM%"=="referee_flat" set /a INDEX+=100
powershell -NoProfile -ExecutionPolicy Bypass -File "run_monitored_release.ps1" -LogPath "Log\home_advantage_referee_100_%ARM%_seed%SEED_LABEL%.txt" -ShotBar "0.80" -Label "%ARM% seed%SEED_LABEL%" -Seed "%SEED_VALUE%" -HomeTeamId "SUWON_BLUEWINGS" -AwayTeamId "FC_SEOUL" -FixtureId "fc-sim-referee-scale-100-2027" -ProgressIndex "%INDEX%" -TotalMatches "200" -ArmName "%ARM%"
if errorlevel 1 exit /b 1
exit /b 0

@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
  echo [FAIL] Cannot enter repository root.
  exit /b 2
)

set "STAMP=%DATE:~-4%%DATE:~4,2%%DATE:~7,2%_%TIME:~0,2%%TIME:~3,2%%TIME:~6,2%"
set "STAMP=%STAMP: =0%"
set "LOG=%~dp0verify_keeper_format_scope_%STAMP%.txt"
set "FMTLOG=%TEMP%\fc_sim_rustfmt_%STAMP%.txt"
set "CORE_MANIFEST=vendor\open-football\src\core\Cargo.toml"

echo ================================================== > "%LOG%"
echo FC_Sim Keeper Format Scope Verification >> "%LOG%"
echo DATE=%DATE% TIME=%TIME% >> "%LOG%"
echo REPO=%CD% >> "%LOG%"
echo ================================================== >> "%LOG%"

echo [1/4] Repository and working tree
git status --short >> "%LOG%" 2>&1
git branch --show-current >> "%LOG%" 2>&1

echo [2/4] Workspace-wide rustfmt baseline check
cargo fmt --all -- --check > "%FMTLOG%" 2>&1
set "GLOBAL_FMT_EXIT=%ERRORLEVEL%"
echo GLOBAL_FORMAT_EXIT_CODE=%GLOBAL_FMT_EXIT% >> "%LOG%"
findstr /B /C:"Diff in " "%FMTLOG%" >> "%LOG%"
for /f %%C in ('findstr /B /C:"Diff in " "%FMTLOG%" ^| find /C /V ""') do set "DIFF_HEADERS=%%C"
echo GLOBAL_DIFF_HEADER_COUNT=!DIFF_HEADERS! >> "%LOG%"

echo [3/4] Classify formatter paths
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$p='%FMTLOG%'; $lines=Get-Content -LiteralPath $p; $paths=@($lines | Where-Object { $_ -like 'Diff in *' } | ForEach-Object { ($_ -replace '^Diff in ','') -replace ':\d+:$','' } | Sort-Object -Unique); ^
 $of=@($paths | Where-Object { $_ -match '[\\/]vendor[\\/]open-football[\\/]' }); ^
 $app=@($paths | Where-Object { $_ -notmatch '[\\/]vendor[\\/]open-football[\\/]' }); ^
 $keeper=@($paths | Where-Object { $_ -match '(strategies[\\/]processor\.rs|goalkeepers[\\/]states[\\/]shared[\\/]goal_kick\.rs|tests[\\/]goal_kick_tests\.rs)' }); ^
 Add-Content -LiteralPath '%LOG%' -Value ('UNIQUE_FORMAT_PATHS='+$paths.Count); ^
 Add-Content -LiteralPath '%LOG%' -Value ('VENDORED_OPEN_FOOTBALL_PATHS='+$of.Count); ^
 Add-Content -LiteralPath '%LOG%' -Value ('OUTSIDE_VENDOR_FC_SIM_PATHS='+$app.Count); ^
 Add-Content -LiteralPath '%LOG%' -Value ('GOALKEEPER_SCOPE_PATHS='+$keeper.Count); ^
 Add-Content -LiteralPath '%LOG%' -Value '--- VENDORED OPEN FOOTBALL TREE (origin must be checked against pristine v1.9.330 baseline) ---'; $of | Add-Content -LiteralPath '%LOG%'; ^
 Add-Content -LiteralPath '%LOG%' -Value '--- FC_SIM FILES OUTSIDE VENDOR ---'; $app | Add-Content -LiteralPath '%LOG%'; ^
 Add-Content -LiteralPath '%LOG%' -Value '--- GOALKEEPER-RELATED FILES ---'; $keeper | Add-Content -LiteralPath '%LOG%'"
if errorlevel 1 echo CLASSIFICATION=FAIL >> "%LOG%"

echo [4/4] Keeper-only rustfmt check
rustfmt --check --edition 2021 ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\processor.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\goalkeepers\states\shared\goal_kick.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\goal_kick_tests.rs" >> "%LOG%" 2>&1
set "KEEPER_FMT_EXIT=%ERRORLEVEL%"
echo KEEPER_FORMAT_EXIT_CODE=%KEEPER_FMT_EXIT% >> "%LOG%"

echo.>> "%LOG%"
echo NOTE: Paths under vendor/open-football include both imported Open Football code and FC_Sim patches. >> "%LOG%"
echo NOTE: This report does not label their origin without comparison to a pristine Open Football v1.9.330 baseline. >> "%LOG%"
echo GLOBAL_FORMAT_EXIT_CODE=%GLOBAL_FMT_EXIT%>> "%LOG%"
echo KEEPER_FORMAT_EXIT_CODE=%KEEPER_FMT_EXIT%>> "%LOG%"
if not "%KEEPER_FMT_EXIT%"=="0" (
  echo RESULT=KEEPER_FORMAT_FAIL>> "%LOG%"
  echo [FAIL] Keeper-only formatting check failed. Log: %LOG%
  exit /b 1
)
echo RESULT=KEEPER_FORMAT_PASS>> "%LOG%"
echo [PASS] Keeper-only formatting check passed. Log: %LOG%
exit /b 0

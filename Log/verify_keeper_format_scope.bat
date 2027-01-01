@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0.."
if errorlevel 1 (
  echo [FAIL] Cannot enter repository root.
  exit /b 2
)

for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%I"
if not defined STAMP set "STAMP=manual"
set "LOG=%~dp0verify_keeper_format_scope_%STAMP%.txt"
set "FMTLOG=%TEMP%\fc_sim_rustfmt_%STAMP%.txt"
set "CORE_MANIFEST=vendor\open-football\src\core\Cargo.toml"

> "%LOG%" echo ==================================================
>> "%LOG%" echo FC_Sim Keeper Format Scope Verification
>> "%LOG%" echo DATE=%DATE% TIME=%TIME%
>> "%LOG%" echo REPO=%CD%

echo [1/4] Repository and working tree
git status --short >> "%LOG%" 2>&1
git branch --show-current >> "%LOG%" 2>&1
git rev-parse HEAD >> "%LOG%" 2>&1

echo [2/4] Workspace-wide rustfmt baseline check
cargo fmt --manifest-path "%CORE_MANIFEST%" --all -- --check > "%FMTLOG%" 2>&1
set "GLOBAL_FMT_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo GLOBAL_FORMAT_EXIT_CODE=%GLOBAL_FMT_EXIT%
findstr /B /C:"Diff in " "%FMTLOG%" >> "%LOG%"
for /f %%C in ('findstr /B /C:"Diff in " "%FMTLOG%" ^| find /C /V ""') do set "DIFF_HEADERS=%%C"
>> "%LOG%" echo GLOBAL_DIFF_HEADER_COUNT=!DIFF_HEADERS!

echo [3/4] Classify formatter paths without changing unrelated files
powershell -NoProfile -ExecutionPolicy Bypass -Command "$p='%FMTLOG%'; $lines=Get-Content -LiteralPath $p; $paths=@($lines | Where-Object { $_ -like 'Diff in *' } | ForEach-Object { ($_ -replace '^Diff in ','') -replace ':\d+:$','' } | Sort-Object -Unique); $of=@($paths | Where-Object { $_ -match 'vendor[\\/]+open-football[\\/]' }); $app=@($paths | Where-Object { $_ -notmatch 'vendor[\\/]+open-football[\\/]' }); $keeper=@($paths | Where-Object { $_ -match '(goalkeepers[\\/]|goalkeeper_skill\.rs|keeper_[^\\/]*\.rs|match[\\/]result[\\/]keeper_motion\.rs|contest[\\/]body\.rs|contest[\\/]save\.rs|ball[\\/]mod\.rs|resolve[\\/]save_credit\.rs|player[\\/]state\.rs|player[\\/]player\.rs|goal_kick\.rs|goal_kick_tests\.rs)' }); Add-Content -LiteralPath '%LOG%' -Value ('UNIQUE_FORMAT_PATHS='+$paths.Count); Add-Content -LiteralPath '%LOG%' -Value ('VENDORED_OPEN_FOOTBALL_PATHS='+$of.Count); Add-Content -LiteralPath '%LOG%' -Value ('OUTSIDE_VENDOR_FC_SIM_PATHS='+$app.Count); Add-Content -LiteralPath '%LOG%' -Value ('KEEPER_RELATED_FORMAT_DIFF_PATHS='+$keeper.Count); Add-Content -LiteralPath '%LOG%' -Value '--- KEEPER-RELATED FORMAT DIFFS ---'; $keeper | Add-Content -LiteralPath '%LOG%'; Add-Content -LiteralPath '%LOG%' -Value '--- OTHER VENDORED OPEN FOOTBALL FORMAT DIFFS ---'; $of | Where-Object { $_ -notin $keeper } | Add-Content -LiteralPath '%LOG%'; Add-Content -LiteralPath '%LOG%' -Value '--- FC_SIM FILES OUTSIDE VENDOR ---'; $app | Add-Content -LiteralPath '%LOG%'"
set "CLASSIFY_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo CLASSIFICATION_EXIT_CODE=%CLASSIFY_EXIT%
if not "%CLASSIFY_EXIT%"=="0" goto :fail

echo [4/4] Keeper rustfmt check (direct keeper files, save pipeline, player keeper state, and goal-kick files)
rustfmt --check --edition 2024 ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\goalkeepers\states\shared\release.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\shared\players\ops\skill\goalkeeper_skill.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\keeper_motion_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\keeper_release_tests.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\keeper_save_contact_tests.rs" ^
 "vendor\open-football\src\core\src\match\result\keeper_motion.rs" ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\contest\body.rs" ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\contest\save.rs" ^
 "vendor\open-football\src\core\src\match\engine\ball\ball\mod.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\resolve\save_credit.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\state.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\player.rs" ^
 "vendor\open-football\src\core\src\match\engine\engine\resolve\set_piece.rs" ^
 "vendor\open-football\src\core\src\match\engine\player\strategies\goalkeepers\states\shared\goal_kick.rs" ^
 "vendor\open-football\src\core\src\match\engine\tests\goal_kick_tests.rs" >> "%LOG%" 2>&1
set "KEEPER_FMT_EXIT=%ERRORLEVEL%"
>> "%LOG%" echo KEEPER_FORMAT_EXIT_CODE=%KEEPER_FMT_EXIT%
>> "%LOG%" echo GLOBAL_FORMAT_EXIT_CODE=%GLOBAL_FMT_EXIT%

if not "%KEEPER_FMT_EXIT%"=="0" goto :fail
>> "%LOG%" echo RESULT=KEEPER_FORMAT_PASS
if not "%GLOBAL_FMT_EXIT%"=="0" (
  >> "%LOG%" echo NOTE=Workspace-wide formatting still has non-keeper or unrelated differences; see classified paths above.
)
echo [PASS] All audited keeper files are rustfmt-clean.
echo GLOBAL_FORMAT_EXIT_CODE=%GLOBAL_FMT_EXIT%
echo LOG=%LOG%
exit /b 0

:fail
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" set "RC=1"
>> "%LOG%" echo RESULT=KEEPER_FORMAT_FAIL
>> "%LOG%" echo EXIT_CODE=%RC%
echo [FAIL] Keeper-only formatting check failed. EXIT_CODE=%RC%
echo LOG=%LOG%
exit /b %RC%

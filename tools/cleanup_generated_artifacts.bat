@echo off
setlocal EnableExtensions
cd /d "%~dp0.."

if not exist "project.godot" (
  echo [FAIL] STAGE=PROJECT_ROOT EXIT_CODE=2 CAUSE=project.godot not found
  exit /b 2
)

set "STAGE=GODOT_CACHE"
echo [14%%] Removing Godot generated cache...
call :remove_dir ".godot"
if errorlevel 1 goto fail

set "STAGE=RUST_BUILD_CACHE"
echo [28%%] Removing Rust build caches...
call :remove_dir "target"
if errorlevel 1 goto fail
call :remove_dir "native\target"
if errorlevel 1 goto fail
call :remove_dir "vendor\open-football\target"
if errorlevel 1 goto fail

set "STAGE=NATIVE_DLL_OUTPUT"
echo [42%%] Removing generated native DLL output folders...
call :clean_native_root_binaries
if errorlevel 1 goto fail
call :remove_dir "dll"
if errorlevel 1 goto fail
call :remove_dir "bin"
if errorlevel 1 goto fail
call :remove_dir "native\bin"
if errorlevel 1 goto fail
call :remove_dir "native\native"
if errorlevel 1 goto fail

set "STAGE=GENERATED_LOGS"
echo [56%%] Clearing generated logs and test result folders...
call :clean_log "Log"
if errorlevel 1 goto fail
call :clean_log "native\Log"
if errorlevel 1 goto fail

set "STAGE=PYTHON_CACHE"
echo [70%%] Removing Python bytecode cache...
call :remove_dir "tools\__pycache__"
if errorlevel 1 goto fail

set "STAGE=CANONICAL_DATA_CHECK"
echo [85%%] Verifying canonical runtime data was preserved...
if not exist "data\k_league_2027\runtime_players.json" (
  set "CAUSE=runtime_players.json missing after cleanup"
  goto fail
)
if not exist "data\k_league_2027\runtime_teams.json" (
  set "CAUSE=runtime_teams.json missing after cleanup"
  goto fail
)
if not exist "data\k_league_2027\season_schedule_2027.json" (
  set "CAUSE=season_schedule_2027.json missing after cleanup"
  goto fail
)

echo [100%%] CLEANUP_COMPLETE
echo [OK] Generated caches, DLL outputs, logs, and Python bytecode were removed.
echo [OK] Canonical K League runtime JSON data was preserved.
exit /b 0

:remove_dir
if not exist "%~1" exit /b 0
rmdir /s /q "%~1"
if exist "%~1" exit /b 1
exit /b 0

:clean_native_root_binaries
for %%E in (dll pdb so dylib) do (
  for /f "delims=" %%F in ('dir /b /a-d "native\*.%%E" 2^>nul') do del /q "native\%%F"
)
for %%E in (dll pdb so dylib) do if exist "native\*.%%E" exit /b 1
exit /b 0

:clean_log
if not exist "%~1" exit /b 0
for /d %%D in ("%~1\*") do if exist "%%~fD\" rmdir /s /q "%%~fD"
for /f "delims=" %%F in ('dir /b /a-d "%~1" 2^>nul') do if /I not "%%F"==".gdignore" del /q "%~1\%%F"
for /d %%D in ("%~1\*") do if exist "%%~fD\" exit /b 1
for /f "delims=" %%F in ('dir /b /a-d "%~1" 2^>nul') do if /I not "%%F"==".gdignore" exit /b 1
exit /b 0

:fail
if not defined CAUSE set "CAUSE=failed to remove generated files"
echo [FAIL] STAGE=%STAGE% EXIT_CODE=1 CAUSE=%CAUSE%
exit /b 1

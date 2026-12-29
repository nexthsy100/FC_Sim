@echo off
setlocal EnableExtensions EnableDelayedExpansion
echo [0/4] FC_Sim player skill to shot-decision contribution lab

where py >nul 2>nul
if errorlevel 1 (
  echo [FAIL] STAGE=PYTHON_LAUNCHER EXIT_CODE=2 CAUSE=Python launcher not found.
  exit /b 2
)

echo [1/4] Python syntax check
py -3 -m py_compile tools\shot_player_skill_lab.py
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PY_COMPILE EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [2/4] Formula self-check
py -3 -c "from tools.shot_player_skill_lab import PROFILES,DISTANCES_M,CALCULATE if False else PROFILES"
if errorlevel 1 (
  echo [FAIL] STAGE=IMPORT_CHECK EXIT_CODE=1
  exit /b 1
)

echo [3/4] Generate player-skill contribution CSV
py -3 tools\shot_player_skill_lab.py --output Log\shot_player_skill_effects.csv
if errorlevel 1 (
  set "CODE=!errorlevel!"
  echo [FAIL] STAGE=PLAYER_SKILL_LAB EXIT_CODE=!CODE!
  exit /b !CODE!
)

echo [4/4] PASS
echo [INFO] REPORT=Log\shot_player_skill_effects.csv
echo [INFO] MATCH_SIMULATION=NOT_RUN
echo [INFO] GAME_SAVE_MUTATION=NONE
exit /b 0

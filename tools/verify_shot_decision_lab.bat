@echo off
setlocal
echo [0/3] FC_Sim shot decision lab verification
where py >nul 2>nul
if errorlevel 1 (
  echo [FAIL] Python launcher "py" was not found.
  exit /b 2
)
echo [1/3] Python syntax check
py -3 -m py_compile tools\shot_decision_lab.py
if errorlevel 1 (
  echo [FAIL] STAGE=PY_COMPILE EXIT_CODE=%ERRORLEVEL%
  exit /b %ERRORLEVEL%
)
echo [2/3] Offline calculation self-test
py -3 tools\shot_decision_lab.py --self-test
if errorlevel 1 (
  echo [FAIL] STAGE=SHOT_DECISION_SELF_TEST EXIT_CODE=%ERRORLEVEL%
  exit /b %ERRORLEVEL%
)
echo [3/3] PASS
exit /b 0

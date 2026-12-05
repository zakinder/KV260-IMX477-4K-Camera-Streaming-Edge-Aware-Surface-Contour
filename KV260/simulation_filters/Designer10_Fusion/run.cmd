@echo off
setlocal
pushd "%~dp0"
where py >nul 2>nul
if errorlevel 1 (
  python sim\run.py %*
) else (
  py -3 sim\run.py %*
)
set RC=%ERRORLEVEL%
popd
exit /b %RC%

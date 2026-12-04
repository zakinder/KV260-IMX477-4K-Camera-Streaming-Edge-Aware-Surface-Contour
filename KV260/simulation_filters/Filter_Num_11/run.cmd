@echo off
setlocal
pushd "%~dp0" || exit /b 1
where py >nul 2>&1
if errorlevel 1 goto use_python
py -3 simulate.py %*
goto done
:use_python
python simulate.py %*
:done
set "run_status=%errorlevel%"
popd
exit /b %run_status%

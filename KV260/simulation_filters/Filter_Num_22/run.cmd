@echo off
setlocal
pushd "%~dp0" || exit /b 1
where /q py.exe
if errorlevel 1 goto use_python
py -3 -u simulate.py %*
goto done
:use_python
python -u simulate.py %*
:done
set "status=%errorlevel%"
if not "%status%"=="0" if not defined CI pause
popd
exit /b %status%

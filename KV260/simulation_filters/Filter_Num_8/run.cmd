@echo off
setlocal DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
set "FILTER8_INPUT=%~1"
vsim -c -do sim/questa.do
exit /b %errorlevel%

@echo off
setlocal DisableDelayedExpansion
call "%~dp0run.cmd" --pic 10 --trace --check-stalls %*
exit /b %errorlevel%

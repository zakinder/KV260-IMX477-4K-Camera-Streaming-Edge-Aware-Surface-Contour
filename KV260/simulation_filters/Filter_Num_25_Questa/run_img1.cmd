@echo off
setlocal DisableDelayedExpansion
call "%~dp0run.cmd" --pic 1 %*
exit /b %errorlevel%

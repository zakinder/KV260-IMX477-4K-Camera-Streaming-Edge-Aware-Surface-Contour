@echo off
setlocal DisableDelayedExpansion
call "%~dp0run.cmd" --all %*
exit /b %errorlevel%

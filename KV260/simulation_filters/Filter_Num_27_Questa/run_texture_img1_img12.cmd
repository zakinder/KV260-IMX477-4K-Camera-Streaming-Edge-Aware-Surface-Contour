@echo off
setlocal DisableDelayedExpansion
call "%~dp0run.cmd" --all --texture-aware %*
exit /b %errorlevel%

@echo off
setlocal
call "%~dp0run.cmd" --all
exit /b %errorlevel%

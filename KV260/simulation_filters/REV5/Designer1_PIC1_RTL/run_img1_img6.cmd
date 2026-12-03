@echo off
setlocal
call "%~dp0run.cmd" batch
exit /b %errorlevel%

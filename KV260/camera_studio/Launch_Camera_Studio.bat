@echo off
cd /d "%~dp0GUI_FILES"
py -3 kv260_camera_studio.py %*
if errorlevel 1 pause

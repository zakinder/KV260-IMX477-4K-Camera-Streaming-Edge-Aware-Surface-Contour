@echo off
pushd "%~dp0GUI_FILES"
where pyw.exe >nul 2>&1
if errorlevel 1 (
    start "" pythonw.exe kv260_camera_studio.py %*
) else (
    start "" pyw.exe -3 kv260_camera_studio.py %*
)
popd

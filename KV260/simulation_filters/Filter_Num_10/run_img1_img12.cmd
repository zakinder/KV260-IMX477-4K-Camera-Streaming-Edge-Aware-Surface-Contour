@echo off
setlocal
pushd "%~dp0" || exit /b 2
set "status=0"
set "hard_error="
for /l %%I in (1,1,12) do (
    echo Simulating PIC%%I of 12...
    if exist "images/PIC%%I.JPG" (
        call run.cmd "images/PIC%%I.JPG"
    ) else (
        call run.cmd "images/PIC%%I.jpg"
    )
    if errorlevel 2 set "hard_error=1"
    if errorlevel 1 (
        echo PIC%%I simulation or comparison returned a nonzero status. 1>&2
        set "status=1"
    )
)
if defined hard_error set "status=2"
popd
exit /b %status%

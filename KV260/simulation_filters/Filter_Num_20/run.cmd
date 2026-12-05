@echo off
setlocal
pushd "%~dp0" || exit /b 2
if not exist build mkdir build
where vsim >nul 2>nul
if errorlevel 1 (
    echo Questa/ModelSim vsim was not found on PATH.> build/questa.log
    type build/questa.log
    popd
    exit /b 2
)
set "FILTER20_INPUT=%~1"
if not defined FILTER20_INPUT set "FILTER20_INPUT=images/PIC1.JPG"
vsim -c -l build/questa.log -do "do sim/run_questa.do"
set "status=%errorlevel%"
if not "%status%"=="0" echo Simulation failed. See build\questa.log and the console. 1>&2
popd
exit /b %status%

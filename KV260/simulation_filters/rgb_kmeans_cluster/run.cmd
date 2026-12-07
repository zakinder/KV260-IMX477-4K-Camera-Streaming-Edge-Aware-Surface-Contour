@echo off
setlocal
cd /d "%~dp0"
set "img=%~1"
if not defined img set "img=images/PIC1.JPG"
set "lut=%~2"
if not defined lut set "lut=config/centroids.txt"
vsim -c -do "do sim/run_questa.do {%img%} {%lut%}"
exit /b %errorlevel%

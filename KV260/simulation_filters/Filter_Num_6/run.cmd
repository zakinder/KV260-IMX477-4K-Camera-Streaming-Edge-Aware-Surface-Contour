@echo off
rem Run without arguments for results/PIC1_filtered.bmp, or use run_img1_img12.cmd for all twelve.
setlocal
cd /d "%~dp0"
if "%~1"=="" (
    vsim -c -do "do sim/run_questa.do {images/PIC1.jpg}"
) else (
    vsim -c -do "do sim/run_questa.do {%~1}"
)
exit /b %errorlevel%

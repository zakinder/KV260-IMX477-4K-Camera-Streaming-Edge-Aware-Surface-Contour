@echo off
rem Run without arguments for results/PIC1_filtered.bmp, or use run_img1_img12.cmd for all twelve.
setlocal
cd /d "%~dp0"
echo Starting Questa/ModelSim in "%CD%"
echo For a quick 128 x 72 test, use: run.cmd smoke
if "%~1"=="" (
    vsim -c -do sim/run_questa.do
) else (
    vsim -c -do "do sim/run_questa.do {%~1}"
)
exit /b %errorlevel%

@echo off
rem Run without arguments for results/PIC1_filtered.bmp, or use run_img1_img12.cmd for all twelve.
setlocal
cd /d "%~dp0"
echo Starting Questa/ModelSim in "%CD%"
echo For a quick 128 x 72 test, use: run.cmd smoke
echo For a full PIC1 run with another region threshold, use: run.cmd region 8
if /i "%~1"=="region" goto region
if "%~1"=="" (
    vsim -c -do sim/run_questa.do
) else (
    vsim -c -do "do sim/run_questa.do {%~1}"
)
exit /b %errorlevel%

:region
if "%~2"=="" goto region_usage
if not "%~3"=="" goto region_usage
set "PIC1_REGION_OVERRIDE=%~2"
vsim -c -do "do sim/run_questa.do region $env(PIC1_REGION_OVERRIDE)"
exit /b %errorlevel%

:region_usage
echo Usage: run.cmd region N ^(integer 5 through 17^) 1>&2
exit /b 2

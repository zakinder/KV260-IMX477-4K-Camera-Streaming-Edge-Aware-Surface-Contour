@echo off
rem Run without arguments for results/PIC1_filtered.bmp, or use run_img1_img12.cmd for all twelve.
setlocal
cd /d "%~dp0"
echo Starting Questa/ModelSim in "%CD%"
echo For a quick 128 x 72 test, use: run.cmd smoke
echo For a full PIC1 run with another region threshold, use: run.cmd region 8
if /i "%~1"=="batch" goto batch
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

:batch
set "batch_status=0"
for %%I in (PIC1.JPG PIC2.jpg PIC3.jpg PIC4.jpg PIC5.jpg PIC6.jpg) do (
    call "%~f0" "images\%%I"
    if errorlevel 2 exit /b 2
    if errorlevel 1 set "batch_status=1"
)
exit /b %batch_status%

@echo off
rem Run without arguments for results/PIC1_filtered.bmp, or use run_img1_img12.cmd for all twelve.
setlocal
pushd "%~dp0"
set "PIC2_INPUT=%~1"
if not defined PIC2_INPUT set "PIC2_INPUT=PIC1"
set "PIC2_PROFILE=%~2"
vsim -c -do sim/run_questa.do
set "sim_status=%ERRORLEVEL%"
popd
exit /b %sim_status%

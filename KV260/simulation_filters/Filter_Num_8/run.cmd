@echo off
rem Run without arguments for results/PIC1_filtered.bmp, or use run_img1_img12.cmd for all twelve.
setlocal DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
set "FILTER8_INPUT=%~1"
if not defined FILTER8_INPUT set "FILTER8_INPUT=images/PIC1.JPG"
vsim -c -do sim/questa.do
exit /b %errorlevel%

@echo off
rem Run without arguments for results/PIC1_filtered.bmp, or use run_img1_img12.cmd for all twelve.
setlocal
pushd "%~dp0" || exit /b 2
if "%~1"=="" (
    vsim -c -do "do sim/run_questa.do {images/PIC1.JPG}"
) else (
    vsim -c -do "do sim/run_questa.do {%~1}"
)
set "status=%errorlevel%"
popd
exit /b %status%

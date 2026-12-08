@echo off
setlocal
cd /d "%~dp0"
set "KMEANS_SELECTION="
set "KMEANS_INPUT="
set "KMEANS_PASSES="
set "KMEANS_COLORS="
:parse
if "%~1"=="" goto simulate
for %%F in (--Filter1 --Filter2 --Filter3 --Filter4 --FilterAll --all --surface-portrait --surface-portrait-legacy --live --feedback-portrait --feedback-rank --feedback-resize --check-features) do (
    if /i "%~1"=="%%F" (
        set "KMEANS_SELECTION=%%F"
        goto next
    )
)
if /i "%~1"=="run" goto next
if /i "%~1"=="--input" (
    if "%~2"=="" goto usage
    set "KMEANS_INPUT=%~2"
    shift
    goto next
)
if /i "%~1"=="--passes" (
    if "%~2"=="" goto usage
    set "KMEANS_PASSES=%~2"
    shift
    goto next
)
if /i "%~1"=="--colors" (
    if "%~2"=="" goto usage
    set "KMEANS_COLORS=%~2"
    shift
    goto next
)
:usage
echo Usage: run.cmd [--Filter1 ^| --Filter2 ^| --Filter3 ^| --Filter4 ^| --FilterAll ^| --surface-portrait ^| --surface-portrait-legacy ^| --live ^| --feedback-portrait ^| --feedback-rank ^| --feedback-resize ^| --check-features] [--input path.bmp] [--passes count] [--colors 1..30]
exit /b 2
:next
shift
goto parse
:simulate
set "KMEANS_ROOT=%CD%"
set "KMEANS_BUILD=build\questa_%RANDOM%_%RANDOM%"
mkdir "%KMEANS_BUILD%" || exit /b 1
pushd "%KMEANS_BUILD%" || exit /b 1
vsim -c -do "do [file join $env(KMEANS_ROOT) sim run_questa.do]"
set "SIM_STATUS=%errorlevel%"
popd
exit /b %SIM_STATUS%

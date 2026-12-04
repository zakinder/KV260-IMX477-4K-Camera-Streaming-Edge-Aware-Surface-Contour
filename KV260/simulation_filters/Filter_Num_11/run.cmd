@echo off
setlocal DisableDelayedExpansion
set "log_path=%~dp0transcript.log"
set "run_status=1"
> "%log_path%" echo Filter_Num_11 started %date% %time% || goto log_error
echo Simulation output and progress: "%log_path%"
pushd "%~dp0" 2>>"%log_path%" || goto finish

rem Prefer the active Python environment, then try the Windows Python launcher.
set "python_cmd=python"
set "check_packages=import sys, numpy; from PIL import Image, JpegImagePlugin; sys.exit(sys.version_info[0] != 3)"
>>"%log_path%" echo Checking python for NumPy and Pillow.
%python_cmd% -c "%check_packages%" >>"%log_path%" 2>&1
if not errorlevel 1 goto run
set "python_cmd=py -3"
>>"%log_path%" echo Checking py -3 for NumPy and Pillow.
%python_cmd% -c "%check_packages%" >>"%log_path%" 2>&1
if not errorlevel 1 goto run

set "reason=Filter_Num_11 needs Python 3. Install it and reopen Command Prompt."
python -c "import sys; sys.exit(sys.version_info[0] != 3)" >nul 2>&1
if not errorlevel 1 goto python_packages
py -3 --version >nul 2>&1
if errorlevel 1 goto dependency_error
set "reason=Filter_Num_11 needs NumPy and Pillow. Run: py -3 -m pip install numpy pillow"
goto dependency_error
:python_packages
set "reason=Filter_Num_11 needs NumPy and Pillow. Run: python -m pip install numpy pillow"
:dependency_error
echo %reason% 1>&2
>>"%log_path%" echo %reason%
goto restore_directory

:run
>>"%log_path%" echo Running simulate.py with %python_cmd%.
%python_cmd% -u simulate.py %* >>"%log_path%" 2>&1
set "run_status=%errorlevel%"

:restore_directory
popd
:finish
>>"%log_path%" echo Exit code: %run_status%
echo Exit code %run_status%. Transcript: "%log_path%"
if "%run_status%"=="0" exit /b 0
goto failed

:log_error
echo Could not create "%log_path%". Check write access to the filter folder. 1>&2
:failed
rem Pause only for a one-shot Command Prompt opened by Explorer.
if defined CI goto done
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "if ([Console]::IsInputRedirected) { exit 1 }; try { $self = Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop; $cmd = Get-CimInstance Win32_Process -Filter ('ProcessId='+$self.ParentProcessId) -ErrorAction Stop; if ($cmd.CommandLine -match '\s/c\b' -and (Get-Process -Id $cmd.ParentProcessId -ErrorAction Stop).ProcessName -eq 'explorer') { exit 0 } } catch { }; exit 1" >nul 2>&1
if not errorlevel 1 pause
:done
exit /b %run_status%

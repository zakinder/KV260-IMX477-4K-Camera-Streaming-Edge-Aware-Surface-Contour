@echo off
setlocal DisableDelayedExpansion
rem run.cmd writes the transcript beside the launchers and preserves the run status.
"%~dp0run.cmd" --all %*

@echo off
rem ------------------------------------------------------------------------
rem  Telamisu setup - double-click this, or run .\install.ps1 in a terminal.
rem
rem  Same thing either way: it looks at the machine, asks what you want to
rem  make, shows one plain-English plan, and downloads only what that plan
rem  names - after you said yes to each command it prints.
rem
rem  Useful variants (add them after install.bat, or after .\install.ps1):
rem     -DryRun      probe and print the plan, download nothing
rem     -Verify      re-check an existing install, change nothing
rem     -Repair      fetch only what is missing or the wrong size
rem     -Uninstall   list what it made; with y, delete only its own files
rem     -Yes -Goal video,upscale -ModelsDir E:\tela\models -Profile auto
rem ------------------------------------------------------------------------
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
echo Setup ended. This window stays open so you can read what it said.
pause

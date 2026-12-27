@echo off
rem ------------------------------------------------------------------------
rem  Telamisu setup - double-click this and it takes care of the rest.
rem
rem  It reads the machine - graphics card, memory, the drives - and decides by
rem  itself the four things it used to ask about: which drive the model files
rem  go on, what you want to make, which video model the card can hold, and
rem  how much memory the engine may use. Each decision is printed with the
rem  reason beside it, then one plain-English plan, then the downloading.
rem  Nothing is asked of you. If the machine cannot run this, it says so, in
rem  the same plain words, before it starts a download that would fail.
rem
rem  Want to choose those four yourself? Add -Ask:
rem     install.bat -Ask
rem
rem  Other words you can add after install.bat (or after .\install.ps1):
rem     -Ask         answer the four questions yourself, one at a time
rem     -DryRun      look at the machine and print the plan, download nothing
rem     -Verify      re-check an existing install, change nothing
rem     -Repair      fetch only what is missing or the wrong size
rem     -Uninstall   list what it made; with y, delete only its own files
rem     -AllowTight  the drives are tight: use the one that fits anyway
rem     -AllowSlow   the card is below what the engine likes: run it slowly
rem     -Verbose     every detail on screen, for debugging
rem     -Goal video,upscale   -ModelsDir E:\tela\models   -Profile auto
rem
rem  Every word it printed is also saved in install-log.txt next to this
rem  file. That file is the thing to send somebody when something goes wrong.
rem ------------------------------------------------------------------------
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -Auto %*
echo.
echo Setup ended. This window stays open so you can read what it said.
echo The same words are in install-log.txt next to this file.
pause

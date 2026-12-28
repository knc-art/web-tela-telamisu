@echo off
setlocal EnableExtensions EnableDelayedExpansion
rem ---------------------------------------------------------------------------
rem  Telamisu launcher - starts the local sidecar and opens the page.
rem
rem    telamisu.bat        start (or just open the page if something already answers)
rem    telamisu-stop.bat   stop everything Telamisu started
rem
rem  Nothing is required. You can set these first and they win:
rem    TELA_HOME     folder that holds bin\tela.exe   (default: found by probing,
rem                  %USERPROFILE%\tela, %LOCALAPPDATA%\tela, C:\tela)
rem    HUB_PORT      port the page listens on         (default 8796)
rem    HUB_PROFILE   dedicated | lite | small   (default: hub\profile.txt, else dedicated)
rem    COMFY_HOME    ComfyUI root, only the still-image modes need it
rem    FFMPEG_HOME   folder holding ffmpeg.exe and ffprobe.exe, or keep them on PATH
rem
rem  Three one-line files can carry machine choices instead of environment variables:
rem    tela-home.txt   (repo root) - which folder holds bin\tela.exe
rem    models-dir.txt  (repo root) - where the bootstrap installer put the weights
rem    profile.txt     (this folder) - line 1: dedicated | lite | small
rem                                    line 2: retired (w4a8 | int8) - the launcher always
rem                                          boots int8; a w4a8 line is noted and ignored
rem ---------------------------------------------------------------------------

set "HERE=%~dp0"
if "%HUB_PORT%"=="" set "HUB_PORT=8796"

rem Which memory profile the page starts with. Order: HUB_PROFILE if you set it, then the first
rem line of hub\profile.txt (the bootstrap installer writes it after measuring this PC's GPU and
rem RAM), then dedicated. The second line of that file names the video model (retired in v1.0.4:
rem the sidecar notes it and boots int8) - it is not an environment variable, so this loop stops at line one.
rem The sidecar applies the same order, so launcher and page always agree.
if not defined HUB_PROFILE if exist "%HERE%profile.txt" for /f "usebackq tokens=1" %%p in ("%HERE%profile.txt") do if not "%%p"=="" if not defined HUB_PROFILE set "HUB_PROFILE=%%p"
if "%HUB_PROFILE%"=="" set "HUB_PROFILE=dedicated"

rem --- where is the engine? --------------------------------------------------
if not defined TELA_HOME if exist "%HERE%..\tela-home.txt" set /p TELA_HOME=<"%HERE%..\tela-home.txt"
if not defined TELA_HOME if exist "%USERPROFILE%\tela\bin\tela.exe" set "TELA_HOME=%USERPROFILE%\tela"
if not defined TELA_HOME if exist "%LOCALAPPDATA%\tela\bin\tela.exe" set "TELA_HOME=%LOCALAPPDATA%\tela"
if not defined TELA_HOME if exist "C:\tela\bin\tela.exe" set "TELA_HOME=C:\tela"
if not defined TELA_HOME set "TELA_HOME=%USERPROFILE%\tela"

rem --- working data lives under the engine folder, never in the repo ---------
rem Where the weights are: the bootstrap installer records the drive you picked in a one-line
rem models-dir.txt next to tela-home.txt. Same order as the sidecar: a TELA_MODELS set in the shell,
rem then that note while the folder is actually there, then <TELA_HOME>\models, which is all any
rem machine without the note has.
set "MODELS_NOTE="
if exist "%HERE%..\models-dir.txt" set /p MODELS_NOTE=<"%HERE%..\models-dir.txt"
if defined MODELS_NOTE set "MODELS_NOTE=%MODELS_NOTE:"=%"
rem obeyed only while the folder is really there, so a note left by a drive that moved cannot make
rem the page look empty - the same rule the sidecar uses.
if not defined TELA_MODELS if defined MODELS_NOTE if exist "%MODELS_NOTE%\" set "TELA_MODELS=%MODELS_NOTE%"
if not defined TELA_MODELS set "TELA_MODELS=%TELA_HOME%\models"
rem Scratch sits beside the weights, so a long render fills the drive you chose and not the one the
rem installer warned you about. With no note the parent is the engine folder, so this is unchanged.
set "MODELS_ROOT=%TELA_MODELS%"
for %%p in ("%MODELS_ROOT%\..") do set "MODELS_ROOT=%%~fp"
if not defined TELA_SPILL_DIR set "TELA_SPILL_DIR=%MODELS_ROOT%\spill"
set "TELA_OUTPUT_DIR=%TELA_HOME%\output"
set "TELA_UPLOAD_DIR=%TELA_HOME%\uploads"
for %%d in (output uploads logs) do if not exist "%TELA_HOME%\%%d" mkdir "%TELA_HOME%\%%d" 2>nul
if not exist "%TELA_SPILL_DIR%" mkdir "%TELA_SPILL_DIR%" 2>nul

rem --- already running? then do not start a second one -----------------------
rem ...but only when what answers is serving THIS folder's page at THIS folder's version. A sidecar
rem started from a copy of the app that has since moved - a USB stick pulled out, a folder renamed -
rem keeps the port and answers the browser with its own "UI file is absent" note; an older version
rem left running answers with its own older page. Either way the port is released and this folder's
rem copy is started instead. A sidecar serving a real, current page is left alone.
set "VER="
if exist "%HERE%..\VERSION" for /f %%v in ('type "%HERE%..\VERSION"') do set "VER=%%v"
curl.exe -s -f -o nul -m 2 "http://127.0.0.1:%HUB_PORT%/healthz" 2>nul
if errorlevel 1 goto startsidecar
curl.exe -s -m 3 "http://127.0.0.1:%HUB_PORT%/" 2>nul | findstr /c:"<title>Telamisu v%VER%" >nul 2>&1
if not errorlevel 1 goto alreadyup
echo.
echo  A Telamisu sidecar is answering on port %HUB_PORT% but is not serving this folder's
echo  page - it was started from a copy of the app that has since moved or been unplugged,
echo  or an older version was left running. Stopping it, then starting this folder's copy.
echo.
for /f "tokens=2" %%p in ('powershell.exe -NoProfile -Command "(Get-NetTCPConnection -LocalPort %HUB_PORT% -State Listen -ErrorAction SilentlyContinue ^| Select-Object -First 1).OwningProcess"') do taskkill /PID %%p /F >nul 2>&1
ping -n 2 127.0.0.1 >nul
goto startsidecar

:alreadyup
echo Telamisu is already answering on http://127.0.0.1:%HUB_PORT%/ - opening it.
start "" "http://127.0.0.1:%HUB_PORT%/"
exit /b 0

:startsidecar

rem --- honest warning, but still start: the page can show what is missing ----
if not exist "%TELA_HOME%\bin\tela.exe" (
  echo.
  echo  Telamisu: no Tela engine at "%TELA_HOME%\bin\tela.exe"
  echo  The page will still open and will tell you what it is missing.
  echo  Point TELA_HOME at the folder that holds bin\tela.exe and start again,
  echo  or see docs\ENGINE.md for how to install the engine.
  echo.
)

echo Starting the Telamisu sidecar on port %HUB_PORT% ...
start "Telamisu sidecar" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%HERE%telamisu-server.ps1" -Port %HUB_PORT%

rem --- wait for it, then open the page --------------------------------------
set /a _tries=0
:waitloop
ping -n 2 127.0.0.1 >nul
curl.exe -s -f -o nul -m 2 "http://127.0.0.1:%HUB_PORT%/healthz" 2>nul
if not errorlevel 1 goto ready
set /a _tries+=1
if %_tries% lss 30 goto waitloop

echo.
echo  Telamisu did not answer on port %HUB_PORT% within 30 seconds.
echo  Look in the minimized "Telamisu sidecar" window, or in
echo    "%TELA_HOME%\logs\telamisu-hub.log"
echo  Common causes: the port is taken, or PowerShell scripts are blocked
echo  (run: Set-ExecutionPolicy -Scope CurrentUser RemoteSigned).
echo.
exit /b 1

:ready
echo Telamisu is up: http://127.0.0.1:%HUB_PORT%/
start "" "http://127.0.0.1:%HUB_PORT%/"
exit /b 0

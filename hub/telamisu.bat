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
rem  Two one-line files can carry machine choices instead of environment variables:
rem    tela-home.txt   (repo root) - which folder holds bin\tela.exe
rem    profile.txt     (this folder) - line 1: dedicated | lite | small
rem                                    line 2: which video model to boot, w4a8 | int8
rem ---------------------------------------------------------------------------

set "HERE=%~dp0"
if "%HUB_PORT%"=="" set "HUB_PORT=8796"

rem Which memory profile the page starts with. Order: HUB_PROFILE if you set it, then the first
rem line of hub\profile.txt (the bootstrap installer writes it after measuring this PC's GPU and
rem RAM), then dedicated. The second line of that file names the video model, which the sidecar
rem reads itself - it is not an environment variable, so this loop deliberately stops at line one.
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
for %%d in (output spill uploads logs) do if not exist "%TELA_HOME%\%%d" mkdir "%TELA_HOME%\%%d" 2>nul
set "TELA_MODELS=%TELA_HOME%\models"
set "TELA_OUTPUT_DIR=%TELA_HOME%\output"
set "TELA_SPILL_DIR=%TELA_HOME%\spill"
set "TELA_UPLOAD_DIR=%TELA_HOME%\uploads"

rem --- already running? then do not start a second one -----------------------
curl.exe -s -f -o nul -m 2 "http://127.0.0.1:%HUB_PORT%/healthz" 2>nul
if not errorlevel 1 (
  echo Telamisu is already answering on http://127.0.0.1:%HUB_PORT%/ - opening it.
  start "" "http://127.0.0.1:%HUB_PORT%/"
  exit /b 0
)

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

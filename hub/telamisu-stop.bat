@echo off
setlocal EnableExtensions EnableDelayedExpansion
rem ---------------------------------------------------------------------------
rem  Stops Telamisu: releases the GPU, ends the sidecar, ends any render pass
rem  that is still running and stops the Tela engine itself.
rem  Safe to run twice. Safe to run when nothing is up.
rem ---------------------------------------------------------------------------

set "HERE=%~dp0"
if "%HUB_PORT%"=="" set "HUB_PORT=8796"
if not defined TELA_HOME if exist "%HERE%..\tela-home.txt" set /p TELA_HOME=<"%HERE%..\tela-home.txt"
if not defined TELA_HOME if exist "%USERPROFILE%\tela\bin\tela.exe" set "TELA_HOME=%USERPROFILE%\tela"
if not defined TELA_HOME if exist "%LOCALAPPDATA%\tela\bin\tela.exe" set "TELA_HOME=%LOCALAPPDATA%\tela"
if not defined TELA_HOME if exist "C:\tela\bin\tela.exe" set "TELA_HOME=C:\tela"
if not defined TELA_HOME set "TELA_HOME=%USERPROFILE%\tela"

echo Stopping Telamisu on port %HUB_PORT% ...

rem 1. Ask the sidecar to let go of the GPU first (this stops ComfyUI too).
curl.exe -s -f -o nul -m 10 -X POST "http://127.0.0.1:%HUB_PORT%/comfy/stop" 2>nul
rem 2. Then the engine, so it flushes its own state instead of being killed.
curl.exe -s -f -o nul -m 20 "http://127.0.0.1:%HUB_PORT%/stop" 2>nul

rem 3. A render pass that is mid-flight lives in its own cmd window; end it too.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^(cmd|conhost)\.exe$' -and $_.CommandLine -match 'upscale-studio|img-render' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }" >nul 2>&1

rem 4. The sidecar process: by its pid file, and by its command line as a backup.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$f='%HERE%telamisu-hub.pid'; if (Test-Path -LiteralPath $f) { $t=(Get-Content -LiteralPath $f -Raw); if ($t -match '\d+') { Stop-Process -Id ([int]$matches[0]) -Force -ErrorAction SilentlyContinue } }" >nul 2>&1
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'telamisu-server' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }" >nul 2>&1

rem 5. Anything still holding the model weights.
taskkill /IM tela.exe /F >nul 2>&1

if exist "%HERE%telamisu-hub.pid" del /q "%HERE%telamisu-hub.pid" 2>nul
if exist "%HERE%telamisu-serve.pid" del /q "%HERE%telamisu-serve.pid" 2>nul
if exist "%HERE%telamisu-comfy.pid" del /q "%HERE%telamisu-comfy.pid" 2>nul

echo Done. Run telamisu.bat to start again.
exit /b 0

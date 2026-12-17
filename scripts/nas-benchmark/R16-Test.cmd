@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R16-Test.ps1"
set "EXIT=%ERRORLEVEL%"
echo R16 reports are in R16-results beside this launcher.
pause
exit /b %EXIT%

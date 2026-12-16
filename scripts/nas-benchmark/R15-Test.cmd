@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R15-Test.ps1"
set "EXIT=%ERRORLEVEL%"
echo R15 results are in R15-results beside this launcher.
pause
exit /b %EXIT%

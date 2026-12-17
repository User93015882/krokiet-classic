@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R17-Test.ps1"
set "EXIT=%ERRORLEVEL%"
echo R17 results are in R17-results beside this launcher.
pause
exit /b %EXIT%

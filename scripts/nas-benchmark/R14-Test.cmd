@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R14-Test.ps1"
set "EXIT=%ERRORLEVEL%"
echo.
echo R14 results are stored in R14-results beside the launcher.
pause
exit /b %EXIT%

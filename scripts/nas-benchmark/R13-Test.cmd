@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R13-Test.ps1"
set "EXIT=%ERRORLEVEL%"
echo.
echo R13 results are stored in R13-results next to this launcher.
pause
exit /b %EXIT%

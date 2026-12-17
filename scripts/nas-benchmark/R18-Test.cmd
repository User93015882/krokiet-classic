@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R18-Test.ps1"
set "RESULT=%ERRORLEVEL%"
echo R18 results are in R18-results beside this launcher.
pause
exit /b %RESULT%

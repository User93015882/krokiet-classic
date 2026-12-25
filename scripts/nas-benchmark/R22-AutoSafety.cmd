@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R22-AutoSafety.ps1"
set "RESULT=%ERRORLEVEL%"
echo.
if not "%RESULT%"=="0" echo R22 stopped or was not verified. See R22-Auto-results.
pause
exit /b %RESULT%

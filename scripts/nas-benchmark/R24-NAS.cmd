@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R24-Launch.ps1" -Policy persistent
set "KROKIET_CODE=%ERRORLEVEL%"
echo Exit code: %KROKIET_CODE%
pause
exit /b %KROKIET_CODE%

@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R20-Launch.ps1" -Profile
exit /b %ERRORLEVEL%

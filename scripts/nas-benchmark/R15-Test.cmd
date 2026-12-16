@echo off
setlocal
fltmc >nul 2>&1
if errorlevel 1 (
  echo R15 creates a disposable Windows localhost SMB share and requires UAC approval.
  powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','\"%~dp0R15-Test.ps1\"')"
  exit /b %ERRORLEVEL%
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R15-Test.ps1"
set "EXIT=%ERRORLEVEL%"
echo R15 results are saved in the R15-results folder beside this launcher.
pause
exit /b %EXIT%

@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R21-CacheProfile.ps1" -Mode reference
if errorlevel 1 (
  echo R21 launcher failed. Check R21-results.
  pause
  exit /b 1
)
exit /b 0

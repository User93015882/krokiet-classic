@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R19-Test.ps1"
set "EXITCODE=%ERRORLEVEL%"
echo R19 results saved in R19-results. Do not use any file deletion tools while benchmarking.
pause
exit /b %EXITCODE%

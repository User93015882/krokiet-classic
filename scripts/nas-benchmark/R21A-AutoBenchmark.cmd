@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0R21A-AutoBenchmark.ps1"
set "RESULT=%ERRORLEVEL%"
echo.
if not "%RESULT%"=="0" echo Benchmark stopped or failed. See the report folder.
pause
exit /b %RESULT%

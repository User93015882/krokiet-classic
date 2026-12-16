@echo off
setlocal
rem Krokiet NAS read-only performance benchmark launcher.
rem Launch only one instance at a time; use identical folders and filters.
set "KROKIET_V26K_DIRECT_FALLBACK_ROOT="
set "KROKIET_V26L_DIRECTORY_ID_ROOT="
set "KROKIET_V26W_SINGLE_CANDIDATE_DIRECT="
set "KROKIET_V26V_ID_TIMING="
set "KROKIET_V26Q_FAST_ROOT="
set "KROKIET_PARITY_FINGERPRINT=1"
set "KROKIET_V26U_LARGE_DIR_LIST="
set "KROKIET_V26K_DIRECT_FALLBACK_ROOT=W:\Incoming"
set "KROKIET_V26L_DIRECTORY_ID_ROOT=W:\Incoming"
set "KROKIET_V26W_SINGLE_CANDIDATE_DIRECT=1"
set "KROKIET_V26V_ID_TIMING=1"
rem Generate a cross-log run ID once per launch (not per scan).
for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmssfff"') do set "KROKIET_BENCHMARK_RUN_ID=%%I-%RANDOM%"
set "KROKIET_BENCHMARK_MODE=directory"
echo Benchmark run ID: %KROKIET_BENCHMARK_RUN_ID%  Mode: directory
echo Krokiet EXPERIMENTAL directory identity for W:\Incoming only.
echo Verify duplicate counts and scan logs against baseline. Do not delete results.
"%~dp0krokiet.exe"
endlocal

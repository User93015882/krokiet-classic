@echo off
setlocal
rem Krokiet NAS read-only performance benchmark launcher.
rem Launch only one instance at a time; use identical folders and filters.
set "KROKIET_V26K_DIRECT_FALLBACK_ROOT="
set "KROKIET_V26L_DIRECTORY_ID_ROOT="
set "KROKIET_V26W_SINGLE_CANDIDATE_DIRECT="
set "KROKIET_V26V_ID_TIMING="
set "KROKIET_V26Q_FAST_ROOT="
set "KROKIET_V26U_LARGE_DIR_LIST="
echo Krokiet BASELINE: legacy Windows file identity. No fast-path switches.
"%~dp0krokiet.exe"
endlocal

# R21: explicitly requested, verified NAS cache-maintenance A/B profiling.
# No writes to NAS; GUI destructive actions must not be used.
param([Parameter(Mandatory=$true)][ValidateSet('reference','fast')][string]$Mode)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
$reports=Join-Path $here 'R21-results'
New-Item -ItemType Directory -Path $reports -Force | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$log=Join-Path $reports "R21-$Mode-$stamp.txt"
$root='W:\Incoming'
$exe=Join-Path $here 'krokiet.exe'
$keys=@('KROKIET_V26K_DIRECT_FALLBACK_ROOT','KROKIET_V26L_DIRECTORY_ID_ROOT',
 'KROKIET_V26W_SINGLE_CANDIDATE_DIRECT','KROKIET_V26V_ID_TIMING',
 'KROKIET_V26O_TRAVERSAL_DIAG','KROKIET_V26Q_FAST_ROOT','KROKIET_V26U_LARGE_DIR_LIST',
 'KROKIET_V26R_DIRECTORY_SAMPLE','KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT',
 'KROKIET_R21_CACHE_PROFILE','KROKIET_PARITY_FINGERPRINT','KROKIET_BENCHMARK_RUN_ID',
 'KROKIET_BENCHMARK_MODE')
function Note([string]$m){$m | Tee-Object -FilePath $log -Append}
try{
  foreach($key in $keys){Remove-Item "Env:$key" -ErrorAction SilentlyContinue}
  Note "R21_START run_id=R21-$Mode-$stamp mode=$Mode"
  $principal=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
  $elevated=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  Note "R21_CONTEXT elevated=$elevated"
  if($elevated){throw 'Run from normal Windows Explorer, NOT Run as administrator. Elevated processes may not see your mapped drives.'}
  if(-not (Test-Path -LiteralPath $exe -PathType Leaf)){throw 'Missing krokiet.exe. Extract the entire inner release ZIP.'}
  $drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
  if(-not $drive){throw 'W: is not visible to this process. Check the mapping in the same non-elevated session.'}
  if($drive.DriveType -ne 4){throw 'W: is not a mapped network drive; refusing the experiment.'}
  if(([string]$drive.ProviderName).TrimEnd('\') -ine '\\192.168.45.21\data'){throw 'W: maps to a different share; refusing the experiment.'}
  if(-not (Test-Path -LiteralPath $root -PathType Container)){throw 'W:\Incoming is not accessible to this process.'}
  $item=Get-Item -LiteralPath $root -Force
  if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Source is a reparse point; refusing the experiment.'}
  Note 'R21_VERIFIED share_verified=True source=W:\Incoming'
  $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT=$root
  $env:KROKIET_V26L_DIRECTORY_ID_ROOT=$root
  $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1'
  $env:KROKIET_V26O_TRAVERSAL_DIAG='1'
  $env:KROKIET_V26V_ID_TIMING='1'
  $env:KROKIET_PARITY_FINGERPRINT='1'
  $env:KROKIET_BENCHMARK_RUN_ID="R21-$Mode-$stamp"
  $env:KROKIET_BENCHMARK_MODE='directory'
  $env:KROKIET_R21_CACHE_PROFILE=$Mode
  if($Mode -eq 'fast'){$env:KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT=$root}
  Note "R21_SETTINGS directory_identity=True forced_cache_maintenance=True cache_profile=$Mode"
  Note 'R21 test: select ONLY W:\Incoming, Duplicate Files, Content (BLAKE3), Use cache and Delete automatically outdated cache entries. Do one scan, close the GUI, save logs. No delete/move/hardlink actions.'
  Note 'R21 maintenance modifies local cache metadata only. Fast mode may retain stale cache records; normal R20-Launch.cmd remains unmodified in behaviour.'
  $process=Start-Process -FilePath $exe -WorkingDirectory $here -PassThru -Wait
  $exitCode=[int]$process.ExitCode
  Note "R21_EXIT code=$exitCode"
  exit $exitCode
}catch{
  Note ('R21_LAUNCH_ERROR '+$_.Exception.Message)
  exit 1
}finally{
  foreach($key in $keys){Remove-Item "Env:$key" -ErrorAction SilentlyContinue}
}

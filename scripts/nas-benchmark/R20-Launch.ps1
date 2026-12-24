# R20 controlled launcher: enable Directory Identity only on VERIFIED mapped NAS.
# No writes to the NAS. No executable scanning/deletion is triggered by this launcher.
param(
  [switch]$Baseline,
  [switch]$Profile
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
$exe=Join-Path $here 'krokiet.exe'
$reports=Join-Path $here 'R20-results'
New-Item -ItemType Directory -Path $reports -Force | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$log=Join-Path $reports "R20-launch-$stamp.txt"
function Note([string]$m){$m | Tee-Object -FilePath $log -Append}
try {
  if(-not (Test-Path -LiteralPath $exe -PathType Leaf)){
    throw 'Missing krokiet.exe. Extract the entire inner release ZIP.'
  }
  # Never inherit acceleration settings from a calling shell.
  $env:KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT=''
  $env:KROKIET_R21_CACHE_PROFILE=''
  $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT=''
  $env:KROKIET_V26L_DIRECTORY_ID_ROOT=''
  $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT=''
  $env:KROKIET_V26V_ID_TIMING=''
  $env:KROKIET_V26O_TRAVERSAL_DIAG=''
  $env:KROKIET_V26Q_FAST_ROOT=''
  $env:KROKIET_V26U_LARGE_DIR_LIST=''
  $env:KROKIET_V26R_DIRECTORY_SAMPLE=''
  $env:KROKIET_PARITY_FINGERPRINT='1'
  $env:KROKIET_BENCHMARK_RUN_ID="R20-$stamp"
  $env:KROKIET_BENCHMARK_MODE='baseline'
  $verified=$false
  if(-not $Baseline){
    # Native CIM reports the mapped drive's actual UNC target. A matching
    # folder name by itself is NOT sufficient to opt into SMB-specific APIs.
    $drive=$null
    try {
      $drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
    }catch{
      Note 'R20_NOTE mapped-drive lookup failed; using baseline safely.'
    }
    if($drive -and $drive.DriveType -eq 4 -and
      ([string]$drive.ProviderName).TrimEnd('\') -ieq '\\192.168.45.21\data' -and
      (Test-Path -LiteralPath 'W:\Incoming' -PathType Container)){
      $item=Get-Item -LiteralPath 'W:\Incoming' -Force
      if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        $verified=$true
      }
    }
  }
  if($verified){
    $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT='W:\Incoming'
    $env:KROKIET_V26L_DIRECTORY_ID_ROOT='W:\Incoming'
    $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1'
    $env:KROKIET_BENCHMARK_MODE='directory'
  }
  if($Profile){
    # Opt-in overhead: profiling logs are LOCALAPPDATA only, no NAS writes.
    $env:KROKIET_V26O_TRAVERSAL_DIAG='1'
    $env:KROKIET_V26V_ID_TIMING='1'
  }
  Note "R20_START run_id=$($env:KROKIET_BENCHMARK_RUN_ID) mode=$($env:KROKIET_BENCHMARK_MODE) share_verified=$verified profile=$([bool]$Profile) baseline_requested=$([bool]$Baseline)"
  if(-not $verified){
    Note 'R20_FALLBACK baseline: override requested or NAS mapping/source failed verification.'
  }else{
    Note 'R20_DIRECTORY_ON: accelerated identity ONLY for verified W:\Incoming; other paths use baseline identity.'
  }
  Note 'R20 safety: GUI actions may modify files. Do not delete/move any results during validation.'
  # Start-Process exposes an explicit Process.ExitCode for Windows GUI
  # subsystem executables. PowerShell's automatic $LASTEXITCODE is not
  # reliably created by direct GUI invocation under StrictMode.
  # Start-Process inherits the process environment configured above.
  $process=Start-Process -FilePath $exe -WorkingDirectory $here -PassThru -Wait
  $exitCode=[int]$process.ExitCode
  Note "R20_EXIT code=$exitCode"
  if($exitCode -ne 0){exit $exitCode}
}catch{
  Note ('R20_LAUNCH_ERROR '+$_.Exception.Message)
  exit 1
}finally{
  foreach($key in @('KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT','KROKIET_R21_CACHE_PROFILE','KROKIET_V26K_DIRECT_FALLBACK_ROOT','KROKIET_V26L_DIRECTORY_ID_ROOT',
    'KROKIET_V26W_SINGLE_CANDIDATE_DIRECT','KROKIET_V26V_ID_TIMING',
    'KROKIET_V26O_TRAVERSAL_DIAG','KROKIET_V26Q_FAST_ROOT',
    'KROKIET_V26U_LARGE_DIR_LIST','KROKIET_V26R_DIRECTORY_SAMPLE',
    'KROKIET_PARITY_FINGERPRINT','KROKIET_BENCHMARK_RUN_ID','KROKIET_BENCHMARK_MODE')){
    Remove-Item "Env:$key" -ErrorAction SilentlyContinue
  }
}

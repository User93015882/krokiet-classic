# R19: six entirely read-only full-scale scans of \\192.168.45.21\data\Incoming
# No directories created on the NAS; no modification/delete/move actions.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
$exe=Join-Path $here 'r19-czkawka-core-tests.exe'
$reports=Join-Path $here 'R19-results'
New-Item -ItemType Directory -Path $reports -Force | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$log=Join-Path $reports "R19-$stamp.txt"
$json=Join-Path $reports "R19-$stamp.json"
function Note([string]$message){$message | Tee-Object -FilePath $log -Append}
$state=[ordered]@{
 started=(Get-Date).ToString('o')
 share='NOT_VERIFIED'
 folder='NOT_VERIFIED'
 mode_sequence=@('baseline','directory','directory','baseline','baseline','directory')
 scan_configuration='BLAKE3,recursive,min_size=0,cache=disabled,hide_hardlinks=true'
 scans=@()
 all_fingerprints_identical='NOT_VERIFIED'
 baseline_median_seconds=$null
 directory_median_seconds=$null
 median_speedup=$null
 summary='INCOMPLETE'
}
try{
 if(-not(Test-Path -LiteralPath $exe -PathType Leaf)){throw 'R19 test executable missing: extract the complete release ZIP'}
 $drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
 if(-not $drive -or $drive.DriveType -ne 4 -or
    ([string]$drive.ProviderName).TrimEnd('\') -ine '\\192.168.45.21\data'){
    throw 'Refusing scan: W: mapping does not match \\192.168.45.21\data'
 }
 $state.share='VERIFIED_192.168.45.21_DATA'
 if(-not(Test-Path -LiteralPath 'W:\Incoming' -PathType Container)){
    throw 'W:\Incoming unavailable; refusing to treat empty/inaccessible tree as a valid scan'
 }
 $state.folder='VERIFIED_W_INCOMING'
 Note 'R19 read-only real Synology benchmark: 3 baseline and 3 directory scans; no NAS writes.'
 $env:KROKIET_R19_ACK='read-only-verified-synology-data-incoming'
 $env:KROKIET_PARITY_FINGERPRINT='0'
 $env:KROKIET_V26Q_FAST_ROOT=''
 $env:KROKIET_V26U_LARGE_DIR_LIST=''
 $env:KROKIET_V26V_ID_TIMING='1'
 $results=New-Object System.Collections.Generic.List[object]
 for($i=0;$i -lt $state.mode_sequence.Count;$i++){
    $mode=[string]$state.mode_sequence[$i]
    $index=$i+1
    # Reverify mapping and source between scans. Fail closed after any disconnect.
    $drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
    if(-not $drive -or ([string]$drive.ProviderName).TrimEnd('\') -ine '\\192.168.45.21\data' -or
       -not(Test-Path -LiteralPath 'W:\Incoming' -PathType Container)){
       throw "R19 mapped NAS source changed or became inaccessible before scan $index"
    }
    $env:KROKIET_BENCHMARK_MODE=$mode
    $env:KROKIET_BENCHMARK_RUN_ID="R19-$stamp-$index-$mode"
    if($mode -eq 'directory'){
      $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT='W:\Incoming'
      $env:KROKIET_V26L_DIRECTORY_ID_ROOT='W:\Incoming'
      $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1'
    }else{
      $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT=''
      $env:KROKIET_V26L_DIRECTORY_ID_ROOT=''
      $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT=''
    }
    $stdout=Join-Path $reports "R19-$stamp-$index-$mode-stdout.txt"
    $stderr=Join-Path $reports "R19-$stamp-$index-$mode-stderr.txt"
    Note "R19_START run=$index mode=$mode"
    $wall=[Diagnostics.Stopwatch]::StartNew()
    # Separate process per run ensures no stale in-process identity caches.
    $proc=Start-Process -FilePath $exe -ArgumentList @('v26al_r19_real_nas_scan','--nocapture','--test-threads=1') -PassThru -Wait -NoNewWindow -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $wall.Stop()
    $output=[string](Get-Content -LiteralPath $stdout -Raw)
    $errText=[string](Get-Content -LiteralPath $stderr -Raw)
    # Do not copy arbitrary engine stdout to summary; avoid filenames in reports.
    $regex=('R19_PASS REAL_NAS_SCAN mode='+$mode+' groups=(\d+) members=(\d+) extra_copies=(\d+) fingerprint=([a-f0-9]{64}) elapsed_ms=(\d+) no_cache=true read_only=true')
    $m=[regex]::Match($output,$regex)
    $passed=($proc.HasExited -and $m.Success -and
      $output.Contains('test result: ok. 1 passed; 0 failed;') -and
      $output -notmatch 'test result: FAILED|test .* \.\.\. FAILED|panicked at')
    $exitCode=$null
    try{$exitCode=$proc.ExitCode}catch{$exitCode=$null}
    if($null -ne $exitCode -and $exitCode -ne 0){$passed=$false}
    if(-not $passed){
      Note "R19_RUN_FAIL run=$index mode=$mode elapsed_wall_s=$([Math]::Round($wall.Elapsed.TotalSeconds,2)) exit=$(if($null -eq $exitCode){'UNAVAILABLE'}else{$exitCode})"
      throw "R19 scan $index $mode failed; see $stdout and $stderr"
    }
    $entry=[ordered]@{
      run=$index; mode=$mode
      groups=[int]$m.Groups[1].Value
      members=[int]$m.Groups[2].Value
      extra_copies=[int]$m.Groups[3].Value
      fingerprint=$m.Groups[4].Value
      scan_seconds=[Math]::Round(([double]$m.Groups[5].Value)/1000.0,3)
      wall_seconds=[Math]::Round($wall.Elapsed.TotalSeconds,3)
      result='PASS'
    }
    $results.Add([pscustomobject]$entry)
    $state.scans=@($results.ToArray())
    Note "R19_PASS run=$index mode=$mode groups=$($entry.groups) members=$($entry.members) extra_copies=$($entry.extra_copies) fingerprint=$($entry.fingerprint) scan_seconds=$($entry.scan_seconds)"
    if($results.Count -gt 1){
      $first=$results[0]
      if($entry.fingerprint -cne $first.fingerprint -or
        $entry.groups -ne $first.groups -or $entry.members -ne $first.members -or
        $entry.extra_copies -ne $first.extra_copies){
        throw "R19 RESULT_PARITY_MISMATCH at scan $index. NAS may have changed; do not enable fast mode."
      }
    }
 }
 # No performance conclusion until all six scans are complete and identical.
 $baseline=@($results | Where-Object {$_.mode -eq 'baseline'} | ForEach-Object {[double]$_.scan_seconds} | Sort-Object)
 $directory=@($results | Where-Object {$_.mode -eq 'directory'} | ForEach-Object {[double]$_.scan_seconds} | Sort-Object)
 if($baseline.Count -ne 3 -or $directory.Count -ne 3){throw 'R19 missing required repeat runs'}
 $baseMedian=$baseline[1]
 $dirMedian=$directory[1]
 if($dirMedian -le 0){throw 'R19 invalid directory scan time'}
 $state.baseline_median_seconds=$baseMedian
 $state.directory_median_seconds=$dirMedian
 $state.median_speedup=[Math]::Round($baseMedian/$dirMedian,3)
 $state.all_fingerprints_identical='PASS'
 $state.summary='PASS_READONLY_REAL_NAS_PARITY_AND_REPEATS'
 Note "R19_COMPLETE scans=6 parity=PASS baseline_median_seconds=$baseMedian directory_median_seconds=$dirMedian median_speedup=$($state.median_speedup)"
}catch{
 $state.summary='FAILED_OR_NOT_VERIFIED'
 Note ('R19_ERROR '+$_.Exception.Message)
}finally{
 $state.ended=(Get-Date).ToString('o')
 $state | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $json -Encoding UTF8
 Note "R19 saved $json"
 foreach($key in @('KROKIET_R19_ACK','KROKIET_PARITY_FINGERPRINT','KROKIET_V26Q_FAST_ROOT',
 'KROKIET_V26U_LARGE_DIR_LIST','KROKIET_V26V_ID_TIMING','KROKIET_BENCHMARK_MODE',
 'KROKIET_BENCHMARK_RUN_ID','KROKIET_V26K_DIRECT_FALLBACK_ROOT',
 'KROKIET_V26L_DIRECTORY_ID_ROOT','KROKIET_V26W_SINGLE_CANDIDATE_DIRECT')){
   Remove-Item "Env:$key" -ErrorAction SilentlyContinue
 }
}
if($state.summary -ne 'PASS_READONLY_REAL_NAS_PARITY_AND_REPEATS'){exit 1}

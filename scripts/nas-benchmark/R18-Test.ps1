# R18 exact duplicate-group parity on DISPOSABLE child of W:\ = \\192.168.45.21\data.
# Never modifies SMB share settings, W:\Incoming, or existing user files.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
$exe=Join-Path $here 'r18-czkawka-core-tests.exe'
$reports=Join-Path $here 'R18-results'
New-Item -ItemType Directory -Path $reports -Force | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$log=Join-Path $reports "R18-$stamp.txt"
$json=Join-Path $reports "R18-$stamp.json"
$stdout=Join-Path $reports "R18-$stamp-engine-stdout.txt"
$stderr=Join-Path $reports "R18-$stamp-engine-stderr.txt"
function Note([string]$m){$m|Tee-Object -FilePath $log -Append}
$state=[ordered]@{
 started=(Get-Date).ToString('o')
 mapping='NOT_VERIFIED'
 fixture='NOT_CREATED'
 baseline_directory_exact_membership='NOT_RUN'
 fixture_expected_membership='NOT_RUN'
 cleanup='NOT_NEEDED'
 summary='INCOMPLETE'
}
$token=$null
$root=$null
$created=$false
try {
  if(-not(Test-Path -LiteralPath $exe -PathType Leaf)){throw 'Missing R18 core test executable: extract complete release ZIP.'}
  $disk=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
  if(-not $disk -or $disk.DriveType -ne 4 -or
     ([string]$disk.ProviderName).TrimEnd('\') -ine '\\192.168.45.21\data'){
    throw 'W: mapping does not equal \\192.168.45.21\data: no files changed'
  }
  if(-not(Test-Path -LiteralPath 'W:\' -PathType Container)){throw 'W: is not accessible'}
  $state.mapping='VERIFIED_192.168.45.21_DATA'
  $token=[guid]::NewGuid().ToString('N')
  $root=Join-Path 'W:\' ('Krokiet_R18_Test_'+$token.Substring(0,12))
  if(Test-Path -LiteralPath $root){throw 'R18 fixture naming collision'}
  New-Item -Path $root -ItemType Directory -ErrorAction Stop | Out-Null
  $created=$true
  [IO.File]::WriteAllText((Join-Path $root '.krokiet-r18-owned'),$token)
  # Exactly 20 duplicate groups (10 distinct files/group) and 800 unique files.
  # All fixtures have the same length, forcing actual hashing to distinguish them.
  for($i=0;$i -lt 1000;$i++){
    if($i -lt 200){
      $group=[int][Math]::Floor($i/10)
      $content=('DUPLICATE-GROUP-{0:d2}-SYN-TEST' -f $group)
    }else{
      $content=('UNIQUE-FILE-{0:d4}-SYN-TEST' -f $i)
    }
    $bytes=[Text.Encoding]::ASCII.GetBytes($content.PadRight(64,'_'))
    [IO.File]::WriteAllBytes((Join-Path $root ('fixture_{0:d4}.dat' -f $i)),$bytes)
  }
  $state.fixture='CREATED_1000_FILES_20_GROUPS_800_UNIQUE'
  Note "R18 prepared 1000 static disposable fixtures beneath $root (20 groups x 10 files; 800 unique)."
  $env:KROKIET_R18_FIXTURE_DIR=$root
  $env:KROKIET_R18_ACK='verified-data-share-owned-test-folder'
  $env:KROKIET_R18_TOKEN=$token
  $env:KROKIET_PARITY_FINGERPRINT='0'
  $env:KROKIET_V26Q_FAST_ROOT=''
  $env:KROKIET_V26U_LARGE_DIR_LIST=''
  # Each mode gets a fresh process. No unsafe Rust environment updates and
  # no same-process identity caches carried from baseline into directory.
  $fingerprints=@{}
  foreach($mode in @('baseline','directory')){
    $env:KROKIET_BENCHMARK_MODE=$mode
    $env:KROKIET_BENCHMARK_RUN_ID="R18-$stamp-$mode"
    if($mode -eq 'directory'){
      $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT=$root
      $env:KROKIET_V26L_DIRECTORY_ID_ROOT=$root
      $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1'
    }else{
      $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT=''
      $env:KROKIET_V26L_DIRECTORY_ID_ROOT=''
      $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT=''
    }
    $modeStdout=Join-Path $reports "R18-$stamp-$mode-stdout.txt"
    $modeStderr=Join-Path $reports "R18-$stamp-$mode-stderr.txt"
    Note "R18_START mode=$mode fixture_file_count=1000 cache_disabled=true"
    $proc=Start-Process -FilePath $exe -ArgumentList @('v26al_r18_synology_exact_membership_parity','--nocapture','--test-threads=1') -NoNewWindow -PassThru -Wait -RedirectStandardOutput $modeStdout -RedirectStandardError $modeStderr
    $output=[string](Get-Content -LiteralPath $modeStdout -Raw)
    $errText=[string](Get-Content -LiteralPath $modeStderr -Raw)
    Add-Content -LiteralPath $log -Value $output
    if($errText){Add-Content -LiteralPath $log -Value $errText}
    $exitCode=$null
    try{$exitCode=$proc.ExitCode}catch{$exitCode=$null}
    $tag="R18_PASS FIXTURE_ORACLE mode=$mode groups=20 members=200 extra_copies=180 fingerprint="
    $marker=$output.Contains($tag)
    $success=($output -match 'test result: ok\. 1 passed; 0 failed;')
    $failed=($output -match 'test result: FAILED|test .* \.\.\. FAILED|panicked at')
    $match=[regex]::Match($output,('R18_PASS FIXTURE_ORACLE mode='+$mode+' groups=20 members=200 extra_copies=180 fingerprint=([a-f0-9]{64})'))
    Note "R18_VERIFY mode=$mode finished=$($proc.HasExited) exit=$(if($null -eq $exitCode){'UNAVAILABLE'}else{$exitCode}) oracle=$marker rust_pass=$success rust_fail=$failed"
    if(-not $proc.HasExited -or -not $marker -or -not $success -or $failed -or
       -not $match.Success -or ($null -ne $exitCode -and $exitCode -ne 0)){
      throw "R18 $mode scan or fixture oracle failed; see $modeStdout and $modeStderr."
    }
    $fingerprints[$mode]=$match.Groups[1].Value
    Note "PASS R18 mode=$mode exact fixture-membership oracle; canonical_fingerprint=$($fingerprints[$mode])"
  }
  if($fingerprints['baseline'] -cne $fingerprints['directory']){
    throw 'R18 PARITY FAILURE: baseline and directory-mode canonical group-membership digests differ.'
  }
  $state.baseline_directory_exact_membership='PASS'
  $state.fixture_expected_membership='PASS'
  $state.summary='PASS_FULL_RESULT_PARITY'
  Note "R18_PASS FULL_RESULT_PARITY groups=20 members=200 extra_copies=180 canonical_digest=$($fingerprints['baseline'])"

}catch{
  $state.summary='FAILED_OR_NOT_VERIFIED'
  Note ('R18_ERROR '+$_.Exception.Message)
}finally{
  try{
    if($created -and $root -and (Test-Path -LiteralPath $root)){
      $disk=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
      if(-not $disk -or ([string]$disk.ProviderName).TrimEnd('\') -ine '\\192.168.45.21\data'){
        throw 'Cleanup refused: original W: mapping changed'
      }
      $full=[IO.Path]::GetFullPath($root).TrimEnd('\')
      if([IO.Path]::GetDirectoryName($full).TrimEnd('\') -ine 'W:' -or
        [IO.Path]::GetFileName($full) -cne ('Krokiet_R18_Test_'+$token.Substring(0,12))){
        throw 'Cleanup refused: unexpected fixture path'
      }
      $info=Get-Item -LiteralPath $root -Force
      if(($info.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
        throw 'Cleanup refused: fixture root is reparse point'
      }
      if(-not(Test-Path -LiteralPath (Join-Path $root '.krokiet-r18-owned') -PathType Leaf) -or
        (Get-Content -LiteralPath (Join-Path $root '.krokiet-r18-owned') -Raw) -cne $token){
        throw 'Cleanup refused: ownership marker missing or modified'
      }
      $children=@(Get-ChildItem -LiteralPath $root -Force -ErrorAction Stop)
      if($children.Count -gt 1001 -or
         @($children | Where-Object {
          ($_.Name -ne '.krokiet-r18-owned' -and $_.Name -notmatch '^fixture_\d{4}\.dat$') -or
          $_.PSIsContainer -or
          (($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
         }).Count -gt 0){
        throw 'Cleanup refused: unexpected fixture child or reparse point'
      }
      Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Stop
    }
    $state.cleanup='PASS'
  }catch{
    $state.cleanup='FAILED_MANUAL_REVIEW'
    $state.summary='FAILED_CLEANUP'
    Note ('R18_CLEANUP_ERROR '+$_.Exception.Message)
  }
  $state.ended=(Get-Date).ToString('o')
  $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $json -Encoding UTF8
  Note "R18 results saved $json"
  foreach($key in @('KROKIET_R18_FIXTURE_DIR','KROKIET_R18_ACK','KROKIET_R18_TOKEN',
   'KROKIET_PARITY_FINGERPRINT','KROKIET_BENCHMARK_MODE','KROKIET_BENCHMARK_RUN_ID',
   'KROKIET_V26Q_FAST_ROOT','KROKIET_V26U_LARGE_DIR_LIST','KROKIET_V26K_DIRECT_FALLBACK_ROOT',
   'KROKIET_V26L_DIRECTORY_ID_ROOT','KROKIET_V26W_SINGLE_CANDIDATE_DIRECT')){
    Remove-Item "Env:$key" -ErrorAction SilentlyContinue
  }
}
if($state.summary -ne 'PASS_FULL_RESULT_PARITY' -or $state.cleanup -ne 'PASS'){exit 1}

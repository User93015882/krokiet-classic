# R17: disposable child of W:\ mapped to \\192.168.45.21\data.
# No NAS share changes, no elevation, no production file access or deletions.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
$exe=Join-Path $here 'r17-czkawka-core-tests.exe'
$out=Join-Path $here 'R17-results'
New-Item -Path $out -ItemType Directory -Force | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$log=Join-Path $out "R17-$stamp.txt"
$json=Join-Path $out "R17-$stamp.json"
function Note([string]$msg){$msg|Tee-Object -FilePath $log -Append}
$state=[ordered]@{
 started=(Get-Date).ToString('o')
 mapping='NOT_VERIFIED'
 fixture='NOT_CREATED'
 delete_during_enumeration='NOT_RUN'
 mutate_during_enumeration='NOT_RUN'
 cleanup='NOT_NEEDED'
 summary='INCOMPLETE'
}
$root=$null
$created=$false
$token=$null
$gateBase=$null
try{
 if(-not(Test-Path -LiteralPath $exe -PathType Leaf)){throw 'R17 test binary missing; extract entire release ZIP.'}
 # Must verify the exact mapped share BEFORE any create or delete.
 $disk=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
 if(-not $disk -or $disk.DriveType -ne 4 -or
    ([string]$disk.ProviderName).TrimEnd('\') -ine '\\192.168.45.21\data'){
   throw "R17 refusing drive: W: is not verified as \\192.168.45.21\data. No files were changed."
 }
 if(-not(Test-Path -LiteralPath 'W:\' -PathType Container)){throw 'W:\ is unavailable'}
 $state.mapping='VERIFIED_192.168.45.21_DATA'
 $token=[guid]::NewGuid().ToString('N')
 $root=Join-Path 'W:\' ("Krokiet_R17_Test_"+$token.Substring(0,12))
 if(Test-Path -LiteralPath $root){throw 'Unexpected R17 test folder collision'}
 New-Item -Path $root -ItemType Directory -ErrorAction Stop | Out-Null
 $created=$true
 $marker=Join-Path $root '.krokiet-r17-owned'
 [IO.File]::WriteAllText($marker,$token)
 # Exactly 1,000 small files with a realistic mixture:
 # 20 distinct duplicate groups of 10 files each, plus 800 unique files.
 # Every file is 64 bytes to preserve the existing R17 size assertions.
 # 1,000 directory entries still exceed one 64 KiB native SMB query batch.
 for($i=0;$i -lt 1000;$i++){
   if($i -lt 200){
     $group=[math]::Floor($i / 10)
     $content=('DUPLICATE-GROUP-{0:d2}-SYN-TEST' -f [int]$group)
   }else{
     $content=('UNIQUE-FILE-{0:d4}-SYN-TEST' -f $i)
   }
   $payload=[Text.Encoding]::ASCII.GetBytes($content.PadRight(64,'_'))
   [IO.File]::WriteAllBytes((Join-Path $root ('fixture_{0:d4}.dat' -f $i)),$payload)
 }
 $state.fixture='CREATED_1000_FILES_20_DUPLICATE_GROUPS_800_UNIQUE'
 $gateBase=Join-Path ([IO.Path]::GetTempPath()) ("KrokietR17Gate_"+$token.Substring(0,12))
 New-Item -Path $gateBase -ItemType Directory -ErrorAction Stop | Out-Null
 Note "R17 created only $root in verified mapped Synology share and local gate $gateBase"
 $env:KROKIET_R17_FIXTURE_DIR=$root
 $env:KROKIET_R17_ACK='owned-disposable-w-drive-child-only'
 $env:KROKIET_R16_GATE_ACK='isolated-localhost-only'
 $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT='W:\'
 $env:KROKIET_V26L_DIRECTORY_ID_ROOT='W:\'
 $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1'
 function Run-Case([string]$mode){
   $gate=Join-Path $gateBase $mode
   New-Item -Path $gate -ItemType Directory -ErrorAction Stop | Out-Null
   $env:KROKIET_R16_GATE_DIR=$gate
   $env:KROKIET_R17_EXPECT=$mode
   $stdout=Join-Path $out "R17-$stamp-$mode-stdout.txt"
   $stderr=Join-Path $out "R17-$stamp-$mode-stderr.txt"
   $child=Start-Process -FilePath $exe -ArgumentList @('v26al_r17_mapped_synology_mid_enumeration','--nocapture') -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr -NoNewWindow
   try{
      $ready=Join-Path $gate 'ready'
      $watch=[Diagnostics.Stopwatch]::StartNew()
      while(-not(Test-Path -LiteralPath $ready -PathType Leaf)){
        if($child.HasExited){throw "Test exited before native enumeration pause ($mode)"}
        if($watch.Elapsed.TotalSeconds -gt 60){throw "R17 native SMB query gate timeout ($mode)"}
        Start-Sleep -Milliseconds 50
      }
      $signal=(Get-Content -LiteralPath $ready -Raw).Trim()
      if($signal -ne 'after_first_GetFileInformationByHandleEx'){throw "Unrecognised gate state: $signal"}
      Note "R17_NATIVE_ENUMERATION_PAUSED mode=$mode on mapped Synology share"
      if($mode -eq 'delete'){
        Remove-Item -LiteralPath (Join-Path $root 'fixture_0000.dat') -Force -ErrorAction Stop
        Note 'R17_DELETE applied to fixture_0000.dat inside owned test folder'
      }elseif($mode -eq 'mutate'){
        $changed=New-Object byte[] 64
        for($j=0;$j -lt $changed.Length;$j++){ $changed[$j]=[byte]97 }
        for($i=0;$i -lt 100;$i++){
          [IO.File]::WriteAllBytes((Join-Path $root ('fixture_{0:d4}.dat' -f $i)),$changed)
        }
        Note 'R17_MUTATE 100 disposable fixture files rewritten while native query paused'
      }else{throw 'Unexpected R17 test mode'}
      [IO.File]::WriteAllText((Join-Path $gate 'resume'),'fixture-fault-applied')
      if(-not $child.WaitForExit(60000)){throw "R17 scanner did not complete after resume ($mode)"}
      $child.WaitForExit()
      $child.Refresh()
      $text=[string](Get-Content -LiteralPath $stdout -Raw)
      $errors=[string](Get-Content -LiteralPath $stderr -Raw)
      Add-Content -LiteralPath $log -Value $text
      if($errors){Add-Content -LiteralPath $log -Value $errors}
      $tag=if($mode -eq 'delete'){'R17_PASS SYNOLOGY_MAPPED_DELETE_DURING_ENUM'}else{'R17_PASS SYNOLOGY_MAPPED_MUTATE_DURING_ENUM'}
      # Start-Process can return a Process object without a populated
      # ExitCode in Windows PowerShell 5.1 even after a WaitForExit call.
      # Treat explicit Rust test success as required evidence, and treat a
      # nonzero exit code as a failure whenever one is available.
      $exitCode=$null
      try { $exitCode=$child.ExitCode } catch { $exitCode=$null }
      $markerOk=$text.Contains($tag)
      $rustOk=($text -match 'test result: ok\. 1 passed; 0 failed;')
      $explicitFailure=($text -match 'test result: FAILED|test .* \.\.\. FAILED|panicked at')
      $exitOk=($null -eq $exitCode -or $exitCode -eq 0)
      $good=($child.HasExited -and $markerOk -and $rustOk -and -not $explicitFailure -and $exitOk)
      Note "R17_VERIFY mode=$mode completed=$($child.HasExited) exit=$(if($null -eq $exitCode){'UNAVAILABLE'}else{$exitCode}) marker=$markerOk rust_ok=$rustOk failure=$explicitFailure"
      if(-not $good){throw "R17 $mode test failed: inspect $stdout"}
      Note "PASS R17 $mode actual mapped SMB gated enumeration"
   }finally{
      if($child -and -not $child.HasExited){Stop-Process -Id $child.Id -Force -ErrorAction SilentlyContinue}
   }
 }
 foreach($mode in @('delete','mutate')){
   try{
      Run-Case $mode
      if($mode -eq 'delete'){$state.delete_during_enumeration='PASS'}
      if($mode -eq 'mutate'){$state.mutate_during_enumeration='PASS'}
   }catch{
      if($mode -eq 'delete'){$state.delete_during_enumeration='NOT_VERIFIED'}
      if($mode -eq 'mutate'){$state.mutate_during_enumeration='NOT_VERIFIED'}
      Note ("R17_CASE_ERROR $mode "+$_.Exception.Message)
   }
 }
 $state.summary=if($state.delete_during_enumeration -eq 'PASS' -and $state.mutate_during_enumeration -eq 'PASS'){'PASS_MAPPED_NAS_MUTATION_TESTS'}else{'PARTIAL_OR_FAILED'}
}catch{
 $state.summary='FAILED'
 Note ("R17_FATAL "+$_.Exception.Message)
}finally{
 try{
    if($created -and $root -and (Test-Path -LiteralPath $root)){
      # Verify share mapping again. Only remove our exact child with token marker.
      $disk=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
      if(-not $disk -or ([string]$disk.ProviderName).TrimEnd('\') -ine '\\192.168.45.21\data'){
        throw 'Cleanup refused: W: mapping no longer matches original Synology data share'
      }
      $actual=[IO.Path]::GetFullPath($root).TrimEnd('\')
      $parent=[IO.Path]::GetDirectoryName($actual).TrimEnd('\')
      if($parent -ine 'W:' -or -not([IO.Path]::GetFileName($actual) -eq ("Krokiet_R17_Test_"+$token.Substring(0,12)))){
        throw 'Cleanup refused: unexpected test folder location'
      }
      $meta=Get-Item -LiteralPath $root -Force
      if(($meta.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
        throw 'Cleanup refused: test directory is now a reparse point'
      }
      if(-not(Test-Path -LiteralPath (Join-Path $root '.krokiet-r17-owned') -PathType Leaf) -or
        (Get-Content -LiteralPath (Join-Path $root '.krokiet-r17-owned') -Raw) -ne $token){
        throw 'Cleanup refused: ownership token missing or modified'
      }
      $unexpected=@(Get-ChildItem -LiteralPath $root -Force | Where-Object {
        $_.Name -ne '.krokiet-r17-owned' -and $_.Name -notmatch '^fixture_\d{4}\.dat$'
      })
      if($unexpected.Count -gt 0){throw 'Cleanup refused: unexpected items in test directory'}
      $reparse=@(Get-ChildItem -LiteralPath $root -Force | Where-Object {
        ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $_.PSIsContainer
      })
      if($reparse.Count -gt 0){throw 'Cleanup refused: directory links/subfolders present'}
      Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Stop
    }
    if($gateBase -and (Test-Path -LiteralPath $gateBase)){
      if(-not([IO.Path]::GetFileName($gateBase) -eq ("KrokietR17Gate_"+$token.Substring(0,12)))){throw 'Unsafe local gate cleanup path'}
      Remove-Item -LiteralPath $gateBase -Recurse -Force -ErrorAction Stop
    }
    $state.cleanup='PASS'
 }catch{
    $state.cleanup='FAILED_MANUAL_REVIEW'
    $state.summary='FAILED_CLEANUP'
    Note ("R17_CLEANUP_ERROR "+$_.Exception.Message)
 }
 $state.ended=(Get-Date).ToString('o')
 $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $json -Encoding UTF8
 Note "R17 saved $json"
 foreach($key in @('KROKIET_R17_FIXTURE_DIR','KROKIET_R17_ACK','KROKIET_R17_EXPECT',
   'KROKIET_R16_GATE_ACK','KROKIET_R16_GATE_DIR','KROKIET_V26K_DIRECT_FALLBACK_ROOT',
   'KROKIET_V26L_DIRECTORY_ID_ROOT','KROKIET_V26W_SINGLE_CANDIDATE_DIRECT')){
   Remove-Item "Env:$key" -ErrorAction SilentlyContinue
 }
}
if($state.summary -ne 'PASS_MAPPED_NAS_MUTATION_TESTS' -or $state.cleanup -ne 'PASS'){exit 1}

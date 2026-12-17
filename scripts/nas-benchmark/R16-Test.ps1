# R16 test-only gated enumeration fault harness. Never touches W: or Synology.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
$exe=Join-Path $here 'r16-czkawka-core-tests.exe'
$reports=Join-Path $here 'R16-results'
New-Item -ItemType Directory -Path $reports -Force | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$log=Join-Path $reports "R16-$stamp.txt"
$json=Join-Path $reports "R16-$stamp.json"
function Note([string]$message) { $message | Tee-Object -FilePath $log -Append }
$state=[ordered]@{
 started=(Get-Date).ToString('o')
 mid_enumeration_share_loss='NOT_RUN'
 mid_enumeration_permission_denial='NOT_RUN'
 mid_enumeration_mutation_smoke='NOT_RUN'
 recovery='NOT_RUN'
 cleanup='NOT_NEEDED'
 summary='INCOMPLETE'
}
$elevated=$false
$process=$null
$share=$null
$root=$null
$createdDir=$false
$createdShare=$false
try {
 if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {throw 'R16 binary missing: extract the entire release ZIP.'}
 $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
 $principal=[Security.Principal.WindowsPrincipal]::new($identity)
 if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Note 'R16 requesting UAC approval to provision only isolated localhost test shares.'
    $args=@('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+$PSCommandPath+'"'))
    $child=Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $args -Wait -PassThru -ErrorAction Stop
    if ($child.ExitCode -ne 0) {throw "Elevated test runner exited with code $($child.ExitCode)"}
    $state.summary='ELEVATION_DELEGATED'
    $state.cleanup='DELEGATED'
 } else {
    $elevated=$true
    foreach($cmd in @('New-SmbShare','Remove-SmbShare','Block-SmbShareAccess','Unblock-SmbShareAccess','Get-SmbShare')){
      if(-not(Get-Command $cmd -ErrorAction SilentlyContinue)){throw "Windows SMB share management unavailable: $cmd"}
    }
    $nonce=([guid]::NewGuid().ToString('N')).Substring(0,12)
    $share="KrokietR16_$nonce"
    $root=Join-Path ([IO.Path]::GetTempPath()) $share
    if(Test-Path -LiteralPath $root){throw 'Unsafe test directory collision'}
    if(Get-SmbShare -Name $share -ErrorAction SilentlyContinue){throw 'Unsafe share name collision'}
    New-Item -Path $root -ItemType Directory -Force | Out-Null
    $createdDir=$true
    # Large enough to force at least two native FileIdBothDirectoryInfo batches.
    $payload=[byte[]]::new(64)
    for($i=0;$i -lt 1500;$i++){
      [IO.File]::WriteAllBytes((Join-Path $root ('fixture_{0:d4}.dat' -f $i)),$payload)
    }
    $unc="\\localhost\$share"
    New-SmbShare -Name $share -Path $root -FullAccess $identity.Name -Description 'Disposable Krokiet R16 gated enumeration test' -ErrorAction Stop | Out-Null
    $createdShare=$true
    if(-not(Test-Path -LiteralPath (Join-Path $unc 'fixture_0000.dat') -PathType Leaf)){
      throw 'Cannot reach isolated localhost share; Windows SMB policy may prevent this test.'
    }
    Note "Created disposable localhost share $share under Windows TEMP."
    $env:KROKIET_R16_UNC_ROOT=$unc
    $env:KROKIET_R16_GATE_ACK='isolated-localhost-only'
    $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT=$unc
    $env:KROKIET_V26L_DIRECTORY_ID_ROOT=$unc
    $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1'
    function Run-Gated([string]$mode){
      $gate=Join-Path $root ("gate_$mode")
      New-Item -Path $gate -ItemType Directory -Force | Out-Null
      # Gate files are LOCAL paths under disposable directory, never UNC.
      $env:KROKIET_R16_GATE_DIR=$gate
      $env:KROKIET_R16_EXPECT=$mode
      $std=Join-Path $reports "R16-$stamp-$mode-stdout.txt"
      $err=Join-Path $reports "R16-$stamp-$mode-stderr.txt"
      $process=Start-Process -FilePath $exe -ArgumentList @('v26al_r16_mid_enumeration_fault','--nocapture') -PassThru -RedirectStandardOutput $std -RedirectStandardError $err -NoNewWindow
      try {
        $ready=Join-Path $gate 'ready'
        $stopwatch=[diagnostics.stopwatch]::StartNew()
        while(-not(Test-Path -LiteralPath $ready)){
          if($process.HasExited){throw "Test process exited before hitting kernel batch gate: $mode"}
          if($stopwatch.Elapsed.TotalSeconds -gt 30){throw "Native directory query did not reach gate within 30 seconds: $mode"}
          Start-Sleep -Milliseconds 50
        }
        $marker=Get-Content -LiteralPath $ready -Raw
        if($marker -ne 'after_first_GetFileInformationByHandleEx'){
          throw 'Unexpected native directory-query gate marker'
        }
        Note "R16_NATIVE_QUERY_PAUSED mode=$mode after first successful kernel batch."
        if($mode -eq 'offline'){
          Remove-SmbShare -Name $share -Force -ErrorAction Stop
          $script:createdShare=$false
          $inaccessible=$false
          try{$null=[IO.File]::ReadAllBytes((Join-Path $unc 'fixture_0000.dat'))}catch{$inaccessible=$true}
          if(-not $inaccessible){throw 'Share remains accessible after removal; fault not reproducible'}
          Note 'R16_OFFLINE_APPLIED isolated test share removed while enumeration paused.'
        } elseif($mode -eq 'denied'){
          Block-SmbShareAccess -Name $share -AccountName $identity.Name -Force -ErrorAction Stop | Out-Null
          $denial=$null
          try{$null=[IO.File]::ReadAllBytes((Join-Path $unc 'fixture_0000.dat'))}catch{$denial=$_.Exception}
          if($null -eq $denial){throw 'Permission denial not enforced; cannot claim success'}
          # PowerShell wraps .NET file exceptions as MethodInvocationException.
          # Inspect the underlying IOException/UnauthorizedAccessException, not the wrapper.
          $inner=$denial
          while($inner.InnerException){$inner=$inner.InnerException}
          $accessDenied=($inner -is [System.UnauthorizedAccessException] -or
                        $inner.HResult -eq -2147024891 -or
                        (($inner.HResult -band 65535) -eq 5))
          if(-not $accessDenied){
            throw "SMB access failed with $($inner.GetType().FullName) HResult=$($inner.HResult), not verified access denied"
          }
          Note "R16_DENIAL_APPLIED error=$($inner.GetType().Name) hresult=$($inner.HResult) while enumeration paused."
        } elseif($mode -eq 'mutate'){
          for($i=0;$i -lt 100;$i++){
            [IO.File]::WriteAllBytes((Join-Path $root ('fixture_{0:d4}.dat' -f $i)),[byte[]](1..64))
          }
          Note 'R16_MUTATION_APPLIED 100 disposable files modified while enumeration paused.'
        }else{throw 'Unsupported test case'}
        [IO.File]::WriteAllText((Join-Path $gate 'resume'),'fault-applied')
        if(-not $process.WaitForExit(30000)){throw "Test did not return after fault: $mode"}
        $process.WaitForExit()
        $process.Refresh()
        $output=[string](Get-Content -LiteralPath $std -Raw)
        $errors=[string](Get-Content -LiteralPath $err -Raw)
        Add-Content -LiteralPath $log -Value $output
        if($errors){Add-Content -LiteralPath $log -Value $errors}
        $expected=if($mode -eq 'mutate'){'R16_PASS MID_ENUMERATION_CHURN_SMOKE'}else{'R16_PASS MID_ENUMERATION_FAILSAFE'}
        $exitCode=$process.ExitCode
        $markerOk=$output.Contains($expected)
        $rustOk=$output.Contains('test result: ok.')
        Note "R16_VALIDATION mode=$mode exit=$exitCode marker=$markerOk rust_success=$rustOk"
        if($exitCode -ne 0 -or -not $markerOk -or -not $rustOk){
          throw "R16 core verification failed ($mode): exit=$exitCode marker=$markerOk rust_success=$rustOk; see $std"
        }
        Note "PASS: R16 $mode with native directory query gate"
      }finally{
        if($process -and -not $process.HasExited){
           Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        }
        if($mode -eq 'denied'){
          Unblock-SmbShareAccess -Name $share -AccountName $identity.Name -Force -ErrorAction SilentlyContinue | Out-Null
        }
        if($mode -eq 'offline' -and -not $script:createdShare){
          New-SmbShare -Name $share -Path $root -FullAccess $identity.Name -Description 'Disposable R16 recovery test share' -ErrorAction Stop | Out-Null
          $script:createdShare=$true
        }
      }
    }
    # First test real outage during the native enumerator, then ACL denial.
    foreach($mode in @('offline','denied','mutate')){
      try {
        Run-Gated $mode
        if($mode -eq 'offline'){$state.mid_enumeration_share_loss='PASS'}
        if($mode -eq 'denied'){$state.mid_enumeration_permission_denial='PASS'}
        if($mode -eq 'mutate'){$state.mid_enumeration_mutation_smoke='PASS'}
      }catch{
        Note ("R16_CASE_ERROR mode=$mode " + $_.Exception.Message)
        if($mode -eq 'offline'){$state.mid_enumeration_share_loss='NOT_VERIFIED'}
        if($mode -eq 'denied'){$state.mid_enumeration_permission_denial='NOT_VERIFIED'}
        if($mode -eq 'mutate'){$state.mid_enumeration_mutation_smoke='NOT_VERIFIED'}
      }
    }
    if(Test-Path -LiteralPath (Join-Path $unc 'fixture_0000.dat') -PathType Leaf){
      $state.recovery='PASS'
    }else{
      $state.recovery='FAILED'
    }
    $statuses=@($state.mid_enumeration_share_loss,$state.mid_enumeration_permission_denial,$state.mid_enumeration_mutation_smoke)
    $passed=@($statuses | Where-Object {$_ -eq 'PASS'})
    $state.summary=if($passed.Count -eq 3 -and $state.recovery -eq 'PASS'){'PASS_ALL_VERIFIED'}else{'PARTIAL_OR_FAULT_NOT_REPRODUCED'}
 }
}catch{
 $state.summary='FAILED'
 Note ("R16_FATAL " + $_.Exception.Message)
}finally{
 # Remove ONLY the uniquely named share if its backing path is exactly ours.
 if($elevated){
   try{
     if($share){
       $existing=Get-SmbShare -Name $share -ErrorAction SilentlyContinue
       if($existing){
         if($existing.Path -ne $root){throw 'Refusing cleanup: test share path changed'}
         Remove-SmbShare -Name $share -Force -ErrorAction Stop
       }
     }
     if($createdDir -and $root -and (Test-Path -LiteralPath $root)){
       $tempParent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
       $actual=[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($root)).TrimEnd('\')
       if($actual -ne $tempParent -or [IO.Path]::GetFileName($root) -notlike 'KrokietR16_*'){
         throw 'Refusing cleanup of unexpected path'
       }
       Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Stop
     }
     $state.cleanup='PASS'
   }catch{
     $state.cleanup='FAILED_MANUAL_REVIEW'
     $state.summary='FAILED_CLEANUP'
     Note ("R16_CLEANUP_ERROR " + $_.Exception.Message)
   }
 }else{
   $state.cleanup='DELEGATED'
 }
 $state.ended=(Get-Date).ToString('o')
 $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $json -Encoding UTF8
 Note "R16 results: $json"
 foreach($key in @('KROKIET_R16_GATE_DIR','KROKIET_R16_EXPECT','KROKIET_R16_UNC_ROOT','KROKIET_R16_GATE_ACK',
 'KROKIET_V26K_DIRECT_FALLBACK_ROOT','KROKIET_V26L_DIRECTORY_ID_ROOT','KROKIET_V26W_SINGLE_CANDIDATE_DIRECT')){
   Remove-Item "Env:$key" -ErrorAction SilentlyContinue
 }
}
if($state.summary -eq 'FAILED' -or $state.summary -eq 'FAILED_CLEANUP'){exit 1}

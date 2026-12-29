# R34: exact accounting of fresh API work; attribute identities are advisory only.
function Get-R34Buffer([string]$profile){
    switch($profile){
        'baseline'{return 65536}
        'b128'{return 131072}
        'b256'{return 262144}
        'attrs'{return 65536}
        default{throw 'Invalid R34 profile.'}
    }
}
function Read-R34Query([string]$engine,[string]$profile,[string]$scope){
    $plans=[regex]::Matches($engine,'NAS_DIAG_R34 plan profile=(baseline|b128|b256|attrs|invalid) scope=(verified|scope|invalid|conflict) buffer_bytes=(\d+) workers=(\d+) \(fresh_stage; no_paths\)')
    $dn=@('dirs','errors','retries','open_calls','info_calls','batch_calls','batches','end_calls','entries','multi_batch','max_batches','open_ns','info_ns','batch_ns','max_batch_ns','dir_ns','dir_max_ns','retry_open_calls','retry_info_calls','retry_batch_calls','retry_batches','retry_end_calls','retry_entries','retry_open_ns','retry_info_ns','retry_batch_ns')
    $sn=@('files','unknown','legacy_ns','legacy_max_ns','attr_calls','attr_ns','attr_max_ns','attr_matches','attr_mismatches','attr_unknown','attr_first')
    $directoryPattern='NAS_DIAG_R34 directory '+(($dn | ForEach-Object {$_+'=(\d+)'}) -join ' ')+' \(fresh_stage; no_paths\)'
    $singletonPattern='NAS_DIAG_R34 singleton '+(($sn | ForEach-Object {$_+'=(\d+)'}) -join ' ')+' \(shadow_only; no_paths\)'
    $ds=[regex]::Matches($engine,$directoryPattern);$ss=[regex]::Matches($engine,$singletonPattern)
    Require ([regex]::Matches($engine,'NAS_DIAG_R34 ').Count -eq $plans.Count+$ds.Count+$ss.Count) 'Malformed R34 evidence.'
    if($scope -eq 'absent'){
        Require ($plans.Count -eq 0 -and $ds.Count -eq 0 -and $ss.Count -eq 0) 'R34 ran without opt-in.'
        return [pscustomobject]@{scope='absent';profile='default';active=$false}
    }
    Require ($plans.Count -eq 1 -and $plans[0].Groups[1].Value -ceq $profile -and $plans[0].Groups[2].Value -ceq $scope) 'R34 profile or scope differs.'
    if($scope -ne 'verified'){
        Require ($ds.Count -eq 0 -and $ss.Count -eq 0 -and $plans[0].Groups[3].Value -eq '0') 'R34 performed work outside verified scope.'
        return [pscustomobject]@{scope=$scope;profile=$profile;active=$false}
    }
    Require ($ds.Count -eq 1 -and $ss.Count -eq 1 -and [long]$plans[0].Groups[3].Value -eq (Get-R34Buffer $profile) -and $plans[0].Groups[4].Value -eq '2') 'R34 buffer, worker or evidence mismatch.'
    $d=[ordered]@{};$s=[ordered]@{}
    for($i=0;$i -lt $dn.Count;$i++){$d[$dn[$i]]=[long]$ds[0].Groups[$i+1].Value}
    for($i=0;$i -lt $sn.Count;$i++){$s[$sn[$i]]=[long]$ss[0].Groups[$i+1].Value}
    Require ($d.open_calls -eq $d.dirs -and $d.info_calls -le $d.open_calls -and $d.end_calls -le $d.dirs -and $d.batch_calls -ge $d.batches+$d.end_calls -and $d.multi_batch -le $d.dirs -and $d.max_batches -le $d.batches -and $d.max_batch_ns -le $d.batch_ns -and $d.dir_max_ns -le $d.dir_ns) 'R34 impossible directory-call accounting.'
    Require ($d.errors -le $d.dirs -and $d.retries -le $d.dirs -and $d.retry_open_calls -eq $d.retries -and $d.retry_info_calls -le $d.retry_open_calls -and $d.retry_end_calls -le $d.retries -and $d.retry_batch_calls -ge $d.retry_batches+$d.retry_end_calls) 'R34 retry accounting differs.'
    Require ($d.dir_ns -ge $d.open_ns+$d.info_ns+$d.batch_ns+$d.retry_open_ns+$d.retry_info_ns+$d.retry_batch_ns) 'R34 API time exceeds measured directory time.'
    if($profile -in @('baseline','attrs')){Require ($d.retries -eq 0) '64 KiB control unexpectedly retried.'}
    if($d.errors -eq 0 -and $d.retries -eq 0){
        Require ($d.info_calls -eq $d.dirs -and $d.end_calls -eq $d.dirs -and $d.batches -ge $d.dirs -and $d.batch_calls -eq $d.batches+$d.end_calls) 'R34 clean enumeration did not finish every directory.'
    }
    if($d.errors -eq 0 -and $d.retries -gt 0){Require ($d.retry_end_calls -eq $d.retries) 'R34 fresh retry did not complete.'}
    Require ($s.unknown -le $s.files -and $s.legacy_max_ns -le $s.legacy_ns -and $s.attr_max_ns -le $s.attr_ns) 'R34 impossible singleton accounting.'
    if($profile -eq 'attrs'){
        Require ($s.attr_calls -eq $s.files -and $s.attr_matches+$s.attr_mismatches+$s.attr_unknown -eq $s.attr_calls -and $s.attr_unknown -le $s.unknown -and $s.attr_first -eq [long][Math]::Floor($s.files/2.0)) 'R34 attribute shadow lacks complete comparison.'
    }else{
        foreach($k in @($sn | Where-Object {$_ -like 'attr_*'})){Require ($s[$k] -eq 0) 'R34 unexpected attribute shadow work.'}
    }
    return [pscustomobject]@{scope=$scope;profile=$profile;active=$true;buffer_bytes=[long]$plans[0].Groups[3].Value;directory=[pscustomobject]$d;singleton=[pscustomobject]$s;attributes_used_for_results=$false}
}
function Assert-R34Accounting($r,[long]$queries,[long]$errors,[long]$singletons,[long]$unusable){
    Require ($r.active -and $r.directory.dirs -eq $queries -and $r.directory.errors -eq $errors -and $r.singleton.files -eq $singletons -and $r.singleton.unknown -le $unusable) 'R34 disagrees with established identity accounting.'
}
function Read-R34Owned([string]$stdout){
    $p=[regex]::Matches($stdout,'(?m)R34_OWNED_SMB_PARITY entries=421 baseline_batches=(\d+) b128_batches=(\d+) b128_retries=(\d+) b256_batches=(\d+) b256_retries=(\d+) attr_matches=3 attr_unknown=1\r?$')
    Require ($p.Count -eq 1 -and [regex]::Matches($stdout,'(?m)^R34_OWNED_SMB_CLEANUP_PASS\r?$').Count -eq 1) 'R34 owned SMB complete identity-map parity or cleanup missing.'
    Require ($stdout -match 'test result: ok\. 1 passed; 0 failed;') 'R34 owned SMB test was not executed.'
    $b=[long]$p[0].Groups[1].Value;$a128=[long]$p[0].Groups[2].Value;$r128=[long]$p[0].Groups[3].Value
    $a256=[long]$p[0].Groups[4].Value;$r256=[long]$p[0].Groups[5].Value
    Require ($b -gt 1 -and $r128 -le 1 -and $r256 -le 1 -and ($r128 -eq 1 -or $a128 -gt 0) -and ($r256 -eq 1 -or $a256 -gt 0)) 'R34 owned SMB did not exercise real multi-packet queries.'
    return [pscustomobject]@{entries=421;baseline_batches=$b;b128_batches=$a128;b128_retries=$r128;b256_batches=$a256;b256_retries=$r256;attr_matches=3;attr_unknown=1;parity=$true;cleanup='PASS'}
}
function Compare-R34Blocks($pairs){
    Require ($pairs.Count -eq 8) 'R34 requires eight matched blocks.'
    $g=@($pairs | ForEach-Object {$_.gain_pct} | Sort-Object)
    $h=@($pairs | ForEach-Object {$_.hardlink_gain_pct} | Sort-Object)
    $q=@($pairs | ForEach-Object {$_.batch_gain_pct} | Sort-Object)
    $wins=@($g | Where-Object {$_ -gt 0}).Count
    $median=($g[3]+$g[4])/2.0;$stage=($h[3]+$h[4])/2.0;$batch=($q[3]+$q[4])/2.0
    $retrySum=($pairs | Measure-Object -Property retries -Sum).Sum
    return [ordered]@{wins=$wins;paired_median_gain_pct=[Math]::Round($median,2);paired_median_hardlink_gain_pct=[Math]::Round($stage,2);paired_median_batch_gain_pct=[Math]::Round($batch,2);retries=$retrySum;meets_review_gate=($wins -ge 7 -and $median -ge 5 -and $stage -gt 0 -and $batch -gt 0 -and $retrySum -eq 0)}
}
function Get-R34SyntheticEvidence {
    return "NAS_DIAG_R34 plan profile=baseline scope=verified buffer_bytes=65536 workers=2 (fresh_stage; no_paths)`nNAS_DIAG_R34 directory dirs=2 errors=0 retries=0 open_calls=2 info_calls=2 batch_calls=5 batches=3 end_calls=2 entries=4 multi_batch=1 max_batches=2 open_ns=20 info_ns=20 batch_ns=50 max_batch_ns=15 dir_ns=100 dir_max_ns=60 retry_open_calls=0 retry_info_calls=0 retry_batch_calls=0 retry_batches=0 retry_end_calls=0 retry_entries=0 retry_open_ns=0 retry_info_ns=0 retry_batch_ns=0 (fresh_stage; no_paths)`nNAS_DIAG_R34 singleton files=0 unknown=0 legacy_ns=0 legacy_max_ns=0 attr_calls=0 attr_ns=0 attr_max_ns=0 attr_matches=0 attr_mismatches=0 attr_unknown=0 attr_first=0 (shadow_only; no_paths)"
}
function R34-QuerySelfTest{
    $e=Get-R34SyntheticEvidence
    $r=Read-R34Query $e 'baseline' 'verified'
    Assert-R34Accounting $r 2 0 0 0
    $bad=@($e.Replace('batch_calls=5','batch_calls=4'),$e.Replace('end_calls=2','end_calls=1'),$e.Replace('buffer_bytes=65536','buffer_bytes=131072'),$e.Replace('dir_ns=100','dir_ns=80'),$e.Replace('attr_calls=0','attr_calls=1'),($e+"`n"+$e),$e.Replace('files=0','files=2').Replace('attr_matches=0','attr_matches=2'))
    foreach($v in $bad){
        $failed=$false;try{[void](Read-R34Query $v 'baseline' 'verified')}catch{$failed=$true}
        Require $failed 'R34 accepted invalid evidence.'
    }
    $failed=$false;try{Assert-R34Accounting $r 3 0 0 0}catch{$failed=$true};Require $failed 'R34 accepted wrong independent query count.'
    foreach($scope in @('scope','conflict')){[void](Read-R34Query "NAS_DIAG_R34 plan profile=b128 scope=$scope buffer_bytes=0 workers=2 (fresh_stage; no_paths)" 'b128' $scope)}
    [void](Read-R34Query 'NAS_DIAG_R34 plan profile=invalid scope=invalid buffer_bytes=0 workers=2 (fresh_stage; no_paths)' 'invalid' 'invalid')
    [void](Read-R34Query '' 'default' 'absent')
    $attrs=$e.Replace('profile=baseline','profile=attrs').Replace('files=0 unknown=0 legacy_ns=0 legacy_max_ns=0 attr_calls=0 attr_ns=0 attr_max_ns=0 attr_matches=0 attr_mismatches=0 attr_unknown=0 attr_first=0','files=4 unknown=1 legacy_ns=200 legacy_max_ns=60 attr_calls=4 attr_ns=100 attr_max_ns=30 attr_matches=2 attr_mismatches=1 attr_unknown=1 attr_first=2')
    $r=Read-R34Query $attrs 'attrs' 'verified'
    Require ($r.singleton.attr_mismatches -eq 1 -and -not $r.attributes_used_for_results) 'R34 mismatch was not retained as advisory evidence.'
    $owned="test r34_owned_smb_query_parity ... R34_OWNED_SMB_PARITY entries=421 baseline_batches=3 b128_batches=2 b128_retries=0 b256_batches=0 b256_retries=1 attr_matches=3 attr_unknown=1`nR34_OWNED_SMB_CLEANUP_PASS`nok`ntest result: ok. 1 passed; 0 failed;"
    Require ((Read-R34Owned $owned).parity) 'R34 owned proof parser failed.'
    $pairs=@(1..8 | ForEach-Object {[pscustomobject]@{gain_pct=10.0;hardlink_gain_pct=20.0;batch_gain_pct=10.0;retries=0}})
    Require ((Compare-R34Blocks $pairs).meets_review_gate) 'R34 rejected eight clear wins.'
    $pairs[0].retries=1;Require (-not (Compare-R34Blocks $pairs).meets_review_gate) 'R34 recommended buffer with fallback.'
    Write-Host 'R34 query profile and review gate self-tests passed.'
}

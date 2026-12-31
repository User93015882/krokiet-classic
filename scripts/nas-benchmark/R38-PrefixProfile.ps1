# R38 independent read-only prefix query; results always from full listing.
function Read-R38Prefix([string]$engine,[string]$profile,[long]$dirs,[long]$candidates,[long]$singletons){
    $markers=[regex]::Matches($engine,'NAS_DIAG_R38 ')
    if($profile -eq 'default'){
        Require ($markers.Count -eq 0) 'R38 ran without opt-in.'
        return [pscustomobject]@{active=$false;profile='default'}
    }
    $plan=OneMatch $engine "NAS_DIAG_R38 plan profile=$profile scope=verified dirs=(\d+) targets=(\d+) workers=2 prefix_authority=false \(no_paths\)" 'R38 scoped plan'
    $e=OneMatch $engine 'NAS_DIAG_R38 evidence dirs=(\d+) targets=(\d+) full_errors=(\d+) prefix_errors=(\d+) matches=(\d+) mismatches=(\d+) prefix_first=(\d+) unplanned=(\d+) prefix_authority=false \(no_paths\)' 'R38 independent evidence'
    Require ($markers.Count -eq 4) 'Duplicate or malformed R38 evidence.'
    $r=[ordered]@{active=$true;profile=$profile;prefix_authority=$false}
    $keys=@('dirs','targets','full_errors','prefix_errors','matches','mismatches','prefix_first','unplanned')
    for($i=0;$i -lt $keys.Count;$i++){$r[$keys[$i]]=[long]$e.Groups[$i+1].Value}
    Require ($r.dirs -eq $dirs -and $dirs -gt 0 -and $r.targets -eq $candidates-$singletons -and $r.targets -ge 2*$dirs -and [long]$plan.Groups[1].Value -eq $dirs -and [long]$plan.Groups[2].Value -eq $r.targets -and $r.unplanned -eq 0 -and $r.full_errors -eq 0) 'R38 authoritative identity coverage differs.'
    foreach($kind in @('full','prefix')){
        $m=OneMatch $engine "NAS_DIAG_R38 timing kind=$kind calls=(\d+) batches=(\d+) end=(\d+) entries=(\d+) open_ns=(\d+) info_ns=(\d+) batch_ns=(\d+) elapsed_ns=(\d+) max_ns=(\d+) slow100=(\d+) slow500=(\d+) \(no_paths\)" "R38 $kind timing"
        $v=[ordered]@{}
        $ks=@('calls','batches','end','entries','open_ns','info_ns','batch_ns','elapsed_ns','max_ns','slow100','slow500')
        for($i=0;$i -lt $ks.Count;$i++){$v[$ks[$i]]=[long]$m.Groups[$i+1].Value}
        Require ($v.calls -ge $v.batches+$v.end -and $v.elapsed_ns -ge $v.max_ns -and $v.slow100 -le $dirs -and $v.slow500 -le $v.slow100 -and $v.elapsed_ns -ge $v.open_ns+$v.info_ns+$v.batch_ns) "R38 impossible timing for $kind."
        $r[$kind]=[pscustomobject]$v
    }
    Require ($r.full.calls -eq $r.full.batches+$r.full.end -and $r.full.end -eq $dirs -and $r.full.batches -ge $dirs -and $r.full.entries -ge $r.targets -and $r.full.elapsed_ns -gt 0) 'R38 full enumeration incomplete.'
    if($profile -eq 'baseline'){
        Require ($r.prefix_errors+$r.matches+$r.mismatches+$r.prefix_first -eq 0) 'R38 baseline performed shadow work.'
        foreach($k in $ks){Require ($r.prefix.$k -eq 0) 'R38 baseline prefix counters not zero.'}
    }else{
        Require ($r.matches+$r.mismatches -eq $dirs -and $r.prefix_errors -le $r.mismatches -and $r.prefix_first -eq [long][Math]::Floor($dirs/2.0) -and $r.prefix.end -le $r.prefix_errors -and $r.prefix.calls-$r.prefix.batches-$r.prefix.end -le $r.prefix_errors -and $r.prefix.batches -ge $r.matches) 'R38 prefix comparison coverage differs.'
    }
    return [pscustomobject]$r
}
function Read-R38Owned([string]$stdout){
    $m=OneMatch $stdout 'R38_OWNED_PREFIX_PARITY targets=3 full_calls=(\d+) prefix_calls=(\d+) missing_refused=true replacement_match=true authority=false' 'R38 owned prefix fixture'
    Require ([long]$m.Groups[1].Value -gt 1 -and [long]$m.Groups[2].Value -gt 0 -and $stdout -match 'R34_OWNED_SMB_CLEANUP_PASS' -and $stdout -match 'test result: ok\. 1 passed; 0 failed;') 'R38 owned fixture incomplete.'
    return [pscustomobject]@{parity=$true;missing_refused=$true;replacement_match=$true;prefix_authority=$false;full_calls=[long]$m.Groups[1].Value;prefix_calls=[long]$m.Groups[2].Value;cleanup='PASS'}
}
function Compare-R38Priority($rows,$owned){
    Require ($rows.Count -eq 16) 'R38 requires eight matched pairs.'
    $pairs=@();$sum=[ordered]@{dirs=0L;targets=0L;matches=0L;mismatches=0L;prefix_errors=0L;full_calls=0L;prefix_calls=0L;full_ns=0L;prefix_ns=0L;full_open_ns=0L;full_info_ns=0L;full_batch_ns=0L;full_slow100=0L;full_slow500=0L;prefix_slow100=0L;prefix_slow500=0L}
    for($b=0;$b -lt 8;$b++){
        $pair=@($rows[($b*2)..($b*2+1)])
        $base=@($pair | Where-Object {$_.mode -eq 'r38-baseline-idle'})
        $audit=@($pair | Where-Object {$_.mode -eq 'r38-audit-idle'})
        Require ($base.Count -eq 1 -and $audit.Count -eq 1) 'R38 pair shape differs.'
        $a=$base[0];$u=$audit[0];$x=$u.prefix_profile
        Require ($a.prefix_profile.dirs -eq $x.dirs -and $a.prefix_profile.targets -eq $x.targets -and $x.full.calls -gt 0 -and $x.full.elapsed_ns -gt 0 -and $a.total_ms -gt 0) 'R38 paired coverage differs.'
        foreach($k in @('dirs','targets','matches','mismatches','prefix_errors')){$sum[$k]+=$x.$k}
        $sum.full_calls+=$x.full.calls;$sum.prefix_calls+=$x.prefix.calls
        $sum.full_ns+=$x.full.elapsed_ns;$sum.prefix_ns+=$x.prefix.elapsed_ns
        $sum.full_open_ns+=$x.full.open_ns;$sum.full_info_ns+=$x.full.info_ns;$sum.full_batch_ns+=$x.full.batch_ns
        $sum.full_slow100+=$x.full.slow100;$sum.full_slow500+=$x.full.slow500;$sum.prefix_slow100+=$x.prefix.slow100;$sum.prefix_slow500+=$x.prefix.slow500
        $pairs+=[pscustomobject]@{block=$b+1;baseline_ms=$a.total_ms;audit_ms=$u.total_ms;API_gain_pct=100.0*(1.0-$x.prefix.elapsed_ns/[double]$x.full.elapsed_ns);query_gain_pct=100.0*(1.0-$x.prefix.calls/[double]$x.full.calls);audit_overhead_pct=100.0*($u.total_ms/[double]$a.total_ms-1);matches=$x.matches;mismatches=$x.mismatches;prefix_errors=$x.prefix_errors}
    }
    $g=@($pairs | ForEach-Object {$_.API_gain_pct} | Sort-Object);$q=@($pairs | ForEach-Object {$_.query_gain_pct} | Sort-Object)
    $wins=@($g | Where-Object {$_ -gt 0}).Count
    $median=($g[3]+$g[4])/2.0;$queryMedian=($q[3]+$q[4])/2.0
    $safe=$null -ne $owned -and $owned.parity -and $owned.missing_refused -and $owned.replacement_match -and $owned.cleanup -eq 'PASS'
    $gate=$safe -and $sum.matches -eq $sum.dirs -and $sum.mismatches+$sum.prefix_errors -eq 0 -and $wins -ge 7 -and $median -ge 10 -and $queryMedian -ge 15
    return [pscustomobject]@{matched_blocks=$pairs;totals=[pscustomobject]$sum;api_wins=$wins;median_api_gain_pct=[Math]::Round($median,2);median_query_gain_pct=[Math]::Round($queryMedian,2);actual_full_query_gain_pct=[Math]::Round(100.0*(1.0-$sum.prefix_calls/[double]$sum.full_calls),2);owned_fixture_verified=$safe;meets_review_gate=$gate;recommendation=$(if($gate){'REVIEW_PREFIX_ONLY_FURTHER_SAFETY_TESTS'}else{'KEEP_COMPLETE_DIRECTORY_ENUMERATION'});prefix_authority=$false;automatic_rollout=$false}
}
function Get-R38SyntheticEvidence([string]$profile){
    $audit=$profile -eq 'audit'
    $full='NAS_DIAG_R38 timing kind=full calls=4 batches=2 end=2 entries=5 open_ns=10 info_ns=10 batch_ns=40 elapsed_ns=70 max_ns=40 slow100=0 slow500=0 (no_paths)'
    $prefix=if($audit){'NAS_DIAG_R38 timing kind=prefix calls=2 batches=2 end=0 entries=4 open_ns=10 info_ns=10 batch_ns=10 elapsed_ns=35 max_ns=20 slow100=0 slow500=0 (no_paths)'}else{'NAS_DIAG_R38 timing kind=prefix calls=0 batches=0 end=0 entries=0 open_ns=0 info_ns=0 batch_ns=0 elapsed_ns=0 max_ns=0 slow100=0 slow500=0 (no_paths)'}
    return "NAS_DIAG_R38 plan profile=$profile scope=verified dirs=2 targets=4 workers=2 prefix_authority=false (no_paths)`nNAS_DIAG_R38 evidence dirs=2 targets=4 full_errors=0 prefix_errors=0 matches=$(if($audit){2}else{0}) mismatches=0 prefix_first=$(if($audit){1}else{0}) unplanned=0 prefix_authority=false (no_paths)`n$full`n$prefix"
}
function R38-PrefixSelfTest{
    $base=Read-R38Prefix (Get-R38SyntheticEvidence 'baseline') 'baseline' 2 4 0
    $e=Get-R38SyntheticEvidence 'audit';$audit=Read-R38Prefix $e 'audit' 2 4 0
    foreach($bad in @($e.Replace('prefix_authority=false','prefix_authority=true'),$e.Replace('targets=4','targets=3'),$e.Replace('matches=2','matches=1'),$e.Replace('prefix_first=1','prefix_first=0'),($e+"`n"+$e))){
        $reject=$false;try{[void](Read-R38Prefix $bad 'audit' 2 4 0)}catch{$reject=$true}
        Require $reject 'R38 corrupt audit evidence accepted.'
    }
    $owned=Read-R38Owned "R38_OWNED_PREFIX_PARITY targets=3 full_calls=4 prefix_calls=2 missing_refused=true replacement_match=true authority=false`nR34_OWNED_SMB_CLEANUP_PASS`ntest result: ok. 1 passed; 0 failed;"
    $rows=@()
    for($i=0;$i -lt 8;$i++){$rows+=@([pscustomobject]@{mode='r38-baseline-idle';total_ms=100;prefix_profile=$base},[pscustomobject]@{mode='r38-audit-idle';total_ms=120;prefix_profile=$audit})}
    $r=Compare-R38Priority $rows $owned
    Require ($r.meets_review_gate -and -not $r.prefix_authority -and $r.median_api_gain_pct -eq 50 -and $r.median_query_gain_pct -eq 50) 'R38 positive review gate failed.'
    $audit.mismatches=1
    Require (-not (Compare-R38Priority $rows $owned).meets_review_gate) 'R38 mismatches approved.'
    Write-Host 'R38 PREFIX AUDIT SELFTEST PASS'
}

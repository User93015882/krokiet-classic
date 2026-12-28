# R32: advisory evidence only; no saved identities ever determine scan results.
function Read-R32Evidence([string]$engine,[string]$scope){
    $plans=[regex]::Matches($engine,'NAS_DIAG_R32 plan scope=(verified|scope|invalid|conflict) \(shadow_only; independent_identity; no_paths\)')
    $rows=[regex]::Matches($engine,'NAS_DIAG_R32 evidence accepted=(\d+) retained=(\d+) retained_entries=(\d+) token_missing=(\d+) token_unstable=(\d+) capacity=(\d+) capture_ns=(\d+) queries=(\d+) no_capture=(\d+) unavailable=(\d+) changed=(\d+) equal=(\d+) false_identity=(\d+) false_metadata=(\d+) ref_error=(\d+) probe_calls=(\d+) probe_ns=(\d+) equal_probe_ns=(\d+) equal_reference_ns=(\d+) reference_ns=(\d+) \(shadow_only; reused=0; no_paths\)')
    Require ([regex]::Matches($engine,'NAS_DIAG_R32 plan ').Count -eq $plans.Count -and [regex]::Matches($engine,'NAS_DIAG_R32 evidence ').Count -eq $rows.Count) 'Malformed or unsafe R32 evidence.'
    if($scope -eq 'absent'){
        Require ($plans.Count -eq 0 -and $rows.Count -eq 0) 'R32 ran without opt-in.'
        return [pscustomobject]@{scope='absent';reused=0}
    }
    Require ($plans.Count -eq 1 -and $plans[0].Groups[1].Value -ceq $scope) 'R32 scope missing or incorrect.'
    if($scope -ne 'verified'){
        Require ($rows.Count -eq 0) 'R32 work escaped scope.'
        return [pscustomobject]@{scope=$scope;reused=0}
    }
    Require ($rows.Count -eq 1) 'R32 evidence missing or duplicated.'
    $names=@('accepted','retained','retained_entries','token_missing','token_unstable','capacity','capture_ns','queries','no_capture','unavailable','changed','equal','false_identity','false_metadata','ref_error','probe_calls','probe_ns','equal_probe_ns','equal_reference_ns','reference_ns')
    $r=[ordered]@{scope=$scope;reused=0}
    for($i=0;$i -lt $names.Count;$i++){$r[$names[$i]]=[long]$rows[0].Groups[$i+1].Value}
    Require ($r.accepted -eq $r.retained+$r.token_missing+$r.token_unstable+$r.capacity) 'R32 capture accounting differs.'
    Require ($r.retained -le 20000 -and $r.retained_entries -le 200000) 'R32 retained snapshot bound exceeded.'
    Require ($r.queries -eq $r.no_capture+$r.unavailable+$r.changed+$r.equal+$r.false_identity+$r.false_metadata+$r.ref_error) 'R32 reference accounting differs.'
    Require ($r.probe_calls -eq $r.queries-$r.no_capture -and $r.probe_calls -le $r.retained) 'R32 probe accounting differs.'
    Require ($r.equal_probe_ns -le $r.probe_ns -and $r.equal_reference_ns -le $r.reference_ns) 'R32 timing accounting differs.'
    $r['guard_equal']=$r.equal+$r.false_identity+$r.false_metadata+$r.ref_error
    $r['false_unchanged']=$r.false_identity+$r.false_metadata+$r.ref_error
    $r['equal_coverage_pct']=if($r.queries -gt 0){100.0*$r.equal/[double]$r.queries}else{0.0}
    $r['hypothetical_cumulative_ns']=$r.equal_reference_ns-$r.probe_ns-$r.capture_ns
    return [pscustomobject]$r
}
function Read-R32Mutation([string]$stdout){
    $m=[regex]::Matches($stdout,'(?m)R32_MUTATION case=(stable|resize|same_size_time_replace|rename|hardlink_add|hardlink_remove|unavailable) expected=(stable|metadata|identity|missing) outcome=(no_capture|unavailable|changed|equal|false_identity|false_metadata|reference_error|unsupported)\r?$')
    Require ($m.Count -eq 7 -and [regex]::Matches($stdout,'(?m)R32_MUTATION case=').Count -eq 7) 'R32 mutation evidence incomplete or malformed.'
    Require ([regex]::Matches($stdout,'(?m)^R32_MUTATION_CLEANUP_PASS\r?$').Count -eq 1 -and [regex]::Matches($stdout,'(?m)^R32_OWNED_SMB_PASS\r?$').Count -eq 1) 'R32 owned mutation proof or cleanup missing.'
    $expected=[ordered]@{stable='stable';resize='metadata';same_size_time_replace='identity';rename='identity';hardlink_add='identity';hardlink_remove='identity';unavailable='missing'}
    $seen=@{};$cases=@()
    foreach($row in $m){
        $name=$row.Groups[1].Value;$kind=$row.Groups[2].Value;$outcome=$row.Groups[3].Value
        Require (-not $seen.ContainsKey($name) -and $expected[$name] -ceq $kind) 'R32 mutation case duplicate or unexpected.'
        $seen[$name]=$true
        if($outcome -eq 'unsupported'){Require ($name -in @('hardlink_add','hardlink_remove')) 'Unexpected unsupported mutation.'}
        if($kind -eq 'stable'){Require ($outcome -in @('equal','changed','no_capture','unavailable')) 'Stable mutation evidence contradictory.'}
        else{Require ($outcome -ne 'equal') 'A changed reference cannot be equal.'}
        $cases+=[pscustomobject]@{case=$name;expected=$kind;outcome=$outcome}
    }
    $unsafe=@($cases | Where-Object {$_.outcome -in @('false_identity','false_metadata','reference_error')}).Count
    $unknown=@($cases | Where-Object {$_.outcome -in @('no_capture','unavailable','unsupported')}).Count
    return [pscustomobject]@{cases=$cases;false_unchanged=$unsafe;unknown=$unknown;cleanup='PASS';independent_identity=$true;reused=0}
}
function R32-FreshnessSelfTest{
    $plan='NAS_DIAG_R32 plan scope=verified (shadow_only; independent_identity; no_paths)'
    $line='NAS_DIAG_R32 evidence accepted=7 retained=5 retained_entries=10 token_missing=1 token_unstable=1 capacity=0 capture_ns=100 queries=4 no_capture=1 unavailable=0 changed=1 equal=1 false_identity=1 false_metadata=0 ref_error=0 probe_calls=3 probe_ns=50 equal_probe_ns=20 equal_reference_ns=1000 reference_ns=4000 (shadow_only; reused=0; no_paths)'
    $ok=$plan+"`n"+$line
    $r=Read-R32Evidence $ok 'verified'
    Require ($r.false_unchanged -eq 1 -and $r.guard_equal -eq 2 -and $r.equal_coverage_pct -eq 25 -and $r.hypothetical_cumulative_ns -eq 850) 'R32 valid evidence failed.'
    $negative=@(
        [pscustomobject]@{name='missing summary';evidence=$plan}
        [pscustomobject]@{name='unknown capture';evidence=$ok.Replace('retained=5','retained=6')}
        [pscustomobject]@{name='bad query counts';evidence=$ok.Replace('false_identity=1','false_identity=0')}
        [pscustomobject]@{name='bad probe';evidence=$ok.Replace('probe_calls=3','probe_calls=4')}
        [pscustomobject]@{name='reuse';evidence=$ok.Replace('reused=0','reused=1')}
        [pscustomobject]@{name='duplicate summary';evidence=($ok+"`n"+$line)}
    )
    Require ($negative.Count -eq 6) 'R32 negative fixture count differs.'
    foreach($f in $negative){
        Require ($f.evidence -is [string] -and $f.evidence -cne $ok) 'R32 invalid synthetic fixture.'
        $refused=$false;try{[void](Read-R32Evidence $f.evidence 'verified')}catch{$refused=$true}
        Require $refused "R32 invalid evidence accepted: $($f.name)"
    }
    foreach($scope in @('scope','invalid','conflict')){[void](Read-R32Evidence "NAS_DIAG_R32 plan scope=$scope (shadow_only; independent_identity; no_paths)" $scope)}
    [void](Read-R32Evidence '' 'absent')
    $mutation=@'
R32_MUTATION case=stable expected=stable outcome=equal
R32_MUTATION case=resize expected=metadata outcome=false_metadata
R32_MUTATION case=same_size_time_replace expected=identity outcome=false_identity
R32_MUTATION case=rename expected=identity outcome=changed
R32_MUTATION case=hardlink_add expected=identity outcome=unsupported
R32_MUTATION case=hardlink_remove expected=identity outcome=unsupported
R32_MUTATION case=unavailable expected=missing outcome=unavailable
R32_MUTATION_CLEANUP_PASS
R32_OWNED_SMB_PASS
'@
    $m=Read-R32Mutation $mutation
    Require ($m.false_unchanged -eq 2 -and $m.unknown -eq 3 -and $m.cases.Count -eq 7) 'R32 mutation parser failed.'
    $refused=$false;try{[void](Read-R32Mutation ($mutation.Replace('outcome=false_metadata','outcome=equal')))}catch{$refused=$true}
    Require $refused 'R32 mutation parser accepted stale identity evidence.'
    Write-Host 'R32 freshness evidence and mutation self-tests passed.'
}

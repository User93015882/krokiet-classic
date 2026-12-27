# Require complete, internally consistent aggregate evidence; never treat
# an unsupported directory, error, or different snapshot as a match.
function Read-R30Shadow([string]$engine,[string]$scope){
    $plan=[regex]::Matches($engine,'NAS_DIAG_R30 plan scope=(verified|scope|invalid|conflict) \(shadow_only; no_paths\)')
    $tr=[regex]::Matches($engine,'NAS_DIAG_R30 traversal dirs=(\d+) native_queries=(\d+) matched=(\d+) standard_errors=(\d+) native_errors=(\d+) unsupported=(\d+) listing_mismatch=(\d+) filtered_mismatch=(\d+) capacity=(\d+) standard_entries=(\d+) native_entries=(\d+) native_ns=(\d+) compare_ns=(\d+) \(shadow_only; no_paths\)')
    $id=[regex]::Matches($engine,'NAS_DIAG_R30 identity queries=(\d+) matched=(\d+) no_snapshot=(\d+) changed=(\d+) errors=(\d+) \(shadow_only; no_paths\)')
    Require ([regex]::Matches($engine,'NAS_DIAG_R30 plan ').Count -eq $plan.Count -and [regex]::Matches($engine,'NAS_DIAG_R30 traversal ').Count -eq $tr.Count -and [regex]::Matches($engine,'NAS_DIAG_R30 identity ').Count -eq $id.Count) 'Malformed R30 evidence.'
    if($scope -eq 'absent'){
        Require ($plan.Count -eq 0 -and $tr.Count -eq 0 -and $id.Count -eq 0) 'R30 ran without opt-in.'
        return [pscustomobject]@{scope='absent';all_match=$false}
    }
    Require ($plan.Count -eq 1 -and $plan[0].Groups[1].Value -ceq $scope) 'R30 missing, duplicated or incorrect scope.'
    if($scope -ne 'verified'){
        Require ($tr.Count -eq 0 -and $id.Count -eq 0) 'R30 work escaped verified scope.'
        return [pscustomobject]@{scope=$scope;all_match=$false}
    }
    Require ($tr.Count -eq 1 -and $id.Count -eq 1) 'R30 traversal/identity summary missing or duplicated.'
    $t=$tr[0].Groups;$i=$id[0].Groups
    $r=[ordered]@{
        scope=$scope;dirs=[long]$t[1].Value;native_queries=[long]$t[2].Value;matched=[long]$t[3].Value
        standard_errors=[long]$t[4].Value;native_errors=[long]$t[5].Value;unsupported=[long]$t[6].Value
        listing_mismatch=[long]$t[7].Value;filtered_mismatch=[long]$t[8].Value;capacity=[long]$t[9].Value
        standard_entries=[long]$t[10].Value;native_entries=[long]$t[11].Value
        native_ns=[long]$t[12].Value;compare_ns=[long]$t[13].Value
        identity_queries=[long]$i[1].Value;identity_matched=[long]$i[2].Value
        identity_no_snapshot=[long]$i[3].Value;identity_changed=[long]$i[4].Value;identity_errors=[long]$i[5].Value
    }
    $fallback=$r.standard_errors+$r.native_errors+$r.unsupported+$r.listing_mismatch+$r.filtered_mismatch+$r.capacity
    Require ($r.dirs -gt 0 -and $r.dirs -eq $r.matched+$fallback) 'R30 directory accounting differs.'
    Require ($r.native_queries -le $r.dirs -and $r.native_queries -ge $r.dirs-$r.standard_errors -and $r.matched -le $r.native_queries) 'R30 native query coverage differs.'
    Require ($r.identity_queries -eq $r.identity_matched+$r.identity_no_snapshot+$r.identity_changed+$r.identity_errors -and $r.identity_matched -le $r.matched) 'R30 identity accounting differs.'
    $r["fallback_dirs"]=$fallback
    $r["all_match"]=($fallback -eq 0 -and $r.identity_queries -gt 0 -and $r.identity_matched -eq $r.identity_queries -and $r.native_entries -eq $r.standard_entries)
    Require ($fallback -ne 0 -or $r.native_entries -eq $r.standard_entries) 'Matched raw listing entry count differs.'
    return [pscustomobject]$r
}
function R30-ShadowSelfTest{
    $plan='NAS_DIAG_R30 plan scope=verified (shadow_only; no_paths)'
    $tr='NAS_DIAG_R30 traversal dirs=2 native_queries=2 matched=2 standard_errors=0 native_errors=0 unsupported=0 listing_mismatch=0 filtered_mismatch=0 capacity=0 standard_entries=8 native_entries=8 native_ns=123 compare_ns=45 (shadow_only; no_paths)'
    $id='NAS_DIAG_R30 identity queries=1 matched=1 no_snapshot=0 changed=0 errors=0 (shadow_only; no_paths)'
    $ok=$plan+"`n"+$tr+"`n"+$id
    Require ((Read-R30Shadow $ok 'verified').all_match) 'R30 exact match parser failed.'
    $bad=$ok.Replace('queries=1 matched=1 no_snapshot=0 changed=0','queries=1 matched=0 no_snapshot=0 changed=1')
    Require (-not (Read-R30Shadow $bad 'verified').all_match) 'Changed native snapshot accepted.'
    $bad=$ok.Replace('matched=2 standard_errors=0 native_errors=0 unsupported=0','matched=1 standard_errors=0 native_errors=0 unsupported=1')
    Require ((Read-R30Shadow $bad 'verified').fallback_dirs -eq 1 -and -not (Read-R30Shadow $bad 'verified').all_match) 'Unsupported listing accepted.'
    foreach($scope in @('scope','invalid','conflict')){
        Require ((Read-R30Shadow "NAS_DIAG_R30 plan scope=$scope (shadow_only; no_paths)" $scope).scope -eq $scope) 'R30 refusal parser failed.'
    }
    # Each invalid fixture must be a single string. An unparenthesized +
    # expression at the end of a comma-built array can concatenate the array
    # itself, inadvertently inserting the original valid evidence as a case.
    $invalidCases=@(
        [pscustomobject]@{name='missing summaries';evidence=$plan}
        [pscustomobject]@{name='wrong directory count';evidence=$ok.Replace('dirs=2','dirs=3')}
        [pscustomobject]@{name='wrong raw entry count';evidence=$ok.Replace('native_entries=8','native_entries=9')}
        [pscustomobject]@{name='wrong identity count';evidence=$ok.Replace('queries=1 matched=1','queries=2 matched=1')}
        [pscustomobject]@{name='duplicate identity summary';evidence=($ok+"`n"+$id)}
    )
    Require ($invalidCases.Count -eq 5) 'R30 negative fixture count differs.'
    foreach($fixture in $invalidCases){
        Require ($fixture.evidence -is [string] -and $fixture.evidence -cne $ok) "R30 negative fixture is malformed: $($fixture.name)"
        $refused=$false
        try{[void](Read-R30Shadow $fixture.evidence 'verified')}catch{$refused=$true}
        Require $refused "R30 invalid evidence accepted: $($fixture.name)"
    }
    Write-Host 'R30 shadow parser self-test passed (5 named negative fixtures).'
    [void](Read-R30Shadow '' 'absent')
}

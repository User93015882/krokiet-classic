# R41 read-only candidate: never substitute listing results for Path::exists().
function Get-R41Sequence {
    for($i=0;$i -lt 8;$i++){
        if($i%2 -eq 0){'r41-cache-baseline-full';'r41-cache-audit-full'}
        else{'r41-cache-audit-full';'r41-cache-baseline-full'}
    }
}
function Read-R41Fixture([string]$engine,[string]$kind){
    if($kind -notin @('LOCAL','OWNED')){throw 'Invalid R41 fixture kind.'}
    $needle="R41_${kind}_GROUPING parity=true replacement=true alias_unknown=true unavailable_unknown=true mismatch_accounting=true cleanup=PASS"
    if([regex]::Matches($engine,[regex]::Escape($needle)).Count -ne 1){throw "R41 $kind fixture proof missing."}
    [pscustomobject]@{kind=$kind;parity=$true;replacement=$true;alias_unknown=$true;unavailable_unknown=$true;mismatch_accounting=$true;cleanup='PASS'}
}
function Read-R41Evidence([string]$engine,[string]$profile,$cacheRows){
    $lines=@([regex]::Matches($engine,'(?m)NAS_DIAG_R41 [^\r\n]+') | ForEach-Object {$_.Value.Trim()})
    if($profile -eq 'absent'){
        if($lines.Count -ne 0){throw 'Unexpected R41 cache candidate profile.'};return
    }
    if($profile -notin @('baseline','audit') -or $lines.Count -ne 2 -or @($cacheRows).Count -ne 2){throw 'R41 expected two cache audit records.'}
    $fields=@('scoped','unscoped','present','missing','captured','overflow','authority_ns','filter_wall_ns','dirs','guards','listings','entries','metadata','errors','matched','false_present','false_missing','unknown','candidate_wall_ns')
    $suffix=($fields | ForEach-Object {" $_=(\d+)"}) -join ''
    foreach($cache in $cacheRows){
        $pat='^NAS_DIAG_R41 cache='+[regex]::Escape($cache.cache)+" profile=$profile candidate_authority=false"+$suffix+'$'
        $hits=@($lines | Where-Object {$_ -match $pat})
        if($hits.Count -ne 1){throw 'R41 missing, duplicate or malformed cache evidence.'}
        $m=[regex]::Match($hits[0],$pat)
        $d=[ordered]@{cache=$cache.cache;profile=$profile;candidate_authority=$false}
        for($i=0;$i -lt $fields.Count;$i++){$d[$fields[$i]]=[long]$m.Groups[$i+1].Value}
        if($d.scoped -le 0 -or $d.scoped+$d.unscoped -gt $cache.entries_before -or $d.present+$d.missing -ne $d.scoped -or $d.captured+$d.overflow -ne $d.scoped -or $d.captured -gt 100000 -or $d.filter_wall_ns -le 0 -or $d.authority_ns -le 0){throw 'R41 authoritative cache accounting failed.'}
        if($profile -eq 'baseline'){
            foreach($f in $fields[8..18]){if($d[$f] -ne 0){throw 'R41 baseline unexpectedly ran candidate checks.'}}
        }else{
            if($d.matched+$d.false_present+$d.false_missing+$d.unknown -ne $d.captured -or $d.listings -gt $d.dirs -or $d.dirs -gt 12000 -or $d.entries -gt 500000 -or $d.metadata -gt $d.entries -or $d.candidate_wall_ns -le 0){throw 'R41 candidate accounting failed.'}
        }
        [pscustomobject]$d
    }
}
function Get-R41Median($values){
    $a=@($values | Sort-Object); if($a.Count -eq 0){return $null}
    $mid=[int][Math]::Floor($a.Count/2)
    if($a.Count%2 -eq 1){return [double]$a[$mid]}
    return ([double]$a[$mid-1]+[double]$a[$mid])/2.0
}
function Compare-R41Cache($rows,$owned,[bool]$eligible){
    if(@($rows).Count -ne 16){throw 'R41 eight paired blocks required.'}
    $rows=@($rows | Sort-Object sequence_index)
    $blocks=@();$allMatch=$true
    for($i=0;$i -lt 16;$i+=2){
        $pair=@($rows[$i],$rows[$i+1])
        $base=@($pair | Where-Object {$_.mode -eq 'r41-cache-baseline-full'})
        $audit=@($pair | Where-Object {$_.mode -eq 'r41-cache-audit-full'})
        if($base.Count -ne 1 -or $audit.Count -ne 1 -or $base[0].fingerprint -cne $audit[0].fingerprint){throw 'R41 paired scan parity incomplete.'}
        $b=$base[0];$a=$audit[0];$perCache=@()
        foreach($x in $b.cache_audit){
            $ys=@($a.cache_audit | Where-Object {$_.cache -eq $x.cache})
            if($ys.Count -ne 1){throw 'R41 missing matched cache.'};$y=$ys[0]
            $same=$x.scoped -eq $y.scoped -and $x.unscoped -eq $y.unscoped -and $x.present -eq $y.present -and $x.missing -eq $y.missing
            $known=$y.matched+$y.false_present+$y.false_missing
            $coverage=100.0*$known/$y.scoped
            $pass=$same -and $coverage -ge 90 -and $y.false_present -eq 0 -and $y.false_missing -eq 0 -and $y.overflow -eq 0 -and $y.errors -eq 0 -and ($y.guards+$y.listings) -lt $y.scoped
            if(-not $pass){$allMatch=$false}
            $perCache+=[pscustomobject]@{cache=$x.cache;same_scope=$same;coverage_pct=[Math]::Round($coverage,2);scoped=$y.scoped;matched=$y.matched;false_present=$y.false_present;false_missing=$y.false_missing;unknown=$y.unknown;overflow=$y.overflow;guard_calls=$y.guards;listing_calls=$y.listings;entry_metadata_requests=$y.metadata;errors=$y.errors;baseline_filter_ms=$x.filter_wall_ns/1000000.0;audit_filter_ms=$y.filter_wall_ns/1000000.0;candidate_wall_ms=$y.candidate_wall_ns/1000000.0;authoritative_cumulative_ms=$y.authority_ns/1000000.0;feasibility=$pass}
        }
        if($perCache.Count -ne 2){throw 'R41 matched cache count incomplete.'}
        $blocks+=[pscustomobject]@{block=1+[int]($i/2);baseline_total_ms=$b.total_ms;audit_total_ms=$a.total_ms;baseline_cache_ms=$b.cache_total_ms;audit_cache_ms=$a.cache_total_ms;extra_cache_ms=$a.cache_total_ms-$b.cache_total_ms;cache_evidence=$perCache}
    }
    $fixtureOK=$null -ne $owned -and $owned.cleanup -eq 'PASS' -and $owned.parity -and $owned.replacement -and $owned.alias_unknown -and $owned.unavailable_unknown -and $owned.mismatch_accounting
    $review=$eligible -and $fixtureOK -and $allMatch
    [pscustomobject]@{candidate_authority=$false;automatic_rollout=$false;default='individual-existence';owned_fixture_verified=$fixtureOK;timing_adoption_eligible=$eligible;matched_blocks=$blocks;median_audit_overhead_ms=(Get-R41Median @($blocks | ForEach-Object {$_.extra_cache_ms}));meets_review_gate=$review;recommendation=$(if($review){'REVIEW_GROUPED_EXISTENCE_FEASIBILITY_ONLY'}else{'KEEP_INDIVIDUAL_EXISTENCE_CHECKS'});timing_note='Candidate runs after authoritative checks; cache overhead is measured, not replacement speed. API request counts are not SMB packets.'}
}
function R41-CacheAuditSelfTest{
    if(@(Get-R41Sequence).Count -ne 16){throw 'R41 schedule invalid.'}
    $f=Read-R41Fixture 'R41_LOCAL_GROUPING parity=true replacement=true alias_unknown=true unavailable_unknown=true mismatch_accounting=true cleanup=PASS' 'LOCAL'
    if(-not $f.parity){throw 'R41 fixture parser failed.'}
    $bad=$false;try{Read-R41Fixture 'R41_OWNED_SMB_SKIP' 'OWNED' | Out-Null}catch{$bad=$true}
    if(-not $bad){throw 'R41 skipped SMB fixture accepted.'}
}

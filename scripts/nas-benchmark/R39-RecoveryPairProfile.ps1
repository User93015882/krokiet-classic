# No automatic engine/profile adoption. Warm-up recovery is separate from R37
# measured retries. Failed attempts never modify the original or warmed seed.
function Get-R39WarmupDecision($entry,[int]$failedCount,[bool]$hasConfirmation){
    if($failedCount -lt 0 -or $failedCount -gt 2){throw 'R39 invalid warm-up accounting.'}
    $e=$entry.identity_reliability
    if($e.unusable -eq 0 -and $entry.directory_identity_errors -eq 0){
        return [pscustomobject]@{action=$(if($failedCount -gt 0 -and -not $hasConfirmation){'confirm'}else{'accept'});delay_seconds=0;reason='clean_warmup'}
    }
    # Completed, fully parsed primary path only. Traversal/permissions, namespace,
    # missing diagnostics and inconsistent result fingerprints are never relaxed.
    $eligible=$e.unusable -gt 0 -and $e.unusable -le 64 -and $e.unusable*100 -le $e.attempts -and $entry.directory_identity_errors -le $e.unusable
    $pathErrors=@($e.failures | Where-Object {$_.kind -eq 'error' -and $_.code -in @(2,3)})
    if($pathErrors.Count -eq $e.unusable){
        # File/parent disappeared: restart entirely, not just the affected files.
    }elseif(-not $e.retryable -or @($e.failures | Where-Object {$_.kind -ne 'error'}).Count -ne 0){$eligible=$false}
    if(-not $eligible -or $failedCount -ge 2 -or $hasConfirmation){
        return [pscustomobject]@{action='stop';delay_seconds=0;reason='warmup_nonrecoverable_or_budget_exhausted'}
    }
    return [pscustomobject]@{action='retry';delay_seconds=$(if($failedCount -eq 0){20}else{60});reason='whole_warmup_recheck'}
}
function Assert-R39WarmupMatch($first,$second){
    if($first.fingerprint -cne $second.fingerprint -or $first.groups -ne $second.groups -or $first.members -ne $second.members -or $first.identity_candidate_files -ne $second.identity_candidate_files -or $first.identity_queries -ne $second.identity_queries -or $first.read_dir_calls -ne $second.read_dir_calls -or $first.traversal_profile.entries -ne $second.traversal_profile.entries -or $first.candidates -ne $second.candidates -or $first.identity_reliability.unusable -ne 0 -or $second.identity_reliability.unusable -ne 0 -or $first.directory_identity_errors -ne 0 -or $second.directory_identity_errors -ne 0){throw 'R39 clean warm-up confirmations disagree; no seed accepted.'}
}
function Get-R39PairSequence{
    for($i=0;$i -lt 12;$i++){
        if($i%2 -eq 0){'r39-pair-base-idle';'r39-pair-direct-idle'}else{'r39-pair-direct-idle';'r39-pair-base-idle'}
    }
}
function Read-R39OwnedPair([string]$log){
    $rows=[regex]::Matches($log,'(?m)R39_OWNED_PAIR_PARITY distinct=true hardlinks=true replacement=true missing_refused=true direct_calls=6[^\S\r\n]*\r?$')
    $clean=[regex]::Matches($log,'(?m)^R34_OWNED_SMB_CLEANUP_PASS[^\S\r\n]*\r?$')
    if($rows.Count -ne 1 -or $clean.Count -ne 1 -or $log -notmatch 'test result: ok\. 1 passed; 0 failed;'){throw 'R39 owned pair proof incomplete.'}
    return [pscustomobject]@{distinct=$true;hardlinks=$true;replacement=$true;missing_refused=$true;direct_calls=6;cleanup='PASS'}
}
function Compare-R39Pairs($rows,$owned,[bool]$eligible){
    if($rows.Count -ne 24){throw 'R39 paired scan coverage incomplete.'}
    $pairs=@()
    $allExercised=$true
    for($i=0;$i -lt 12;$i++){
        $a=$rows[$i*2];$b=$rows[$i*2+1]
        $base=if($i%2 -eq 0){$a}else{$b}
        $test=if($i%2 -eq 0){$b}else{$a}
        if($base.mode -ne 'r39-pair-base-idle' -or $test.mode -ne 'r39-pair-direct-idle' -or $base.total_ms -le 0 -or $base.hardlinks_ms -le 0 -or $test.total_ms -le 0 -or $test.hardlinks_ms -le 0 -or $base.pair_planned -ne 0 -or $base.pair_direct_calls -ne 0 -or $base.identity_queries -ne $test.identity_queries+$test.pair_successes){throw 'R39 unbalanced or inconsistent pair evidence.'}
        if($test.pair_planned -le 0 -or $test.pair_successes -ne $test.pair_planned -or $test.pair_fallbacks -ne 0 -or $test.pair_direct_calls -ne 2*$test.pair_successes){$allExercised=$false}
        $pairs+= [pscustomobject]@{block=$i+1;baseline_ms=$base.total_ms;candidate_ms=$test.total_ms;gain_pct=100.0*(1.0-$test.total_ms/[double]$base.total_ms);hardlink_gain_pct=100.0*(1.0-$test.hardlinks_ms/[double]$base.hardlinks_ms);planned=$test.pair_planned;successes=$test.pair_successes;fallbacks=$test.pair_fallbacks;direct_calls=$test.pair_direct_calls;directory_calls_avoided=$test.pair_successes}
    }
    $g=@($pairs | ForEach-Object {$_.gain_pct} | Sort-Object)
    $h=@($pairs | ForEach-Object {$_.hardlink_gain_pct} | Sort-Object)
    $median=($g[5]+$g[6])/2.0;$hardMedian=($h[5]+$h[6])/2.0
    $wins=@($pairs | Where-Object {$_.gain_pct -gt 0}).Count
    $fixture=$null -ne $owned -and $owned.distinct -and $owned.hardlinks -and $owned.replacement -and $owned.missing_refused -and $owned.cleanup -eq 'PASS'
    $gate=$eligible -and $fixture -and $allExercised -and $wins -ge 10 -and $median -ge 5 -and $hardMedian -gt 0
    return [ordered]@{matched_blocks=$pairs;wins=$wins;paired_median_gain_pct=[Math]::Round($median,2);paired_median_hardlink_gain_pct=[Math]::Round($hardMedian,2);all_exercised=$allExercised;owned_fixture_verified=$fixture;meets_review_gate=$gate;recommendation=$(if(-not $eligible){'RETRY_FREE_RUN_REQUIRED'}elseif($gate){'REVIEW_PAIR_CANDIDATE'}else{'KEEP_DIRECTORY_DEFAULT'});automatic_rollout=$false}
}
function R39-RecoveryPairSelfTest{
    $clean=[pscustomobject]@{directory_identity_errors=0;identity_reliability=(Read-R37IdentityEvidence '' 10000 10000 0);fingerprint='x';groups=2;members=4;identity_candidate_files=10000;identity_queries=540;read_dir_calls=100;traversal_profile=[pscustomobject]@{entries=1000};candidates=4}
    $failure='NAS_DIAG_R37 identity_failure kind=error code=3 source=singleton (no_paths)'
    $failed=[pscustomobject]@{directory_identity_errors=3;identity_reliability=(Read-R37IdentityEvidence ((@($failure)*46) -join "`n") 10000 9954 46)}
    if((Get-R39WarmupDecision $clean 0 $false).action -ne 'accept' -or (Get-R39WarmupDecision $failed 0 $false).delay_seconds -ne 20 -or (Get-R39WarmupDecision $failed 1 $false).delay_seconds -ne 60 -or (Get-R39WarmupDecision $failed 2 $false).action -ne 'stop' -or (Get-R39WarmupDecision $clean 1 $false).action -ne 'confirm' -or (Get-R39WarmupDecision $clean 1 $true).action -ne 'accept' -or (Get-R39WarmupDecision $failed 1 $true).action -ne 'stop'){throw 'R39 warm-up recovery state machine failed.'}
    $denied=[pscustomobject]@{directory_identity_errors=0;identity_reliability=(Read-R37IdentityEvidence ($failure.Replace('code=3','code=5')) 10000 9999 1)}
    if((Get-R39WarmupDecision $denied 0 $false).action -ne 'stop'){throw 'R39 access denied was retryable.'}
    Assert-R39WarmupMatch $clean $clean
    $different=$clean | Select-Object *; $different.fingerprint='y';$refused=$false
    try{Assert-R39WarmupMatch $clean $different}catch{$refused=$true}
    if(-not $refused){throw 'R39 different warm-up accepted.'}
    $owned=Read-R39OwnedPair "R39_OWNED_PAIR_PARITY distinct=true hardlinks=true replacement=true missing_refused=true direct_calls=6`nR34_OWNED_SMB_CLEANUP_PASS`ntest result: ok. 1 passed; 0 failed;"
    $rows=@(foreach($mode in @(Get-R39PairSequence)){
        $candidate=$mode -eq 'r39-pair-direct-idle'
        [pscustomobject]@{mode=$mode;total_ms=$(if($candidate){90}else{100});hardlinks_ms=$(if($candidate){40}else{50});pair_planned=$(if($candidate){10}else{0});pair_successes=$(if($candidate){10}else{0});pair_fallbacks=0;pair_direct_calls=$(if($candidate){20}else{0});identity_queries=$(if($candidate){20}else{30})}
    })
    $stats=Compare-R39Pairs $rows $owned $true
    if(-not $stats.meets_review_gate -or $stats.wins -ne 12 -or $stats.paired_median_gain_pct -ne 10 -or (Compare-R39Pairs $rows $owned $false).meets_review_gate){throw 'R39 paired review gate failed.'}
    $rows[1].total_ms=110;$rows[2].total_ms=110;$rows[5].total_ms=110
    if((Compare-R39Pairs $rows $owned $true).meets_review_gate){throw 'R39 nine-win timing incorrectly accepted.'}
    Write-Host 'R39 RECOVERY AND PAIR SELFTEST PASS'
}

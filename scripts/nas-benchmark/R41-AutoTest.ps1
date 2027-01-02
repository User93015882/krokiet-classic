# One click: 120 owned-fixture safety invocations, then automatic warm-up and 268 isolated scheduled/ordinary timings.
param([switch]$SelfTest)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
. (Join-Path $here 'R34-LocalReport.ps1')
. (Join-Path $here 'R40-WorkerReviewProfile.ps1')
if($SelfTest){
    R34-LocalReportSelfTest
    foreach($name in @('R41-AutoSafety.ps1','R41-AutoPerformance.ps1')){
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here $name) -SelfTest
        if($LASTEXITCODE -ne 0){throw "$name self-test failed"}
    }
    Write-Host 'R41 COMBINED SELFTEST PASS'
    exit 0
}
$here=[IO.Path]::GetFullPath($here)
$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($here))
if($drive.DriveType -ne [IO.DriveType]::Fixed){throw 'Extract the release onto a fixed local disk.'}
$item=Get-Item -LiteralPath $here -Force
while($null -ne $item){
    if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Reparse-point directory refused.'}
    $item=$item.Parent
}
$root=Join-Path $here ('R41-Auto-results-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8))
[void](New-Item -ItemType Directory -Path $root)
$report=Join-Path $root 'R41-Auto-summary.json'
$state=[ordered]@{status='STARTED';started=(Get-Date).ToString('o');ended=$null;safety=$null;performance=$null;error=$null;error_location=$null;reporting_revision='R41';phase='safety'}
function Save-Report{Write-R34LocalReport $report ($state | ConvertTo-Json -Depth 16)}
function Run-Child([string]$script,[string]$subdir,[string]$summary){
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here $script) -SuiteRoot $root | Out-Host
    $code=$LASTEXITCODE
    $p=Join-Path (Join-Path $root $subdir) $summary
    if(-not (Test-Path -LiteralPath $p -PathType Leaf)){throw "$script did not produce a summary (exit $code)."}
    $data=Read-R34LocalReport $p | ConvertFrom-Json
    return [pscustomobject]@{code=$code;data=$data}
}
try{
    Save-Report
    Write-Host 'R41 phase 1/2: 120 safety invocations (including two controlled interruptions). Do not open another Krokiet window.'
    $s=Run-Child 'R41-AutoSafety.ps1' 'safety' 'R41-Safety-summary.json'
    $state.safety=$s.data;Save-Report
    if($s.code -ne 0 -or $s.data.status -ne 'PASS_ALL_CASES' -or $s.data.cleanup -ne 'PASS' -or $s.data.scans.Count -ne 25 -or $s.data.persistent_scans.Count -ne 88){throw 'Safety suite not verified; performance scans were not started.'}
    if($null -eq $s.data.local_access -or -not $s.data.local_access.rd_denied -or -not $s.data.local_access.sharing_denied){throw 'R35 local permission proof missing.'}
    if($null -eq $s.data.owned_access -or $s.data.owned_access.cleanup -ne 'PASS' -or -not $s.data.owned_access.exact_parity){throw 'R35 SMB access fixture evidence missing.'}
    foreach($label in @('baseline','exact','audit')){
        $fixture=@($s.data.persistent_scans | Where-Object {$_.stage -like "*-r35-$label-*"})
        $expected=if($label -eq 'baseline'){1}else{3}
        if($fixture.Count -ne $expected -or @($fixture | Where-Object {$_.singleton_profile.scope -ne 'verified' -or -not $_.singleton_profile.active}).Count -ne 0){throw "R35 persistent scope evidence missing: $label"}
    }
    foreach($label in @('5x2','6x2')){
        $fixture=@($s.data.persistent_scans | Where-Object {$_.stage -like "*-r36-$label-*"})
        $tw=[int]$label.Substring(0,1)
        if($fixture.Count -ne 3 -or @($fixture | Where-Object {$_.independent_worker_profile.request -ne $label -or $_.independent_worker_profile.scope -ne 'verified' -or $_.independent_worker_profile.traversal -ne $tw -or $_.independent_worker_profile.hardlinks -ne 2}).Count -ne 0){throw "R36 persistent worker evidence incomplete: $label"}
    }
    $invalid=@($s.data.persistent_scans | Where-Object {$_.stage -eq '87-r36-invalid-idle'})
    $conflict=@($s.data.persistent_scans | Where-Object {$_.stage -eq '88-r36-conflict-idle'})
    if($invalid.Count -ne 1 -or $conflict.Count -ne 1 -or $invalid[0].r36_refusal.reason -ne 'invalid' -or $conflict[0].r36_refusal.reason -ne 'conflict'){throw 'R36 refusal evidence incomplete.'}
    if($null -eq $s.data.owned_prefix -or -not $s.data.owned_prefix.parity -or -not $s.data.owned_prefix.missing_refused -or -not $s.data.owned_prefix.replacement_match -or $s.data.owned_prefix.prefix_authority -or $s.data.owned_prefix.cleanup -ne 'PASS'){throw 'R38 owned prefix fixture proof missing.'}
    if($null -eq $s.data.owned_pair -or -not $s.data.owned_pair.distinct -or -not $s.data.owned_pair.hardlinks -or -not $s.data.owned_pair.replacement -or -not $s.data.owned_pair.missing_refused -or $s.data.owned_pair.cleanup -ne 'PASS'){throw 'R39 owned pair fixture proof missing.'}
    foreach($fixture in @($s.data.local_cache_audit,$s.data.owned_cache_audit)){
        if($null -eq $fixture -or $fixture.cleanup -ne 'PASS' -or -not $fixture.parity -or -not $fixture.replacement -or -not $fixture.alias_unknown -or -not $fixture.unavailable_unknown -or -not $fixture.mismatch_accounting){throw 'R41 fixture proof missing.'}
    }
    $workerFixture=Get-R40WorkerFixture $s.data.persistent_scans
    $state.phase='performance';Save-Report
    Write-Host 'R41 phase 2/2: automatic warm-up then 268 timed scans (R41 full cache audit first, then all R40 regressions).'
    $p=Run-Child 'R41-AutoPerformance.ps1' 'performance' 'R41-Performance-summary.json'
    $state.performance=$p.data;Save-Report
    if($p.code -ne 0 -or $p.data.status -ne 'PASS_268_RUNS_PARITY' -or $p.data.scans.Count -ne 268){throw 'Performance verification did not complete.'}
    if($p.data.reporting_revision -ne 'R41' -or $p.data.disk_preflight.mode -ne 'rolling' -or $p.data.scratch_cache_retirement.completed_runs -ne (269+[int]$p.data.warmup_recovery.confirmed) -or -not $p.data.scratch_cache_retirement.logs_retained){throw 'Rolling cache verification incomplete.'}

    if($p.data.retry_policy.retries_started -gt 8 -or $p.data.retry_policy.failed_attempts.Count -ne $p.data.retry_policy.retries_started -or @($p.data.scans | Where-Object {$_.identity_reliability.unusable -ne 0 -or $_.attempt -lt 1 -or $_.attempt -gt 3}).Count -ne 0){throw 'R37 retry verification incomplete.'}
    if($p.data.retry_policy.retries_started -gt 0 -and $p.data.statistics.timing_adoption_eligible){throw 'R37 retried timings must be advisory only.'}

    $recovery=$p.data.warmup_recovery
    if($recovery.accepted_attempt -ne $recovery.attempts_started -or $recovery.attempts_started -ne (1+$recovery.failed_attempts.Count+[int]$recovery.confirmed) -or $recovery.failed_attempts.Count -gt 2 -or $p.data.warmup.identity_reliability.unusable -ne 0 -or $p.data.warmup.directory_identity_errors -ne 0){throw 'R39 warm-up evidence incomplete.'}
    if($recovery.failed_attempts.Count -gt 0 -and (-not $recovery.confirmed -or $null -eq $recovery.confirmation -or $p.data.statistics.timing_adoption_eligible)){throw 'R39 recovered warm-up must have independent confirmation and advisory timing.'}
    if($null -eq $p.data.r39_priority_statistics -or $p.data.r39_priority_statistics.matched_blocks.Count -ne 12 -or -not $p.data.r39_priority_statistics.owned_fixture_verified -or $p.data.r39_priority_statistics.automatic_rollout -or (-not $p.data.statistics.timing_adoption_eligible -and $p.data.r39_priority_statistics.meets_review_gate)){throw 'R39 priority evidence incomplete.'}
    $review=$p.data.r40_priority_statistics
    if($null -eq $review -or $review.matched_blocks.Count -ne 12 -or -not $review.owned_fixture_verified -or $review.fixture.fingerprint -cne $workerFixture.fingerprint -or $review.automatic_rollout -or $review.default -ne '4x2' -or $review.timing_adoption_eligible -ne $p.data.statistics.timing_adoption_eligible -or ($review.meets_review_gate -and (-not $review.speed_gate -or -not $review.latency_pressure_gate -or -not $p.data.statistics.timing_adoption_eligible))){throw 'R40 priority worker evidence incomplete.'}
    $audit=$p.data.r41_priority_statistics
    if($null -eq $audit -or $audit.matched_blocks.Count -ne 8 -or -not $audit.owned_fixture_verified -or $audit.candidate_authority -or $audit.automatic_rollout -or $audit.default -ne 'individual-existence' -or $audit.timing_adoption_eligible -ne $p.data.statistics.timing_adoption_eligible -or ($audit.meets_review_gate -and -not $audit.timing_adoption_eligible)){throw 'R41 advisory cache study incomplete.'}
    $probes=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-pair-*'})
    if($probes.Count -ne 3){throw 'R26 live pair fixture checks incomplete.'}
    if(@($probes | Where-Object {$_.sparse_probe.direct_supported -ne $true}).Count -gt 0){
        $state.performance.statistics.pair_recommendation='KEEP_DIRECTORY_FIXTURE_DIRECT_NOT_VERIFIED'
        $state.performance.r39_priority_statistics.recommendation='KEEP_DIRECTORY_FIXTURE_DIRECT_NOT_VERIFIED'
        $state.performance.r39_priority_statistics.meets_review_gate=$false
        $state.performance.statistics.direct_pair=$state.performance.r39_priority_statistics
    }
    $chunks=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-chunk-*'})
    if($chunks.Count -ne 3 -or @($chunks | Where-Object {$_.traversal_profile.chunk -ne 1 -or $_.traversal_profile.scope -ne 'verified'}).Count -ne 0){throw 'R27 live scheduler fixture checks incomplete.'}
    foreach($label in @('3x2','4x3','4x4')){
        $profiles=@($s.data.persistent_scans | Where-Object {$_.stage -like "*-r28-$label-*"})
        if($profiles.Count -ne 3 -or @($profiles | Where-Object {$_.independent_worker_profile.request -ne $label -or $_.independent_worker_profile.scope -ne 'verified'}).Count -ne 0){throw "R28 live worker fixture checks incomplete: $label"}
    }
    $shadow=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r29-shadow-*'})
    if($shadow.Count -ne 3 -or @($shadow | Where-Object {-not $_.identity_shadow.all_match}).Count -ne 0){throw 'R29 owned-fixture metadata proof incomplete.'}
    $r30=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r30-shadow-*'})
    if($r30.Count -ne 3 -or @($r30 | Where-Object {$_.traversal_shadow.scope -ne 'verified' -or $_.traversal_shadow.native_queries -le 0}).Count -ne 0){throw 'R30 owned fixture traversal shadow incomplete.'}
    if(@($r30 | Where-Object {-not $_.traversal_shadow.all_match}).Count -gt 0){
        $state.performance.statistics.traversal_shadow.recommendation='KEEP_STANDARD_FIXTURE_FALLBACK'
    }
    $r31=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r31-native-*'})
    if($r31.Count -ne 3 -or @($r31 | Where-Object {$_.native_traversal.scope -ne 'verified' -or $_.native_traversal.native_queries -le 0}).Count -ne 0){throw 'R31 owned fixture native traversal evidence incomplete.'}
    if(@($r31 | Where-Object {-not $_.native_traversal.native_enabled}).Count -gt 0){
        $state.performance.statistics.native_traversal.recommendation='KEEP_STANDARD_FIXTURE_FALLBACK'
    }
    $r32=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r32-shadow-*'})
    if($r32.Count -ne 3 -or @($r32 | Where-Object {$_.freshness_shadow.scope -ne 'verified' -or $_.freshness_shadow.queries -le 0}).Count -ne 0){throw 'R32 live fixture evidence incomplete.'}
    $mutation=$s.data.freshness_mutation
    if($null -eq $mutation -or $mutation.cleanup -ne 'PASS' -or $mutation.cases.Count -ne 7 -or $mutation.reused -ne 0){throw 'R32 mutation suite incomplete.'}
    $fixtureFalse=($r32 | ForEach-Object {$_.freshness_shadow.false_unchanged} | Measure-Object -Sum).Sum
    $stats=$state.performance.statistics.freshness_shadow
    $stats | Add-Member -NotePropertyName fixture_false_unchanged -NotePropertyValue $fixtureFalse
    $stats | Add-Member -NotePropertyName mutation_false_unchanged -NotePropertyValue $mutation.false_unchanged
    $stats | Add-Member -NotePropertyName mutation_unknown -NotePropertyValue $mutation.unknown
    if($fixtureFalse -gt 0 -or $mutation.false_unchanged -gt 0){$stats.recommendation='REJECT_DIRECTORY_TOKEN_AS_REUSE_GUARD'}
    $r33=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r33-scheduled-*'})
    if($r33.Count -ne 3 -or @($r33 | Where-Object {$_.directory_schedule.scope -ne 'verified' -or $_.directory_schedule.dir_queries -le 0 -or $_.directory_schedule.dir_errors -ne 0}).Count -ne 0){throw 'R33 live fixture evidence incomplete.'}
    $owned=$s.data.owned_schedule
    if($null -eq $owned -or $owned.cleanup -ne 'PASS' -or -not $owned.parity -or $owned.survivors -ne 8){throw 'R33 real SMB schedule proof missing.'}
    foreach($label in @('baseline','b128','b256','attrs')){
        $fixture=@($s.data.persistent_scans | Where-Object {$_.stage -like "*-r34-$label-*"})
        $expected=if($label -eq 'baseline'){1}else{3}
        if($fixture.Count -ne $expected -or @($fixture | Where-Object {$_.query_profile.scope -ne 'verified' -or $_.query_profile.directory.dirs -le 0 -or $_.query_profile.directory.errors -ne 0}).Count -ne 0){throw "R34 live fixture evidence incomplete: $label"}
    }
    $ownedQuery=$s.data.owned_query
    if($null -eq $ownedQuery -or $ownedQuery.cleanup -ne 'PASS' -or -not $ownedQuery.parity -or $ownedQuery.entries -ne 421 -or $ownedQuery.baseline_batches -le 1){throw 'R34 real SMB query proof incomplete.'}
    $queryStats=$state.performance.statistics.query_efficiency
    foreach($label in @('b128','b256')){
        $fixture=@($s.data.persistent_scans | Where-Object {$_.stage -like "*-r34-$label-*"})
        $retryName=$label+'_retries'
        if($ownedQuery.$retryName -gt 0 -or @($fixture | Where-Object {$_.query_profile.directory.retries -gt 0}).Count -gt 0){$queryStats.buffers.$label.recommendation='KEEP_64K_FIXTURE_FALLBACK'}
    }
    if($null -eq $p.data.priority_statistics -or $p.data.priority_statistics.matched_blocks.Count -ne 8 -or $p.data.priority_statistics.reduced_rights_authority){throw 'R35 priority evidence incomplete.'}
    if($null -eq $p.data.r36_priority_statistics -or $p.data.r36_priority_statistics.automatic_rollout -or $p.data.r36_priority_statistics.profiles.'5x2'.matched_blocks.Count -ne 8 -or $p.data.r36_priority_statistics.profiles.'6x2'.matched_blocks.Count -ne 8){throw 'R36 priority evidence incomplete.'}
    if($null -eq $p.data.r38_priority_statistics -or $p.data.r38_priority_statistics.matched_blocks.Count -ne 8 -or $p.data.r38_priority_statistics.prefix_authority -or $p.data.r38_priority_statistics.automatic_rollout){throw 'R38 prefix audit evidence incomplete.'}
    $state.status='PASS_ALL_R41_TESTS'    ;$state.phase='complete'
}catch{
    $state.status='STOPPED_OR_NOT_VERIFIED';$state.error=$_.Exception.Message;$state.error_location=Get-R34ErrorLocation $_
    Write-Host ("STOPPED: "+$state.error)
}finally{
    $state.ended=(Get-Date).ToString('o');Save-Report
    Write-Host ("FINAL: "+$state.status)
    Write-Host "Upload only this report: $report"
}
if($state.status -ne 'PASS_ALL_R41_TESTS'){exit 1}
exit 0

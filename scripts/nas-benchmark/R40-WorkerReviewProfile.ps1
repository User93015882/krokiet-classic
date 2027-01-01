# Review-only paired worker comparison; no new network requests or runtime defaults.
# R27 histograms and V26V per-directory identity timing already cover the workload.
function Get-R40WorkerSequence{
    for($i=0;$i -lt 12;$i++){
        if($i%2 -eq 0){'r40-worker-base-idle';'r40-worker-tuned-idle'}
        else{'r40-worker-tuned-idle';'r40-worker-base-idle'}
    }
}
function Get-R40Median($items){
    $v=@($items | Sort-Object)
    if($v.Count -eq 0){throw 'R40 empty median.'}
    $mid=[int][Math]::Floor($v.Count/2)
    if($v.Count%2){return [double]$v[$mid]}
    return ([double]$v[$mid-1]+[double]$v[$mid])/2.0
}
function Get-R40WorkerFixture($rows){
    # Existing owned fixture exercises real 6x4 engine selection, fingerprint,
    # idle, fast and full cache maintenance. Do not accept a mere opt-in label.
    $stages=@('01-initial-full','17-tuned-idle','18-tuned-weekly-fast','19-tuned-manual-full')
    $actions=@('full','idle','fast','full')
    $evidence=@();$base=$null
    for($i=0;$i -lt 4;$i++){
        $r=@($rows | Where-Object {$_.stage -ceq $stages[$i]})
        if($r.Count -ne 1){throw 'R40 owned worker fixture stage missing or duplicated.'}
        $r=$r[0]
        $workers=if($i -eq 0){'4x2'}else{'6x4'}
        if($r.status -ne 'PASS' -or $r.worker_profile -ne $workers -or $r.action -ne $actions[$i] -or $r.fingerprint -cnotmatch '^[0-9a-f]{64}$' -or $r.groups -le 0 -or $r.members -le $r.groups){throw 'R40 owned worker fixture invalid.'}
        if($i -eq 0){$base=$r}
        elseif($r.fingerprint -cne $base.fingerprint -or $r.groups -ne $base.groups -or $r.members -ne $base.members){throw 'R40 owned worker fixture membership changed.'}
        $evidence+= [pscustomobject]@{stage=$r.stage;profile=$r.worker_profile;action=$r.action;groups=$r.groups;members=$r.members}
    }
    return [pscustomobject]@{verified=$true;stages=$evidence;fingerprint=$base.fingerprint;default='4x2'}
}
function Get-R40Latency($r){
    $p=$r.traversal_profile;$h=$p.listing
    if($h.count -le 0 -or $h.bins.Count -ne 7 -or ($h.bins | Measure-Object -Sum).Sum -ne $h.count -or $h.count -ne $r.read_dir_calls -or $h.cumulative_ms -le 0 -or $h.max_ms -le 0 -or $r.identity_queries -le 0 -or $r.native_identity_total_ms -le 0 -or $r.native_identity_max_ms -le 0 -or $r.native_identity_max_ms -gt $r.native_identity_total_ms -or $p.approx_pool_task_occupancy_pct -lt 0 -or $p.approx_pool_task_occupancy_pct -gt 100.1){throw 'R40 incomplete latency accounting.'}
    # R27 boundaries are exclusive upper bounds; bins 4,5,6 are >=100 ms.
    $rank=[long][Math]::Ceiling(0.95*$h.count);$cumulative=0L;$p95='unbounded'
    for($i=0;$i -lt 7;$i++){
        $cumulative+=[long]$h.bins[$i]
        if($cumulative -ge $rank){$p95=$p.bin_upper_bounds_ms[$i];break}
    }
    return [pscustomobject]@{
        listing_calls=$h.count;listing_mean_ms=$h.cumulative_ms/[double]$h.count;listing_max_ms=$h.max_ms;listing_p95_exclusive_upper_ms=$p95
        listing_ge100_pct=100.0*($h.bins[4]+$h.bins[5]+$h.bins[6])/[double]$h.count
        listing_ge500_pct=100.0*($h.bins[5]+$h.bins[6])/[double]$h.count
        listing_ge2000_pct=100.0*$h.bins[6]/[double]$h.count
        identity_queries=$r.identity_queries;identity_mean_ms=$r.native_identity_total_ms/[double]$r.identity_queries;identity_max_ms=$r.native_identity_max_ms
        singleton_fallback_cumulative_ms=$r.legacy_direct_cumulative_ms;pool_task_occupancy_pct=$p.approx_pool_task_occupancy_pct
        max_wave_ms=$p.max_wave_ms
    }
}
function Compare-R40Workers($rows,$fixture,[bool]$eligible){
    if($rows.Count -ne 24){throw 'R40 requires twelve complete pairs.'}
    $pairs=@()
    for($i=0;$i -lt 12;$i++){
        $a=$rows[$i*2];$b=$rows[$i*2+1]
        $base=if($i%2 -eq 0){$a}else{$b}
        $test=if($i%2 -eq 0){$b}else{$a}
        if($base.mode -ne 'r40-worker-base-idle' -or $test.mode -ne 'r40-worker-tuned-idle' -or $base.traversal_workers -ne 4 -or $base.hardlink_workers -ne 2 -or $test.traversal_workers -ne 6 -or $test.hardlink_workers -ne 4){throw 'R40 worker selection or paired order mismatch.'}
        foreach($r in @($base,$test)){
            if($r.total_ms -le 0 -or $r.traversal_ms -le 0 -or $r.hardlinks_ms -le 0 -or $r.metadata_ms -le 0 -or $r.new_hashes -ne 0 -or $r.identity_reliability.unusable -ne 0 -or $r.directory_identity_errors -ne 0 -or $r.pair_planned -ne 0 -or $r.traversal_profile.chunk -ne 2 -or $r.traversal_profile.workers -ne $r.traversal_workers){throw 'R40 invalid or non-isolated worker sample.'}
        }
        if($base.fingerprint -cne $test.fingerprint -or $base.groups -ne $test.groups -or $base.members -ne $test.members -or $base.identity_candidate_files -ne $test.identity_candidate_files -or $base.identity_queries -ne $test.identity_queries -or $base.shared_identity_hits -ne $test.shared_identity_hits -or $base.per_file_fallbacks -ne $test.per_file_fallbacks -or $base.singleton_direct_files -ne $test.singleton_direct_files -or $base.read_dir_calls -ne $test.read_dir_calls -or $base.traversal_profile.entries -ne $test.traversal_profile.entries -or $base.traversal_profile.waves -ne $test.traversal_profile.waves){throw 'R40 workload membership or identity accounting changed.'}
        $l=Get-R40Latency $base;$c=Get-R40Latency $test
        $pairs+= [pscustomobject]@{
            block=$i+1;order=$(if($i%2 -eq 0){'baseline-first'}else{'candidate-first'})
            baseline_ms=$base.total_ms;candidate_ms=$test.total_ms
            gain_pct=100.0*(1.0-$test.total_ms/[double]$base.total_ms)
            traversal_gain_pct=100.0*(1.0-$test.traversal_ms/[double]$base.traversal_ms)
            hardlink_gain_pct=100.0*(1.0-$test.hardlinks_ms/[double]$base.hardlinks_ms)
            metadata_gain_pct=100.0*(1.0-$test.metadata_ms/[double]$base.metadata_ms)
            baseline_latency=$l;candidate_latency=$c
            listing_mean_increase_pct=100.0*($c.listing_mean_ms/$l.listing_mean_ms-1.0)
            identity_mean_increase_pct=100.0*($c.identity_mean_ms/$l.identity_mean_ms-1.0)
            slow100_delta_pp=$c.listing_ge100_pct-$l.listing_ge100_pct
            slow500_delta_pp=$c.listing_ge500_pct-$l.listing_ge500_pct
            slow2000_delta_pp=$c.listing_ge2000_pct-$l.listing_ge2000_pct
        }
    }
    $med=[ordered]@{}
    foreach($k in @('gain_pct','traversal_gain_pct','hardlink_gain_pct','metadata_gain_pct','listing_mean_increase_pct','identity_mean_increase_pct','slow100_delta_pp','slow500_delta_pp','slow2000_delta_pp')){
        $med[$k]=Get-R40Median @($pairs | ForEach-Object {$_.$k})
    }
    $wins=@($pairs | Where-Object {$_.gain_pct -gt 0}).Count
    $baseMed=Get-R40Median @($pairs | ForEach-Object {$_.baseline_ms})
    $testMed=Get-R40Median @($pairs | ForEach-Object {$_.candidate_ms})
    # Provisional conservative review thresholds, NOT server-wide congestion measurements.
    $speed=$wins -ge 10 -and $med.gain_pct -ge 5 -and $med.metadata_gain_pct -gt 0 -and $med.traversal_gain_pct -ge 0 -and $med.hardlink_gain_pct -ge 0
    $pressure=$med.listing_mean_increase_pct -le 25 -and $med.identity_mean_increase_pct -le 25 -and $med.slow100_delta_pp -le 2 -and $med.slow500_delta_pp -le 1 -and $med.slow2000_delta_pp -le 0.2
    $fixtureVerified=$null -ne $fixture -and $fixture.verified -and $fixture.stages.Count -eq 4
    $gate=$speed -and $pressure -and $eligible -and $fixtureVerified
    $decision=if(-not $eligible){'RETRY_FREE_RUN_REQUIRED'}elseif(-not $fixtureVerified){'KEEP_4x2_FIXTURE_NOT_VERIFIED'}elseif($gate){'REVIEW_6x4_CANDIDATE'}elseif($speed -and -not $pressure){'KEEP_4x2_LATENCY_PRESSURE'}else{'KEEP_4x2_DEFAULT'}
    foreach($k in @($med.Keys)){$med[$k]=[Math]::Round($med[$k],2)}
    return [ordered]@{
        matched_blocks=$pairs;wins=$wins;baseline_median_ms=$baseMed;candidate_median_ms=$testMed;paired_median=$med
        overall_median_gain_pct=[Math]::Round(100.0*(1.0-$testMed/$baseMed),2)
        speed_gate=$speed;latency_pressure_gate=$pressure;owned_fixture_verified=$fixtureVerified;fixture=$fixture
        timing_adoption_eligible=$eligible;meets_review_gate=$gate;recommendation=$decision;automatic_rollout=$false;default='4x2'
        thresholds=[ordered]@{wins=10;paired_gain_pct=5;metadata_gain_positive=$true;both_stage_gains_nonnegative=$true;max_mean_listing_increase_pct=25;max_mean_identity_increase_pct=25;max_slow100_delta_pp=2;max_slow500_delta_pp=1;max_slow2000_delta_pp=0.2}
        latency_note='Client-side scan-local listing and identity timings are pressure proxies, not NAS-wide utilisation or network packet counts; no extra probes.'
    }
}
function R40-WorkerReviewSelfTest{
    $fixtureRows=@()
    $stages=@('01-initial-full','17-tuned-idle','18-tuned-weekly-fast','19-tuned-manual-full')
    $actions=@('full','idle','fast','full')
    for($i=0;$i -lt 4;$i++){
        $fixtureRows+=[pscustomobject]@{stage=$stages[$i];status='PASS';worker_profile=$(if($i -eq 0){'4x2'}else{'6x4'});action=$actions[$i];groups=2;members=4;fingerprint=('a'*64)}
    }
    $fixture=Get-R40WorkerFixture $fixtureRows
    $rows=@(foreach($mode in @(Get-R40WorkerSequence)){
        $test=$mode -eq 'r40-worker-tuned-idle';$tw=if($test){6}else{4}
        [pscustomobject]@{
            mode=$mode;traversal_workers=$tw;hardlink_workers=$(if($test){4}else{2});total_ms=$(if($test){90}else{100});traversal_ms=$(if($test){45}else{50});hardlinks_ms=$(if($test){40}else{45});metadata_ms=$(if($test){85}else{95})
            fingerprint=('a'*64);groups=2;members=4;new_hashes=0;directory_identity_errors=0;identity_reliability=[pscustomobject]@{unusable=0};pair_planned=0
            identity_candidate_files=12;identity_queries=10;shared_identity_hits=12;per_file_fallbacks=0;singleton_direct_files=0;read_dir_calls=100
            native_identity_total_ms=100;native_identity_max_ms=15;legacy_direct_cumulative_ms=0
            traversal_profile=[pscustomobject]@{entries=100;waves=2;chunk=2;workers=$tw;approx_pool_task_occupancy_pct=95;max_wave_ms=20;bin_upper_bounds_ms=@(1,5,20,100,500,2000,'unbounded');listing=[pscustomobject]@{count=100;bins=@(0,0,95,5,0,0,0);cumulative_ms=1000;max_ms=30}}
        }
    })
    $s=Compare-R40Workers $rows $fixture $true
    if(-not $s.meets_review_gate -or $s.wins -ne 12 -or $s.paired_median.gain_pct -ne 10 -or $s.matched_blocks[0].baseline_latency.listing_p95_exclusive_upper_ms -ne 20 -or $s.automatic_rollout){throw 'R40 clean review self-test failed.'}
    if((Compare-R40Workers $rows $fixture $false).meets_review_gate){throw 'R40 accepted recovered timings.'}
    foreach($r in @($rows | Where-Object {$_.mode -eq 'r40-worker-tuned-idle'})){$r.native_identity_total_ms=180}
    $s=Compare-R40Workers $rows $fixture $true
    if(-not $s.speed_gate -or $s.latency_pressure_gate -or $s.meets_review_gate -or $s.recommendation -ne 'KEEP_4x2_LATENCY_PRESSURE'){throw 'R40 latency pressure gate failed.'}
    $rows[1].fingerprint='changed';$rejected=$false
    try{[void](Compare-R40Workers $rows $fixture $true)}catch{$rejected=$true}
    if(-not $rejected){throw 'R40 accepted changed membership.'}
    $rows[1].fingerprint=('a'*64);$rows[1].traversal_profile.listing.bins=@(0,0,94,5,0,0,0)
    $rejected=$false;try{[void](Compare-R40Workers $rows $fixture $true)}catch{$rejected=$true}
    if(-not $rejected){throw 'R40 accepted invalid histogram totals.'}
    Write-Host 'R40 WORKER REVIEW SELFTEST PASS'
}

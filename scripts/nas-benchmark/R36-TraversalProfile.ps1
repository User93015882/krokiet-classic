# Compare eight balanced blocks; use existing R27 full-coverage histograms.
# Caller supplies Require. Nothing here accesses NAS data.
function Get-R36Median($items){
    $v=@($items | Sort-Object)
    Require ($v.Count -gt 0) 'R36 empty median.'
    $mid=[int][Math]::Floor($v.Count/2)
    if($v.Count%2){return [double]$v[$mid]}
    return ([double]$v[$mid-1]+[double]$v[$mid])/2.0
}
function Get-R36SlowPct($row){
    $h=$row.traversal_profile.listing
    Require ($h.count -gt 0 -and $h.bins.Count -eq 7) 'R36 listing evidence missing.'
    return (100.0*($h.bins[4]+$h.bins[5]+$h.bins[6])/[double]$h.count)
}
function Compare-R36Priority($rows){
    Require ($rows.Count -eq 24) 'R36 requires eight complete three-profile blocks.'
    $out=[ordered]@{}
    foreach($label in @('5x2','6x2')){
        $pairs=@()
        for($b=0;$b -lt 8;$b++){
            $block=@($rows[($b*3)..($b*3+2)])
            $base=@($block | Where-Object {$_.mode -eq 'r36-baseline-idle'})
            $test=@($block | Where-Object {$_.mode -eq "r36-$label-idle"})
            Require ($base.Count -eq 1 -and $test.Count -eq 1) 'R36 unexpected block composition.'
            $a=$base[0];$c=$test[0];$tw=[int]$label.Substring(0,1)
            Require ($a.traversal_workers -eq 4 -and $c.traversal_workers -eq $tw -and $a.hardlink_workers -eq 2 -and $c.hardlink_workers -eq 2) 'R36 effective worker isolation failed.'
            Require ($a.total_ms -gt 0 -and $a.traversal_ms -gt 0 -and $a.hardlinks_ms -gt 0 -and $c.total_ms -gt 0 -and $c.traversal_ms -gt 0 -and $c.hardlinks_ms -gt 0) 'R36 invalid timings.'
            Require ($a.fingerprint -ceq $c.fingerprint -and $a.groups -eq $c.groups -and $a.members -eq $c.members -and $a.read_dir_calls -eq $c.read_dir_calls -and $a.traversal_profile.entries -eq $c.traversal_profile.entries -and $a.identity_queries -eq $c.identity_queries -and $a.identity_candidate_files -eq $c.identity_candidate_files -and $a.shared_identity_hits -eq $c.shared_identity_hits -and $a.per_file_fallbacks -eq $c.per_file_fallbacks -and $a.singleton_direct_files -eq $c.singleton_direct_files -and $a.new_hashes -eq 0 -and $c.new_hashes -eq 0) 'R36 workload or identity accounting changed.'
            $slowA=Get-R36SlowPct $a;$slowC=Get-R36SlowPct $c
            $pairs+=[pscustomobject]@{block=$b+1;baseline_ms=$a.total_ms;candidate_ms=$c.total_ms;gain_pct=100.0*(1.0-$c.total_ms/[double]$a.total_ms);traversal_gain_pct=100.0*(1.0-$c.traversal_ms/[double]$a.traversal_ms);hardlink_gain_pct=100.0*(1.0-$c.hardlinks_ms/[double]$a.hardlinks_ms);baseline_slow_listing_pct=$slowA;candidate_slow_listing_pct=$slowC;slow_listing_delta_pp=$slowC-$slowA;baseline_mean_listing_ms=$a.traversal_profile.listing.cumulative_ms/$a.traversal_profile.listing.count;candidate_mean_listing_ms=$c.traversal_profile.listing.cumulative_ms/$c.traversal_profile.listing.count;baseline_occupancy_pct=$a.traversal_profile.approx_pool_task_occupancy_pct;candidate_occupancy_pct=$c.traversal_profile.approx_pool_task_occupancy_pct;baseline_max_listing_ms=$a.traversal_profile.listing.max_ms;candidate_max_listing_ms=$c.traversal_profile.listing.max_ms}
        }
        $wins=@($pairs | Where-Object {$_.gain_pct -gt 0}).Count
        $paired=Get-R36Median @($pairs | ForEach-Object {$_.gain_pct})
        $trav=Get-R36Median @($pairs | ForEach-Object {$_.traversal_gain_pct})
        $hard=Get-R36Median @($pairs | ForEach-Object {$_.hardlink_gain_pct})
        $slow=Get-R36Median @($pairs | ForEach-Object {$_.slow_listing_delta_pp})
        $baseMed=Get-R36Median @($pairs | ForEach-Object {$_.baseline_ms})
        $candMed=Get-R36Median @($pairs | ForEach-Object {$_.candidate_ms})
        $overall=100.0*(1.0-$candMed/$baseMed)
        $gate=$wins -ge 7 -and $paired -ge 5 -and $overall -ge 5 -and $trav -ge 8 -and $hard -ge -5 -and $slow -le 2
        $out[$label]=[pscustomobject]@{matched_blocks=$pairs;wins=$wins;baseline_median_ms=$baseMed;candidate_median_ms=$candMed;paired_median_gain_pct=[Math]::Round($paired,2);overall_median_gain_pct=[Math]::Round($overall,2);paired_median_traversal_gain_pct=[Math]::Round($trav,2);paired_median_hardlink_gain_pct=[Math]::Round($hard,2);median_slow_listing_delta_pp=[Math]::Round($slow,2);meets_review_gate=$gate;recommendation=$(if($gate){"REVIEW_${label}_CANDIDATE"}else{'KEEP_4x2_DEFAULT'});automatic_rollout=$false}
    }
    return [pscustomobject]@{profiles=[pscustomobject]$out;automatic_rollout=$false;default='4x2';identity_reuse_enabled=$false}
}
function R36-TraversalSelfTest{
    $rows=@()
    for($i=0;$i -lt 8;$i++){
        foreach($label in @('baseline','5x2','6x2')){
            $tw=if($label -eq 'baseline'){4}else{[int]$label.Substring(0,1)}
            $t=if($label -eq 'baseline'){100}elseif($label -eq '5x2'){90}else{101}
            $trav=$t-40
            $prof=[pscustomobject]@{entries=100;approx_pool_task_occupancy_pct=95;listing=[pscustomobject]@{count=10;bins=@(0,0,5,5,0,0,0);cumulative_ms=100;max_ms=20}}
            $rows+=[pscustomobject]@{mode="r36-$label-idle";traversal_workers=$tw;hardlink_workers=2;total_ms=$t;traversal_ms=$trav;hardlinks_ms=40;fingerprint='same';groups=3;members=6;read_dir_calls=10;traversal_profile=$prof;identity_queries=3;identity_candidate_files=8;shared_identity_hits=6;per_file_fallbacks=2;singleton_direct_files=2;new_hashes=0}
        }
    }
    $r=Compare-R36Priority $rows
    Require ($r.profiles.'5x2'.meets_review_gate -and -not $r.profiles.'6x2'.meets_review_gate -and -not $r.automatic_rollout) 'R36 review gate self-test failed.'
    $rows[1].fingerprint='changed'
    $failed=$false;try{[void](Compare-R36Priority $rows)}catch{$failed=$true}
    Require $failed 'R36 accepted mismatched membership.'
    Write-Host 'R36 traversal comparison self-test passed.'
}

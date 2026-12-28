# R31: require verified opt-in and complete logical/native/standard accounting.
function Read-R31Native([string]$engine,[string]$scope){
    $plans=[regex]::Matches($engine,'NAS_DIAG_R31 plan scope=(verified|scope|invalid|conflict) \(opt_in; independent_hardlinks; no_paths\)')
    $rows=[regex]::Matches($engine,'NAS_DIAG_R31 traversal dirs=(\d+) native_queries=(\d+) native_dirs=(\d+) standard_dirs=(\d+) query_errors=(\d+) unsupported=(\d+) blocked=(\d+) native_entries=(\d+) standard_entries=(\d+) native_files=(\d+) selected_files=(\d+) selected_dirs=(\d+) native_ns=(\d+) filter_ns=(\d+) \(independent_hardlinks; no_paths\)')
    Require ([regex]::Matches($engine,'NAS_DIAG_R31 plan ').Count -eq $plans.Count -and [regex]::Matches($engine,'NAS_DIAG_R31 traversal ').Count -eq $rows.Count) 'Malformed R31 evidence.'
    if($scope -eq 'absent'){
        Require ($plans.Count -eq 0 -and $rows.Count -eq 0) 'R31 ran without opt-in.'
        return [pscustomobject]@{scope='absent';native_enabled=$false}
    }
    Require ($plans.Count -eq 1 -and $plans[0].Groups[1].Value -ceq $scope) 'R31 missing, duplicate or incorrect scope.'
    if($scope -ne 'verified'){
        Require ($rows.Count -eq 0) 'R31 work escaped verified scope.'
        return [pscustomobject]@{scope=$scope;native_enabled=$false}
    }
    Require ($rows.Count -eq 1) 'R31 summary missing or duplicated.'
    $g=$rows[0].Groups
    $r=[ordered]@{scope=$scope;dirs=[long]$g[1].Value;native_queries=[long]$g[2].Value
        native_dirs=[long]$g[3].Value;standard_dirs=[long]$g[4].Value;query_errors=[long]$g[5].Value
        unsupported=[long]$g[6].Value;blocked=[long]$g[7].Value;native_entries=[long]$g[8].Value
        standard_entries=[long]$g[9].Value;native_files=[long]$g[10].Value;selected_files=[long]$g[11].Value
        selected_dirs=[long]$g[12].Value;native_ns=[long]$g[13].Value;filter_ns=[long]$g[14].Value}
    Require ($r.dirs -gt 0 -and $r.dirs -eq $r.native_dirs+$r.standard_dirs) 'R31 logical directory accounting differs.'
    Require ($r.native_queries -eq $r.native_dirs+$r.query_errors+$r.unsupported) 'R31 native query accounting differs.'
    Require ($r.standard_dirs -eq $r.query_errors+$r.unsupported+$r.blocked) 'R31 fallback accounting differs.'
    Require ($r.native_files -le $r.native_entries -and $r.selected_files -le $r.native_files -and $r.selected_dirs -le $r.native_entries-$r.native_files) 'R31 selected entry accounting differs.'
    Require ($r.native_dirs -gt 0 -or ($r.native_entries -eq 0 -and $r.native_files -eq 0 -and $r.selected_files -eq 0 -and $r.selected_dirs -eq 0)) 'R31 emitted native files without a native directory.'
    $r['native_enabled']=($r.native_dirs -gt 0)
    $r['coverage_pct']=100.0*$r.native_dirs/[double]$r.dirs
    return [pscustomobject]$r
}
function Compare-R31Pairs($pairs){
    Require ($pairs.Count -eq 6) 'R31 requires six matched pairs.'
    $g=@($pairs | ForEach-Object {$_.gain_pct} | Sort-Object)
    $t=@($pairs | ForEach-Object {$_.traversal_gain_pct} | Sort-Object)
    $coverage=($pairs | Measure-Object -Property coverage_pct -Minimum).Minimum
    $wins=@($g | Where-Object {$_ -gt 0}).Count
    $median=($g[2]+$g[3])/2.0;$stageMedian=($t[2]+$t[3])/2.0
    return [ordered]@{wins=$wins;paired_median_gain_pct=[Math]::Round($median,2);paired_median_traversal_gain_pct=[Math]::Round($stageMedian,2);minimum_coverage_pct=[Math]::Round($coverage,2);meets_review_gate=($wins -ge 5 -and $median -ge 5 -and $stageMedian -gt 0 -and $coverage -ge 95)}
}
function R31-NativeSelfTest{
    $plan='NAS_DIAG_R31 plan scope=verified (opt_in; independent_hardlinks; no_paths)'
    $summary='NAS_DIAG_R31 traversal dirs=7 native_queries=6 native_dirs=5 standard_dirs=2 query_errors=1 unsupported=0 blocked=1 native_entries=10 standard_entries=4 native_files=7 selected_files=5 selected_dirs=3 native_ns=123 filter_ns=45 (independent_hardlinks; no_paths)'
    $ok=$plan+"`n"+$summary
    $row=Read-R31Native $ok 'verified'
    Require ($row.native_dirs -eq 5 -and $row.standard_dirs -eq 2 -and $row.native_enabled) 'R31 parser valid evidence failed.'
    $allFallback=$plan+"`nNAS_DIAG_R31 traversal dirs=3 native_queries=1 native_dirs=0 standard_dirs=3 query_errors=1 unsupported=0 blocked=2 native_entries=0 standard_entries=7 native_files=0 selected_files=0 selected_dirs=0 native_ns=11 filter_ns=0 (independent_hardlinks; no_paths)"
    Require (-not (Read-R31Native $allFallback 'verified').native_enabled) 'R31 all-fallback wrongly enabled native traversal.'
    foreach($scope in @('scope','invalid','conflict')){
        $r=Read-R31Native "NAS_DIAG_R31 plan scope=$scope (opt_in; independent_hardlinks; no_paths)" $scope
        Require ($r.scope -eq $scope -and -not $r.native_enabled) 'R31 scope refusal parser failed.'
    }
    $negative=@(
        [pscustomobject]@{name='missing summary';evidence=$plan}
        [pscustomobject]@{name='bad directory count';evidence=$ok.Replace('dirs=7','dirs=8')}
        [pscustomobject]@{name='bad query count';evidence=$ok.Replace('native_queries=6','native_queries=5')}
        [pscustomobject]@{name='bad fallback count';evidence=$ok.Replace('blocked=1','blocked=0')}
        [pscustomobject]@{name='bad selection';evidence=$ok.Replace('selected_files=5','selected_files=9')}
        [pscustomobject]@{name='duplicate summary';evidence=($ok+"`n"+$summary)}
    )
    Require ($negative.Count -eq 6) 'R31 negative fixture count differs.'
    foreach($fixture in $negative){
        Require ($fixture.evidence -is [string] -and $fixture.evidence -cne $ok) "Malformed negative fixture: $($fixture.name)"
        $refused=$false
        try{[void](Read-R31Native $fixture.evidence 'verified')}catch{$refused=$true}
        Require $refused "R31 invalid evidence accepted: $($fixture.name)"
    }
    $pairs=@(1..6 | ForEach-Object {[pscustomobject]@{gain_pct=10.0;traversal_gain_pct=15.0;coverage_pct=100.0}})
    Require ((Compare-R31Pairs $pairs).meets_review_gate) 'R31 gate rejected six clear wins.'
    $pairs[0].coverage_pct=90.0
    Require (-not (Compare-R31Pairs $pairs).meets_review_gate) 'R31 gate accepted low native coverage.'
    $pairs[0].coverage_pct=100.0;$pairs[0].gain_pct=-1.0;$pairs[1].gain_pct=-1.0
    Require (-not (Compare-R31Pairs $pairs).meets_review_gate) 'R31 gate accepted only four wins.'
    [void](Read-R31Native '' 'absent')
    Write-Host 'R31 native parser and review gate self-tests passed.'
}

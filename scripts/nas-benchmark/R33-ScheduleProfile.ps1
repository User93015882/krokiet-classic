# R33: require full fresh-stage accounting and no skipped identity work.
function Read-R33Schedule([string]$engine,[string]$scope){
    $plans=[regex]::Matches($engine,'NAS_DIAG_R33 plan scope=(verified|scope|invalid|conflict|capacity_or_input) candidates=(\d+) dirs=(\d+) singletons=(\d+) workers=(\d+) \(fresh_stage; no_paths\)')
    $rows=[regex]::Matches($engine,'NAS_DIAG_R33 evidence candidates=(\d+) planned_dirs=(\d+) planned_singletons=(\d+) dir_queries=(\d+) dir_errors=(\d+) singleton_queries=(\d+) singleton_errors=(\d+) dir_uses=(\d+) singleton_uses=(\d+) lazy_dir_queries=(\d+) extra_direct_calls=(\d+) plan_ns=(\d+) prefetch_wall_ns=(\d+) dir_ns=(\d+) singleton_ns=(\d+) \(fresh_stage; no_paths\)')
    Require ([regex]::Matches($engine,'NAS_DIAG_R33 plan ').Count -eq $plans.Count -and [regex]::Matches($engine,'NAS_DIAG_R33 evidence ').Count -eq $rows.Count) 'Malformed R33 evidence.'
    if($scope -eq 'absent'){
        Require ($plans.Count -eq 0 -and $rows.Count -eq 0) 'R33 ran without opt-in.'
        return [pscustomobject]@{scope='absent';scheduled=$false}
    }
    Require ($plans.Count -eq 1 -and $plans[0].Groups[1].Value -ceq $scope) 'R33 scope missing or incorrect.'
    $plan=$plans[0].Groups
    if($scope -ne 'verified'){
        Require ($rows.Count -eq 0 -and $plan[2].Value -eq '0' -and $plan[3].Value -eq '0' -and $plan[4].Value -eq '0') 'R33 work escaped verified scope.'
        return [pscustomobject]@{scope=$scope;scheduled=$false}
    }
    Require ($rows.Count -eq 1 -and $plan[5].Value -eq '2') 'R33 summary or fixed two-worker pool missing.'
    $names=@('candidates','planned_dirs','planned_singletons','dir_queries','dir_errors','singleton_queries','singleton_errors','dir_uses','singleton_uses','lazy_dir_queries','extra_direct_calls','plan_ns','prefetch_wall_ns','dir_ns','singleton_ns')
    $r=[ordered]@{scope=$scope;scheduled=$true;workers=2}
    for($i=0;$i -lt $names.Count;$i++){$r[$names[$i]]=[long]$rows[0].Groups[$i+1].Value}
    Require ($r.candidates -eq [long]$plan[2].Value -and $r.planned_dirs -eq [long]$plan[3].Value -and $r.planned_singletons -eq [long]$plan[4].Value) 'R33 plan and evidence disagree.'
    Require ($r.candidates -gt 0 -and $r.candidates -le 200000 -and $r.candidates -ge 2*$r.planned_dirs+$r.planned_singletons) 'R33 invalid candidate cardinality.'
    Require ($r.dir_queries -eq $r.planned_dirs -and $r.singleton_queries -eq $r.planned_singletons) 'R33 omitted or duplicated scheduled work.'
    Require ($r.dir_errors -le $r.dir_queries -and $r.singleton_errors -le $r.singleton_queries) 'R33 impossible error count.'
    Require ($r.dir_uses+$r.singleton_uses -eq $r.candidates -and $r.singleton_uses -eq $r.planned_singletons -and $r.lazy_dir_queries -eq 0 -and $r.extra_direct_calls -le $r.dir_uses) 'R33 incomplete candidate coverage or unexpected lazy query.'
    return [pscustomobject]$r
}
function Assert-R33Identity($r,[long]$candidates,[long]$queries,[long]$errors,[long]$hits,[long]$fallbacks,[long]$singletons){
    Require ($r.scheduled -and $r.candidates -eq $candidates -and $r.dir_queries -eq $queries -and $r.dir_errors -eq $errors -and $r.singleton_queries -eq $singletons -and $r.extra_direct_calls+$singletons -eq $fallbacks -and $r.dir_uses-$r.extra_direct_calls -eq $hits) 'R33 disagrees with independent identity accounting.'
}
function Read-R33Owned([string]$stdout){
    $p=[regex]::Matches($stdout,'(?m)R33_OWNED_SMB_PARITY candidates=9 survivors=8 dirs=3 singletons=2 unknowns=4\r?$')
    Require ($p.Count -eq 1 -and [regex]::Matches($stdout,'(?m)^R33_OWNED_SMB_CLEANUP_PASS\r?$').Count -eq 1) 'R33 owned SMB exact parity or cleanup proof missing.'
    Require ($stdout -match 'test result: ok\. 1 passed; 0 failed;') 'R33 owned SMB did not execute exactly one test.'
    return [pscustomobject]@{candidates=9;survivors=8;dirs=3;singletons=2;unknowns=4;parity=$true;cleanup='PASS'}
}
function Compare-R33Pairs($pairs){
    Require ($pairs.Count -eq 6) 'R33 requires six matched pairs.'
    $g=@($pairs | ForEach-Object {$_.gain_pct} | Sort-Object)
    $h=@($pairs | ForEach-Object {$_.hardlink_gain_pct} | Sort-Object)
    $wins=@($g | Where-Object {$_ -gt 0}).Count
    $median=($g[2]+$g[3])/2.0;$stage=($h[2]+$h[3])/2.0
    return [ordered]@{wins=$wins;paired_median_gain_pct=[Math]::Round($median,2);paired_median_hardlink_gain_pct=[Math]::Round($stage,2);meets_review_gate=($wins -ge 5 -and $median -ge 5 -and $stage -gt 0)}
}
function R33-ScheduleSelfTest{
    $plan='NAS_DIAG_R33 plan scope=verified candidates=9 dirs=3 singletons=2 workers=2 (fresh_stage; no_paths)'
    $line='NAS_DIAG_R33 evidence candidates=9 planned_dirs=3 planned_singletons=2 dir_queries=3 dir_errors=1 singleton_queries=2 singleton_errors=1 dir_uses=7 singleton_uses=2 lazy_dir_queries=0 extra_direct_calls=3 plan_ns=12 prefetch_wall_ns=1000 dir_ns=1200 singleton_ns=200 (fresh_stage; no_paths)'
    $ok=$plan+"`n"+$line
    $r=Read-R33Schedule $ok 'verified'
    Assert-R33Identity $r 9 3 1 4 5 2
    $negative=@(
        [pscustomobject]@{name='missing summary';evidence=$plan}
        [pscustomobject]@{name='inconsistent candidates';evidence=$ok.Replace('candidates=9 planned_dirs','candidates=10 planned_dirs')}
        [pscustomobject]@{name='duplicate work';evidence=$ok.Replace('dir_queries=3','dir_queries=4')}
        [pscustomobject]@{name='omitted use';evidence=$ok.Replace('dir_uses=7','dir_uses=6')}
        [pscustomobject]@{name='lazy query';evidence=$ok.Replace('lazy_dir_queries=0','lazy_dir_queries=1')}
        [pscustomobject]@{name='worker mismatch';evidence=$ok.Replace('workers=2','workers=3')}
        [pscustomobject]@{name='duplicate summary';evidence=($ok+"`n"+$line)}
    )
    Require ($negative.Count -eq 7) 'R33 negative fixture count differs.'
    foreach($f in $negative){
        Require ($f.evidence -is [string] -and $f.evidence -cne $ok) 'R33 invalid synthetic fixture.'
        $bad=$false;try{[void](Read-R33Schedule $f.evidence 'verified')}catch{$bad=$true}
        Require $bad "R33 invalid evidence accepted: $($f.name)"
    }
    $bad=$false;try{Assert-R33Identity $r 9 2 1 4 5 2}catch{$bad=$true}
    Require $bad 'R33 identity mismatch accepted.'
    foreach($scope in @('scope','invalid','conflict','capacity_or_input')){
        [void](Read-R33Schedule "NAS_DIAG_R33 plan scope=$scope candidates=0 dirs=0 singletons=0 workers=2 (fresh_stage; no_paths)" $scope)
    }
    [void](Read-R33Schedule '' 'absent')
    $owned="test r33_owned_smb_schedule ... R33_OWNED_SMB_PARITY candidates=9 survivors=8 dirs=3 singletons=2 unknowns=4`nR33_OWNED_SMB_CLEANUP_PASS`nok`ntest result: ok. 1 passed; 0 failed;"
    Require ((Read-R33Owned $owned).parity) 'R33 owned proof parser failed.'
    $bad=$false;try{[void](Read-R33Owned ($owned.Replace('survivors=8','survivors=9')))}catch{$bad=$true}
    Require $bad 'R33 incorrect fixture membership accepted.'
    $pairs=@(1..6 | ForEach-Object {[pscustomobject]@{gain_pct=10.0;hardlink_gain_pct=15.0}})
    Require ((Compare-R33Pairs $pairs).meets_review_gate) 'R33 review gate rejected six clear wins.'
    $pairs[0].gain_pct=-1;$pairs[1].gain_pct=-1
    Require (-not (Compare-R33Pairs $pairs).meets_review_gate) 'R33 review gate accepted four wins.'
    Write-Host 'R33 schedule evidence and review gate self-tests passed.'
}

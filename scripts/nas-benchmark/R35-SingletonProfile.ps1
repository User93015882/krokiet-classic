# R35 full-rights singleton experiment, independent audit and exact accounting.
function Read-R35Singleton([string]$engine,[string]$profile,[string]$scope){
    $plans=[regex]::Matches($engine,'NAS_DIAG_R35 plan profile=(baseline|exact|audit|invalid) scope=(verified|scope|invalid|conflict) workers=(\d+) exact_mask=0x00120089 reduced_authority=false \(fresh_singleton; no_paths\)')
    $s=[regex]::Matches($engine,'NAS_DIAG_R35 singleton files=(\d+) unknown=(\d+) exact_used=(\d+) fallback=(\d+) exact_first=(\d+) reduced_used=0 \(fresh_singleton; no_paths\)')
    $t=[regex]::Matches($engine,'NAS_DIAG_R35 timing method=(legacy|exact|narrow|attrs) calls=(\d+) total_ns=(\d+) max_ns=(\d+) \(no_paths\)')
    $c=[regex]::Matches($engine,'NAS_DIAG_R35 comparison method=(exact|narrow|attrs) matches=(\d+) mismatch=(\d+) both_unknown=(\d+) ref_unknown_candidate_known=(\d+) \(shadow_only; no_paths\)')
    Require ([regex]::Matches($engine,'NAS_DIAG_R35 ').Count -eq $plans.Count+$s.Count+$t.Count+$c.Count) 'Malformed R35 evidence.'
    if($scope -eq 'absent'){
        Require ($plans.Count+$s.Count+$t.Count+$c.Count -eq 0) 'R35 ran without opt-in.'
        return [pscustomobject]@{scope='absent';profile='default';active=$false}
    }
    Require ($plans.Count -eq 1 -and $plans[0].Groups[1].Value -ceq $profile -and $plans[0].Groups[2].Value -ceq $scope) 'R35 profile or scope differs.'
    if($scope -ne 'verified'){
        Require ($s.Count+$t.Count+$c.Count -eq 0) 'R35 performed work outside scope.'
        return [pscustomobject]@{scope=$scope;profile=$profile;active=$false}
    }
    Require ($s.Count -eq 1 -and $t.Count -eq 4 -and $c.Count -eq 3 -and $plans[0].Groups[3].Value -eq '2') 'R35 singleton coverage missing.'
    $keys=@('files','unknown','exact_used','fallback','exact_first')
    $v=[ordered]@{}
    for($i=0;$i -lt $keys.Count;$i++){$v[$keys[$i]]=[long]$s[0].Groups[$i+1].Value}
    Require ($v.unknown -le $v.files -and $v.exact_used -le $v.files -and $v.fallback -le $v.files) 'R35 impossible singleton counts.'
    $timing=[ordered]@{};$compare=[ordered]@{}
    foreach($m in $t){
        $k=$m.Groups[1].Value
        Require (-not $timing.Contains($k)) 'Duplicate R35 timing method.'
        $timing[$k]=[pscustomobject]@{calls=[long]$m.Groups[2].Value;total_ns=[long]$m.Groups[3].Value;max_ns=[long]$m.Groups[4].Value}
        Require ($timing[$k].max_ns -le $timing[$k].total_ns -and ($timing[$k].calls -gt 0 -or $timing[$k].total_ns -eq 0)) 'R35 impossible timing.'
    }
    foreach($m in $c){
        $k=$m.Groups[1].Value
        Require (-not $compare.Contains($k)) 'Duplicate R35 comparison method.'
        $compare[$k]=[pscustomobject]@{matches=[long]$m.Groups[2].Value;mismatch=[long]$m.Groups[3].Value;both_unknown=[long]$m.Groups[4].Value;ref_unknown_candidate_known=[long]$m.Groups[5].Value}
        $x=$compare[$k];$expected=if($profile -eq 'audit'){$v.files}else{0}
        Require ($x.matches+$x.mismatch+$x.both_unknown+$x.ref_unknown_candidate_known -eq $expected) 'Incomplete R35 comparison accounting.'
    }
    switch($profile){
        'baseline'{Require ($timing.legacy.calls -eq $v.files -and $timing.exact.calls+$timing.narrow.calls+$timing.attrs.calls+$v.exact_used+$v.fallback+$v.exact_first -eq 0) 'R35 baseline changed ordinary lookup.'}
        'exact'{Require ($timing.exact.calls -eq $v.files -and $v.exact_used+$v.fallback -eq $v.files -and $timing.legacy.calls -eq $v.fallback -and $v.unknown -le $v.fallback -and $timing.narrow.calls+$timing.attrs.calls+$v.exact_first -eq 0) 'R35 exact candidate or fallback accounting differs.'}
        'audit'{
            Require ($v.exact_used+$v.fallback -eq 0 -and $v.exact_first -eq [long][Math]::Floor($v.files/2.0)) 'R35 audit influenced results or order.'
            foreach($k in @('legacy','exact','narrow','attrs')){Require ($timing[$k].calls -eq $v.files) 'R35 audit coverage incomplete.'}
            foreach($k in @('exact','narrow','attrs')){Require ($compare[$k].both_unknown+$compare[$k].ref_unknown_candidate_known -eq $v.unknown) 'R35 audit reference unknown count differs.'}
        }
    }
    return [pscustomobject]@{scope=$scope;profile=$profile;active=$true;singleton=[pscustomobject]$v;timing=[pscustomobject]$timing;comparison=[pscustomobject]$compare;reduced_used_for_results=$false}
}
function Assert-R35Accounting($r,[long]$singletons,[long]$unusable){
    Require ($r.active -and $r.singleton.files -eq $singletons -and $r.singleton.unknown -le $unusable) 'R35 disagrees with established singleton accounting.'
}
function Read-R35Local([string]$stdout){
    $r=Read-R35Owned ($stdout.Replace('R35_LOCAL_ACCESS','R35_OWNED_SMB_PARITY'))
    Require ($r.rd_denied -and $r.sharing_denied) 'R35 local read or sharing denial not verified.'
    return $r
}
function Read-R35Owned([string]$stdout){
    $p=[regex]::Matches($stdout,'R35_OWNED_SMB_PARITY rd_denied=(true|false) rea_denied=(true|false) reduced_known=(true|false) reparse=(true|false) sharing_denied=(true|false) exact_parity=true cleanup=PASS')
    Require ($p.Count -eq 1 -and $stdout -match 'test result: ok\. 1 passed; 0 failed;') 'R35 owned SMB access proof or cleanup missing.'
    $r=$p[0]
    return [pscustomobject]@{rd_denied=$r.Groups[1].Value -eq 'true';rea_denied=$r.Groups[2].Value -eq 'true';reduced_known=$r.Groups[3].Value -eq 'true';reparse=$r.Groups[4].Value -eq 'true';sharing_denied=$r.Groups[5].Value -eq 'true';exact_parity=$true;cleanup='PASS'}
}
function Get-R35SyntheticEvidence {
    return "NAS_DIAG_R35 plan profile=baseline scope=verified workers=2 exact_mask=0x00120089 reduced_authority=false (fresh_singleton; no_paths)`nNAS_DIAG_R35 singleton files=1 unknown=0 exact_used=0 fallback=0 exact_first=0 reduced_used=0 (fresh_singleton; no_paths)`nNAS_DIAG_R35 timing method=legacy calls=1 total_ns=20 max_ns=20 (no_paths)`nNAS_DIAG_R35 timing method=exact calls=0 total_ns=0 max_ns=0 (no_paths)`nNAS_DIAG_R35 timing method=narrow calls=0 total_ns=0 max_ns=0 (no_paths)`nNAS_DIAG_R35 timing method=attrs calls=0 total_ns=0 max_ns=0 (no_paths)`nNAS_DIAG_R35 comparison method=exact matches=0 mismatch=0 both_unknown=0 ref_unknown_candidate_known=0 (shadow_only; no_paths)`nNAS_DIAG_R35 comparison method=narrow matches=0 mismatch=0 both_unknown=0 ref_unknown_candidate_known=0 (shadow_only; no_paths)`nNAS_DIAG_R35 comparison method=attrs matches=0 mismatch=0 both_unknown=0 ref_unknown_candidate_known=0 (shadow_only; no_paths)"
}
function Compare-R35Priority($rows,$owned){
    Require ($rows.Count -eq 24) 'R35 requires all eight matched blocks.'
    $pairs=@();$auditRows=@()
    for($b=0;$b -lt 8;$b++){
        $block=@($rows[($b*3)..($b*3+2)])
        $base=@($block | Where-Object {$_.mode -eq 'r35-baseline-idle'})
        $exact=@($block | Where-Object {$_.mode -eq 'r35-exact-idle'})
        $audit=@($block | Where-Object {$_.mode -eq 'r35-audit-idle'})
        Require ($base.Count -eq 1 -and $exact.Count -eq 1 -and $audit.Count -eq 1) 'R35 matched block shape differs.'
        $a=$base[0];$e=$exact[0];$u=$audit[0]
        Require ($a.total_ms -gt 0 -and $a.hardlinks_ms -gt 0 -and $a.singleton_profile.singleton.files -gt 0 -and $e.singleton_profile.singleton.files -eq $a.singleton_profile.singleton.files -and $u.singleton_profile.singleton.files -eq $a.singleton_profile.singleton.files) 'R35 matched coverage differs.'
        $pairs+=[pscustomobject]@{block=$b+1;baseline_ms=$a.total_ms;exact_ms=$e.total_ms;gain_pct=100.0*(1.0-$e.total_ms/[double]$a.total_ms);hardlink_gain_pct=100.0*(1.0-$e.hardlinks_ms/[double]$a.hardlinks_ms);fallback=$e.singleton_profile.singleton.fallback}
        $auditRows+=$u.singleton_profile
    }
    $g=@($pairs | ForEach-Object {$_.gain_pct} | Sort-Object);$h=@($pairs | ForEach-Object {$_.hardlink_gain_pct} | Sort-Object)
    $wins=@($g | Where-Object {$_ -gt 0}).Count
    $median=($g[3]+$g[4])/2.0;$hard=($h[3]+$h[4])/2.0
    $fallback=($pairs | Measure-Object -Property fallback -Sum).Sum
    $methods=[ordered]@{}
    foreach($k in @('exact','narrow','attrs')){
        $calls=0L;$matches=0L;$mismatch=0L;$unknown=0L;$denied=0L;$legacyNs=0L;$candidateNs=0L
        foreach($u in $auditRows){
            $calls+=$u.timing.$k.calls;$matches+=$u.comparison.$k.matches;$mismatch+=$u.comparison.$k.mismatch;$unknown+=$u.comparison.$k.both_unknown;$denied+=$u.comparison.$k.ref_unknown_candidate_known;$legacyNs+=$u.timing.legacy.total_ns;$candidateNs+=$u.timing.$k.total_ns
        }
        Require ($legacyNs -gt 0) 'R35 audit lacks ordinary timing.'
        $methods[$k]=[pscustomobject]@{calls=$calls;matches=$matches;mismatch=$mismatch;both_unknown=$unknown;reference_unknown_candidate_known=$denied;legacy_ns=$legacyNs;candidate_ns=$candidateNs;api_gain_pct=[Math]::Round(100.0*(1.0-$candidateNs/[double]$legacyNs),2)}
    }
    $baseTimes=@($pairs | ForEach-Object {$_.baseline_ms} | Sort-Object);$exactTimes=@($pairs | ForEach-Object {$_.exact_ms} | Sort-Object)
    $overall=100.0*(1.0-($exactTimes[3]+$exactTimes[4])/[double]($baseTimes[3]+$baseTimes[4]))
    $permissionVerified=$owned.rd_denied -and $owned.rea_denied -and $owned.sharing_denied -and $owned.reparse -and $owned.exact_parity
    $gate=$wins -ge 7 -and $median -ge 5 -and $overall -ge 5 -and $hard -gt 0 -and $fallback -eq 0 -and $methods.exact.mismatch -eq 0 -and $methods.exact.reference_unknown_candidate_known -eq 0 -and $methods.exact.both_unknown -eq 0 -and $permissionVerified
    return [pscustomobject]@{matched_blocks=$pairs;wins=$wins;paired_median_gain_pct=[Math]::Round($median,2);overall_median_gain_pct=[Math]::Round($overall,2);paired_median_hardlink_gain_pct=[Math]::Round($hard,2);fallback=$fallback;audit=[pscustomobject]$methods;owned_permission_gate=$permissionVerified;meets_review_gate=$gate;recommendation=$(if($gate){'REVIEW_FULL_RIGHTS_EXACT_CANDIDATE'}else{'KEEP_ORDINARY_FILE_OPEN'});reduced_rights_authority=$false;automatic_rollout=$false}
}
function R35-SingletonSelfTest{
    $e=Get-R35SyntheticEvidence
    $r=Read-R35Singleton $e 'baseline' 'verified';Assert-R35Accounting $r 1 0
    $badCases=[ordered]@{
        wrong_mask=$e.Replace('exact_mask=0x00120089','exact_mask=0x80')
        reduced_authority=$e.Replace('reduced_used=0','reduced_used=1')
        missing_call=$e.Replace('method=legacy calls=1','method=legacy calls=0')
        duplicate_record=($e+"`n"+$e)
    }
    foreach($name in $badCases.Keys){
        $bad=$badCases[$name]
        $failed=$false;try{[void](Read-R35Singleton $bad 'baseline' 'verified')}catch{$failed=$true};Require $failed "R35 accepted corrupt evidence: $name."
    }
    $a=$e.Replace('profile=baseline','profile=exact').Replace('exact_used=0','exact_used=1').Replace('method=legacy calls=1 total_ns=20 max_ns=20','method=legacy calls=0 total_ns=0 max_ns=0').Replace('method=exact calls=0 total_ns=0 max_ns=0','method=exact calls=1 total_ns=10 max_ns=10')
    Require ((Read-R35Singleton $a 'exact' 'verified').singleton.exact_used -eq 1) 'R35 exact positive self-test failed.'
    $owned="R35_OWNED_SMB_PARITY rd_denied=true rea_denied=false reduced_known=true reparse=false sharing_denied=true exact_parity=true cleanup=PASS`ntest result: ok. 1 passed; 0 failed;"
    Require ((Read-R35Owned $owned).reduced_known) 'R35 ownership parser failed.'
    $reference=$e.Replace('profile=baseline','profile=audit').Replace('method=exact calls=0 total_ns=0 max_ns=0','method=exact calls=1 total_ns=10 max_ns=10').Replace('method=narrow calls=0 total_ns=0 max_ns=0','method=narrow calls=1 total_ns=5 max_ns=5').Replace('method=attrs calls=0 total_ns=0 max_ns=0','method=attrs calls=1 total_ns=3 max_ns=3').Replace('matches=0 mismatch=0 both_unknown=0 ref_unknown_candidate_known=0','matches=1 mismatch=0 both_unknown=0 ref_unknown_candidate_known=0')
    $audit=Read-R35Singleton $reference 'audit' 'verified'
    $exact=Read-R35Singleton $a 'exact' 'verified'
    $rows=@()
    for($i=0;$i -lt 8;$i++){
        $rows+=@([pscustomobject]@{mode='r35-baseline-idle';total_ms=100;hardlinks_ms=50;singleton_profile=$r},[pscustomobject]@{mode='r35-exact-idle';total_ms=90;hardlinks_ms=40;singleton_profile=$exact},[pscustomobject]@{mode='r35-audit-idle';total_ms=110;hardlinks_ms=60;singleton_profile=$audit})
    }
    # $r is the original baseline object; all eight blocks must have full coverage.
    $proof=[pscustomobject]@{rd_denied=$true;rea_denied=$true;sharing_denied=$true;reparse=$true;exact_parity=$true}
    Require ((Compare-R35Priority $rows $proof).meets_review_gate) 'R35 eight clear wins refused.'
    $proof.rea_denied=$false
    Require (-not (Compare-R35Priority $rows $proof).meets_review_gate) 'R35 unverified NAS ACL accepted.'
    Write-Host 'R35 singleton and advisory parser self-tests passed.'
}

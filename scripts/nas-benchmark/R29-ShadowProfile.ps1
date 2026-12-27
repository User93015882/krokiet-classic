# Parse aggregate-only R29 evidence. Never mistake a fallback for a validated match.
function Read-R29Shadow([string]$engine,[string]$scope){
    $plans=[regex]::Matches($engine,'NAS_DIAG_R29 plan scope=(verified|scope|invalid|conflict) dirs=(\d+) candidates=(\d+) \(shadow_only; no_paths\)')
    $rows=[regex]::Matches($engine,'NAS_DIAG_R29 directory status=(match|fallback) expected=(\d+) matched=(\d+) mismatched=(\d+) missing=(\d+) \(shadow_only; no_paths\)')
    $allPlans=[regex]::Matches($engine,'NAS_DIAG_R29 plan ').Count
    $allRows=[regex]::Matches($engine,'NAS_DIAG_R29 directory ').Count
    Require ($allPlans -eq $plans.Count -and $allRows -eq $rows.Count) 'Malformed R29 evidence.'
    if($scope -eq 'absent'){
        Require ($plans.Count -eq 0 -and $rows.Count -eq 0) 'R29 ran without opt-in.'
        return [pscustomobject]@{scope='absent';dirs=0;candidates=0;matched=0;mismatched=0;missing=0;fallback_dirs=0;all_match=$false}
    }
    Require ($plans.Count -eq 1) 'R29 plan missing or duplicated.'
    $plan=$plans[0]
    Require ($plan.Groups[1].Value -ceq $scope) 'Unexpected R29 scope.'
    $dirs=[long]$plan.Groups[2].Value;$candidates=[long]$plan.Groups[3].Value
    if($scope -ne 'verified'){
        Require ($dirs -eq 0 -and $candidates -eq 0 -and $rows.Count -eq 0) 'R29 work escaped verified scope.'
        return [pscustomobject]@{scope=$scope;dirs=0;candidates=0;matched=0;mismatched=0;missing=0;fallback_dirs=0;all_match=$false}
    }
    Require ($dirs -gt 0 -and $rows.Count -eq $dirs) 'R29 planned directory coverage incomplete.'
    [long]$expected=0;[long]$matched=0;[long]$mismatched=0;[long]$missing=0;[long]$fallback=0
    foreach($row in $rows){
        $e=[long]$row.Groups[2].Value;$a=[long]$row.Groups[3].Value
        $b=[long]$row.Groups[4].Value;$c=[long]$row.Groups[5].Value
        Require ($e -ge 2 -and $e -eq $a+$b+$c) 'R29 directory candidate accounting differs.'
        $ok=($row.Groups[1].Value -eq 'match')
        Require ($ok -eq ($a -eq $e -and $b -eq 0 -and $c -eq 0)) 'R29 directory status disagrees with counts.'
        if(-not $ok){$fallback++}
        $expected+=$e;$matched+=$a;$mismatched+=$b;$missing+=$c
    }
    Require ($expected -eq $candidates) 'R29 plan candidate coverage incomplete.'
    return [pscustomobject]@{scope=$scope;dirs=$dirs;candidates=$candidates;matched=$matched;mismatched=$mismatched;missing=$missing;fallback_dirs=$fallback;all_match=($fallback -eq 0)}
}
function R29-ShadowSelfTest{
    $plan='NAS_DIAG_R29 plan scope=verified dirs=1 candidates=2 (shadow_only; no_paths)'
    $pass=$plan+"`nNAS_DIAG_R29 directory status=match expected=2 matched=2 mismatched=0 missing=0 (shadow_only; no_paths)"
    $fail=$plan+"`nNAS_DIAG_R29 directory status=fallback expected=2 matched=0 mismatched=1 missing=1 (shadow_only; no_paths)"
    Require ((Read-R29Shadow $pass 'verified').all_match) 'R29 match parser failed.'
    $row=Read-R29Shadow $fail 'verified'
    Require (-not $row.all_match -and $row.fallback_dirs -eq 1 -and $row.missing -eq 1) 'R29 fallback parser failed.'
    foreach($scope in @('scope','invalid','conflict')){
        $row=Read-R29Shadow "NAS_DIAG_R29 plan scope=$scope dirs=0 candidates=0 (shadow_only; no_paths)" $scope
        Require ($row.dirs -eq 0 -and -not $row.all_match) 'R29 scope refusal parser failed.'
    }
    Require ((Read-R29Shadow '' 'absent').dirs -eq 0) 'R29 default parser failed.'
    foreach($bad in @($plan,($pass -replace 'matched=2','matched=1'),($pass+"`n"+$pass),($fail -replace 'status=fallback','status=match'))){
        $rejected=$false
        try{[void](Read-R29Shadow $bad 'verified')}catch{$rejected=$true}
        Require $rejected 'R29 malformed evidence accepted.'
    }
}

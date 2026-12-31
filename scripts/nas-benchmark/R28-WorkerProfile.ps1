# Exact R28 selection and effective pool validation. No filesystem or NAS writes.
# Caller supplies Require and OneMatch.
function Get-R28Workers([string]$profile){
    switch -CaseSensitive ($profile){
        '3x2' {return [pscustomobject]@{traversal=3;hardlinks=2;stage='traversal_ms'}}
        '4x3' {return [pscustomobject]@{traversal=4;hardlinks=3;stage='hardlinks_ms'}}
        '4x4' {return [pscustomobject]@{traversal=4;hardlinks=4;stage='hardlinks_ms'}}
        '5x2' {return [pscustomobject]@{traversal=5;hardlinks=2;stage='traversal_ms'}}
        '6x2' {return [pscustomobject]@{traversal=6;hardlinks=2;stage='traversal_ms'}}
        default {throw "Invalid R28 benchmark profile: $profile"}
    }
}
function Assert-R28Workers([string]$engine,[string]$profile,[string]$scope,[string]$reason,[int]$tw,[int]$hw){
    [void](OneMatch $engine "NAS_DIAG_R28 profile stage=traversal request=$profile scope=$scope count=$tw reason=$reason(?:\s|$)" 'R28 traversal selection')
    [void](OneMatch $engine "NAS_DIAG_R28 profile stage=hardlink request=$profile scope=$scope count=$hw reason=$reason(?:\s|$)" 'R28 hardlink selection')
    [void](OneMatch $engine "NAS_DIAG_V26C traversal_effective workers=$tw(?:\s|$)" 'R28 effective traversal pool')
    [void](OneMatch $engine "NAS_DIAG_V26C hardlink_effective workers=$hw(?:\s|$)" 'R28 effective hardlink pool')
}
function R28-WorkerSelfTest{
    $e=@'
NAS_DIAG_R28 profile stage=traversal request=4x3 scope=verified count=4 reason=verified
NAS_DIAG_R28 profile stage=hardlink request=4x3 scope=verified count=3 reason=verified
NAS_DIAG_V26C traversal_effective workers=4
NAS_DIAG_V26C hardlink_effective workers=3
'@
    Assert-R28Workers $e '4x3' 'verified' 'verified' 4 3
    foreach($bad in @($e.Replace('scope=verified','scope=fallback'),$e.Replace('count=3','count=4'),$e.Replace('hardlink_effective workers=3','hardlink_effective workers=2'),$e.Replace('request=4x3','request=4x4'),$e.Replace('reason=verified','reason=conflict'))){
        $failed=$false
        try{Assert-R28Workers $bad '4x3' 'verified' 'verified' 4 3}catch{$failed=$true}
        Require $failed 'R28 accepted incorrect or unexercised worker selection.'
    }
    foreach($label in @('3x2','4x3','4x4','5x2','6x2')){
        $counts=Get-R28Workers $label
        Require ("$($counts.traversal)x$($counts.hardlinks)" -ceq $label) 'R28 profile mapping failed.'
    }
    $failed=$false
    try{[void](Get-R28Workers '6x4')}catch{$failed=$true}
    Require $failed 'R28 parser accepted an unsupported profile.'
}

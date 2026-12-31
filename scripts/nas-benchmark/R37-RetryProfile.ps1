# Bounded whole-scan retry, never an identity substitute or a relaxed pass.
# A failure must have an exact aggregate count and one path-free record per ID.
function Read-R37IdentityEvidence([string]$engine,[long]$attempts,[long]$usable,[long]$unusable){
    if($attempts -lt 0 -or $usable -lt 0 -or $unusable -lt 0 -or $attempts -ne $usable+$unusable){throw 'R37 inconsistent identity totals.'}
    $markers=[regex]::Matches($engine,'NAS_DIAG_R37 identity_failure\b')
    $records=[regex]::Matches($engine,'(?m)NAS_DIAG_R37 identity_failure kind=(unknown|error|namespace) code=(-?\d+) source=(singleton|other) \(no_paths\)[ \t\r]*$')
    if($markers.Count -ne $unusable -or $records.Count -ne $unusable){throw 'R37 missing, duplicate or malformed identity failure evidence.'}
    $retryable=$unusable -gt 0 -and $unusable -le 8
    $failures=@(foreach($record in $records){
        $kind=$record.Groups[1].Value
        $code=[int]$record.Groups[2].Value
        if($kind -ne 'error' -and $code -ne 0){throw 'R37 invalid identity failure code.'}
        # Sharing/lock, network interruption and timeout. Unknown is allowed
        # a bounded verification retry, not presumed to be transient.
        $eligible=($kind -eq 'unknown' -or ($kind -eq 'error' -and $code -in @(32,33,54,59,64,121,1236,1237,1460)))
        if(-not $eligible){$retryable=$false}
        [pscustomobject]@{kind=$kind;code=$code;source=$record.Groups[3].Value;eligible=$eligible}
    })
    return [pscustomobject]@{attempts=$attempts;usable=$usable;unusable=$unusable;failures=$failures;retryable=$retryable}
}
function Get-R37RetryDecision($evidence,[int]$attempt,[int]$retriesStarted){
    if($attempt -lt 1 -or $attempt -gt 3 -or $retriesStarted -lt 0 -or $retriesStarted -gt 8){throw 'R37 invalid retry accounting.'}
    if($evidence.unusable -eq 0){return [pscustomobject]@{action='accept';delay_seconds=0;reason='all_identities_verified'}}
    if(-not $evidence.retryable){return [pscustomobject]@{action='stop';delay_seconds=0;reason='non_retryable_identity_evidence'}}
    if($attempt -ge 3 -or $retriesStarted -ge 8){return [pscustomobject]@{action='stop';delay_seconds=0;reason='retry_budget_exhausted'}}
    return [pscustomobject]@{action='retry';delay_seconds=$(if($attempt -eq 1){5}else{15});reason='bounded_identity_recheck'}
}
function R37-RetrySelfTest{
    $a='NAS_DIAG_R37 identity_failure kind=unknown code=0 source=other (no_paths)'
    $b='NAS_DIAG_R37 identity_failure kind=error code=64 source=singleton (no_paths)'
    $ok=Read-R37IdentityEvidence '' 10 10 0
    if((Get-R37RetryDecision $ok 1 0).action -ne 'accept'){throw 'R37 clean decision failed.'}
    $bad=Read-R37IdentityEvidence "$a`n$b" 10 8 2
    if(-not $bad.retryable -or (Get-R37RetryDecision $bad 1 0).delay_seconds -ne 5 -or (Get-R37RetryDecision $bad 2 1).delay_seconds -ne 15){throw 'R37 retries failed.'}
    if((Get-R37RetryDecision $bad 3 2).action -ne 'stop' -or (Get-R37RetryDecision $bad 1 8).action -ne 'stop'){throw 'R37 retry limit failed.'}
    foreach($code in @(2,3,5,0)){
        $denied=Read-R37IdentityEvidence ($b.Replace('code=64',"code=$code")) 10 9 1
        if((Get-R37RetryDecision $denied 1 0).action -ne 'stop'){throw 'R37 permanent/unknown error was retried.'}
    }
    $ns=Read-R37IdentityEvidence ($a.Replace('kind=unknown','kind=namespace')) 10 9 1
    if($ns.retryable){throw 'R37 namespace failure was retried.'}
    $many=Read-R37IdentityEvidence ((@($a)*9) -join "`n") 10 1 9
    if($many.retryable){throw 'R37 large failure was retried.'}
    foreach($example in @($a, "$a`n$b`n$b", "$a`n$($b.Replace('code=64','code=bad'))")){
        $rejected=$false
        try{[void](Read-R37IdentityEvidence $example 10 8 2)}catch{$rejected=$true}
        if(-not $rejected){throw 'R37 malformed evidence was accepted.'}
    }
    Write-Host 'R37 RETRY SELFTEST PASS'
}

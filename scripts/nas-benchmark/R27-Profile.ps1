# Shared fail-closed parser for exact aggregate traversal diagnostics.
# Caller provides Require and OneMatch; no access to files or NAS here.
function Assert-R27Schedule([string]$engine,[string]$requested,[string]$scope,[int]$chunk){
    [void](OneMatch $engine "NAS_DIAG_R27 schedule requested=$requested scope=$scope chunk=$chunk(?:\s|$)" 'R27 scheduler selection')
}
function Read-R27Histogram([string]$engine,[string]$kind){
    $match=OneMatch $engine ("NAS_DIAG_R27 histogram kind="+$kind+' count=(\d+) total_ns=(\d+) max_ns=(\d+) bins=(\d+(?:,\d+){6})(?:\s|$)') "R27 $kind histogram"
    $count=[long]$match.Groups[1].Value
    $sum=[long]$match.Groups[2].Value
    $max=[long]$match.Groups[3].Value
    $bins=@($match.Groups[4].Value.Split(',') | ForEach-Object {[long]$_})
    Require ($count -gt 0 -and $sum -ge $max -and $bins.Count -eq 7 -and ($bins | Measure-Object -Sum).Sum -eq $count) "Invalid R27 $kind histogram accounting."
    return [pscustomobject][ordered]@{count=$count; cumulative_ms=[Math]::Round($sum/1000000.0,3);max_ms=[Math]::Round($max/1000000.0,3);bins=$bins;total_ns=$sum;max_ns=$max}
}
function Read-R27Profile([string]$engine,[string]$requested,[string]$scope,[int]$chunk,[int]$workers){
    Assert-R27Schedule $engine $requested $scope $chunk
    $listing=Read-R27Histogram $engine 'listing'
    $tasks=Read-R27Histogram $engine 'directory-task'
    $w=OneMatch $engine 'NAS_DIAG_R27 waves count=(\d+) directories=(\d+) wall_ns=(\d+) narrow_count=(\d+) narrow_wall_ns=(\d+) max_frontier=(\d+) max_wave_ns=(\d+) workers=(\d+) entries=(\d+) entry_failures=(\d+)(?:\s|$)' 'R27 wave profile'
    $waves=[long]$w.Groups[1].Value;$dirs=[long]$w.Groups[2].Value;$wall=[long]$w.Groups[3].Value
    $narrow=[long]$w.Groups[4].Value;$narrowNs=[long]$w.Groups[5].Value;$frontier=[long]$w.Groups[6].Value;$maxWave=[long]$w.Groups[7].Value
    $entryCount=[long]$w.Groups[9].Value
    $legacy=OneMatch $engine 'NAS_DIAG_V26O traversal .*?read_dir_calls=(\d+) read_dir_failures=(\d+) read_dir_sum_ms=\d+(?:\.\d+)? entries=(\d+) file_type_calls=\d+ file_type_failures=(\d+).*?metadata_failures=(\d+)' 'R27 independent traversal cross-check'
    Require ([int]$w.Groups[8].Value -eq $workers -and [long]$w.Groups[10].Value -eq 0) 'R27 worker count or entry errors.'
    Require ($legacy.Groups[2].Value -eq '0' -and $legacy.Groups[4].Value -eq '0' -and $legacy.Groups[5].Value -eq '0') 'R27 traversal failure.'
    Require ($dirs -eq $listing.count -and $dirs -eq $tasks.count -and $dirs -eq [long]$legacy.Groups[1].Value -and $entryCount -eq [long]$legacy.Groups[3].Value) 'R27 listing, directory-task, wave or entry counts disagree.'
    Require ($waves -gt 0 -and $waves -le $dirs -and $wall -gt 0 -and $narrow -le $waves -and $narrowNs -le $wall -and $frontier -gt 0 -and $frontier -le $dirs -and $maxWave -le $wall) 'Invalid R27 wave totals.'
    Require ($tasks.total_ns -ge $listing.total_ns -and $tasks.max_ns -ge $listing.max_ns) 'R27 task must include listing time.'
    $util=100.0*$tasks.total_ns/([double]$wall*$workers)
    Require ($util -le 100.1) 'R27 worker task time exceeds available wave-worker time.'
    return [pscustomobject][ordered]@{requested=$requested;scope=$scope;chunk=$chunk;workers=$workers;directories=$dirs;entries=$entryCount;waves=$waves;narrow_waves=$narrow;wave_wall_ms=[Math]::Round($wall/1000000.0,3);narrow_wave_wall_ms=[Math]::Round($narrowNs/1000000.0,3);max_frontier=$frontier;max_wave_ms=[Math]::Round($maxWave/1000000.0,3);approx_pool_task_occupancy_pct=[Math]::Round($util,2);listing=$listing;directory_task=$tasks;bin_upper_bounds_ms=@(1,5,20,100,500,2000,'unbounded')}
}
function R27-ProfileSelfTest{
    $e=@'
NAS_DIAG_R27 schedule requested=single scope=verified chunk=1
NAS_DIAG_R27 histogram kind=listing count=7 total_ns=7000000 max_ns=1000000 bins=0,7,0,0,0,0,0
NAS_DIAG_R27 histogram kind=directory-task count=7 total_ns=14000000 max_ns=2000000 bins=0,7,0,0,0,0,0
NAS_DIAG_R27 waves count=2 directories=7 wall_ns=10000000 narrow_count=1 narrow_wall_ns=3000000 max_frontier=6 max_wave_ns=7000000 workers=4 entries=14 entry_failures=0
NAS_DIAG_V26O traversal total_ms=10 read_dir_calls=7 read_dir_failures=0 read_dir_sum_ms=7.0 entries=14 file_type_calls=14 file_type_failures=0 metadata_calls=7 metadata_failures=0
'@
    $r=Read-R27Profile $e 'single' 'verified' 1 4
    Require ($r.directories -eq 7 -and $r.approx_pool_task_occupancy_pct -eq 35) 'R27 parser synthetic occupancy failed.'
    foreach($invalid in @($e.Replace('bins=0,7','bins=0,6'),$e.Replace('scope=verified','scope=fallback'),$e.Replace('directories=7','directories=8'),$e.Replace('entry_failures=0','entry_failures=1'),$e.Replace('entries=14 file_type','entries=13 file_type'))){
        $rejected=$false
        try{[void](Read-R27Profile $invalid 'single' 'verified' 1 4)}catch{$rejected=$true}
        Require $rejected 'Corrupt R27 profile accepted.'
    }
}

# R34b: retire only disposable hash-cache files from independently verified
# completed local benchmark runs. Keep all logs, config, stamps and summaries.
# The seed and original production cache are never eligible for retirement.
function Get-R34RetirableNames {
    return @('cache_duplicates_Blake3_prehash_120.bin',
        'cache_duplicates_Blake3_120.bin','cache_duplicates_Blake3_prehash_120.json',
        'cache_duplicates_Blake3_120.json','duplicate_full_hash_checkpoints.sqlite3',
        'duplicate_full_hash_checkpoints.sqlite3-wal','duplicate_full_hash_checkpoints.sqlite3-shm',
        'duplicate_full_hash_checkpoints.sqlite3-journal')
}
function Get-R34WorkingSpace([long]$seedBytes){
    if($seedBytes -le 0){throw 'Invalid warmed seed size.'}
    return [long](2*$seedBytes+1GB)
}
function Assert-R34RunDirectory([string]$resultRoot,[string]$run,[string]$runName){
    $root=Assert-LocalFolder $resultRoot
    $full=Assert-LocalFolder $run
    # Exact numbered benchmark child only, never seed-cache or a different run.
    if($runName -cnotmatch '^(?:0|[1-9][0-9]{0,2})-[a-z0-9-]+$' -or
        $full -cne (Join-Path $root $runName)){
        throw 'Refusing non-owned benchmark run directory.'
    }
    return $full
}
function New-R34RunOwner([string]$resultRoot,[string]$run,[string]$runName){
    $full=Assert-R34RunDirectory $resultRoot $run $runName
    $path=Join-Path $full '.r34b-owned-run'
    $token=[Guid]::NewGuid().ToString('N')
    $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{
        $bytes=[Text.Encoding]::ASCII.GetBytes($token)
        $stream.Write($bytes,0,$bytes.Length)
    }finally{$stream.Dispose()}
    return $token
}
function Remove-R34CompletedCache([string]$resultRoot,[string]$run,[string]$runName,[string]$token){
    $full=Assert-R34RunDirectory $resultRoot $run $runName
    if($token -cnotmatch '^[a-f0-9]{32}$'){throw 'Invalid benchmark ownership token.'}
    $marker=Get-Item -LiteralPath (Join-Path $full '.r34b-owned-run') -Force
    if($marker.PSIsContainer -or ($marker.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
        [IO.File]::ReadAllText($marker.FullName) -cne $token){
        throw 'Benchmark cache retirement ownership check failed.'
    }
    $cache=Assert-LocalFolder (Join-Path $full 'cache')
    $files=@()
    # Preflight every allowed path before deleting anything. No enumeration or
    # recursive deletion, no traversal outside the identified cache directory.
    foreach($name in Get-R34RetirableNames){
        $path=Join-Path $cache $name
        if(-not (Test-Path -LiteralPath $path)){continue}
        $item=Get-Item -LiteralPath $path -Force
        if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
            $item.FullName -cne $path){throw 'Unexpected cache item; refusing retirement.'}
        $files+=$item
    }
    $removed=0;$bytes=[long]0;$locked=0
    foreach($item in $files){
        $fileBytes=[long]$item.Length
        try {
            [IO.File]::Delete($item.FullName)
            if(Test-Path -LiteralPath $item.FullName){throw 'Disposable cache deletion did not complete.'}
            $removed++;$bytes+=$fileBytes
        }catch{
            if((Get-R34LocalLockCode $_.Exception) -eq 0){throw}
            $locked++
            Write-Warning 'A verified disposable cache file remains locked; retaining it and rechecking available disk space before the next scan.'
        }
    }
    return [pscustomobject]@{files=$removed;bytes=$bytes;locked=$locked}
}
function R34-RollingCacheSelfTest{
    $dir=Join-Path ([IO.Path]::GetTempPath()) ('R34b-cache-test-'+[Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir)
    $run=Join-Path $dir '1-reference';$cache=Join-Path $run 'cache'
    $seed=Join-Path $dir 'seed-cache'
    [void][IO.Directory]::CreateDirectory($cache);[void][IO.Directory]::CreateDirectory($seed)
    $names=@(Get-R34RetirableNames)
    try{
        foreach($name in $names){[IO.File]::WriteAllBytes((Join-Path $cache $name),[byte[]](1,2,3,4))}
        [IO.File]::WriteAllText((Join-Path $cache 'krokiet.log'),'keep log')
        [IO.File]::WriteAllText((Join-Path $cache 'other.bin'),'keep unknown')
        [IO.File]::WriteAllText((Join-Path $cache 'cleaning_timestamps.json'),'keep metadata')
        [IO.File]::WriteAllText((Join-Path $seed $names[0]),'keep seed')
        $token=New-R34RunOwner $dir $run '1-reference'
        $bad=$false
        try{[void](Remove-R34CompletedCache $dir $run '1-reference' ([Guid]::NewGuid().ToString('N')))}catch{$bad=$true}
        if(-not $bad -or -not [IO.File]::Exists((Join-Path $cache $names[0]))){throw 'Wrong owner was not refused.'}
        $bad=$false
        try{[void](Remove-R34CompletedCache $dir $seed 'seed-cache' $token)}catch{$bad=$true}
        if(-not $bad){throw 'Seed cache was not refused.'}
        $r=Remove-R34CompletedCache $dir $run '1-reference' $token
        if($r.files -ne $names.Count -or $r.bytes -ne 4*$names.Count -or $r.locked -ne 0){throw 'Verified cache retirement accounting failed.'}
        foreach($name in $names){if(Test-Path -LiteralPath (Join-Path $cache $name)){throw 'Retirable file left behind.'}}
        foreach($p in @((Join-Path $cache 'krokiet.log'),(Join-Path $cache 'other.bin'),(Join-Path $cache 'cleaning_timestamps.json'),(Join-Path $seed $names[0]))){if(-not [IO.File]::Exists($p)){throw 'Protected file was removed.'}}
        if((Get-R34WorkingSpace 25376657) -ne 1124495138){throw 'Rolling working-space estimate failed.'}
    }finally{
        # Self-test owns this unique local disposable directory; remove only
        # its known fixture files and then its empty directories.
        foreach($name in $names+@('krokiet.log','other.bin','cleaning_timestamps.json')){[IO.File]::Delete((Join-Path $cache $name))}
        [IO.File]::Delete((Join-Path $seed $names[0]))
        [IO.File]::Delete((Join-Path $run '.r34b-owned-run'))
        [IO.Directory]::Delete($seed,$false);[IO.Directory]::Delete($cache,$false)
        [IO.Directory]::Delete($run,$false);[IO.Directory]::Delete($dir,$false)
    }
    Write-Host 'R34 rolling cache guard, retention and working-space self-tests passed.'
}

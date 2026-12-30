# R34a: resilience for test-owned local reporting only. No NAS operation,
# engine execution, result acceptance or cache maintenance is ever retried.
function Get-R34LocalLockCode([Exception]$exception){
    for($e=$exception;$null -ne $e;$e=$e.InnerException){
        $code=$e.HResult -band 0xffff
        if($code -in @(32,33,1224)){return $code}
    }
    return 0
}
function Invoke-R34LocalReportIO([scriptblock]$operation,[string]$description,[int]$attempts=10,[int]$delayMs=250){
    for($i=1;$i -le $attempts;$i++){
        try { & $operation; return }
        catch {
            $code=Get-R34LocalLockCode $_.Exception
            if($code -eq 0 -or $i -eq $attempts){throw}
            Write-Warning ("R34 local reporting temporarily locked (Win32 $code), "+$description+": retry $i/$attempts.")
            Start-Sleep -Milliseconds ([Math]::Min(2000,$delayMs*$i))
        }
    }
}
function Write-R34LocalReport([string]$path,[string]$json){
    # Unique temp file in the same owned local directory. Never truncate the
    # last valid JSON; replace atomically after the new complete file exists.
    $tmp=Join-Path ([IO.Path]::GetDirectoryName($path)) ('.r34-report-'+[Guid]::NewGuid().ToString('N')+'.tmp')
    $utf8=[Text.UTF8Encoding]::new($true)
    try {
        Invoke-R34LocalReportIO { [IO.File]::WriteAllText($tmp,$json,$utf8) } 'write summary snapshot'
        Invoke-R34LocalReportIO {
            if([IO.File]::Exists($path)){
                [IO.File]::Replace($tmp,$path,[NullString]::Value)
            }else{
                [IO.File]::Move($tmp,$path)
            }
        } 'publish summary snapshot'
    }finally{
        if([IO.File]::Exists($tmp)){
            try{[IO.File]::Delete($tmp)}catch{Write-Warning 'An owned summary temporary file remains; the previous report was not removed.'}
        }
    }
}
function Write-R34LocalProgress([string]$path,[string]$message){
    Write-Host $message
    try {
        Invoke-R34LocalReportIO {
            [IO.File]::AppendAllText($path,$message+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        } 'append progress'
    }catch{
        # Console and JSON are authoritative; optional progress logging may
        # not abort a scan or prevent the finally block from cleaning up.
        Write-Warning ('Could not append optional progress: '+$_.Exception.Message)
    }
}
function Read-R34LocalReport([string]$path){
    return (Invoke-R34LocalReportIO { [IO.File]::ReadAllText($path,[Text.Encoding]::UTF8) } 'read completed summary')
}
function Get-R34ErrorLocation($record){
    [ordered]@{
        type=$record.Exception.GetType().FullName
        hresult=('0x{0:X8}' -f $record.Exception.HResult)
        local_lock_code=(Get-R34LocalLockCode $record.Exception)
        script_line=$record.InvocationInfo.ScriptLineNumber
        command=$(if($null -ne $record.InvocationInfo.MyCommand){$record.InvocationInfo.MyCommand.Name}else{'unknown'})
        stack=$record.ScriptStackTrace
    }
}
function R34-LocalReportSelfTest{
    $counter=@{attempts=0}
    Invoke-R34LocalReportIO {
        $counter.attempts++
        if($counter.attempts -lt 3){throw [IO.IOException]::new('synthetic mapped section lock',-2147023672)}
    } 'synthetic lock' 3 1
    if($counter.attempts -ne 3){throw 'R34 local reporting retry self-test failed.'}
    $counter.attempts=0;$caught=$false
    try {
        Invoke-R34LocalReportIO {
            $counter.attempts++
            throw [IO.IOException]::new('synthetic disk failure',-2147024784)
        } 'synthetic permanent failure' 3 1
    }catch{$caught=$true}
    if(-not $caught -or $counter.attempts -ne 1){throw 'R34 reporting retried a non-lock failure.'}
    $dir=Join-Path ([IO.Path]::GetTempPath()) ('R34-report-test-'+[Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir)
    $file=Join-Path $dir 'summary.json';$progress=Join-Path $dir 'progress.txt'
    try{
        Write-R34LocalReport $file '{"step":1}'
        if((Read-R34LocalReport $file | ConvertFrom-Json).step -ne 1){throw 'Initial atomic report failed.'}
        # A real Windows sharing violation must be identified without
        # truncating or changing the already-published report.
        $held=[IO.File]::Open($file,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        $caught=$false
        try {
            try {
                Invoke-R34LocalReportIO { [IO.File]::WriteAllText($file,'must not be written') } 'actual shared file lock' 2 1
            }catch{
                $caught=(Get-R34LocalLockCode $_.Exception) -eq 32
            }
        }finally{$held.Dispose()}
        if(-not $caught -or (Read-R34LocalReport $file | ConvertFrom-Json).step -ne 1){throw 'Actual Windows file lock was not handled safely.'}
        Write-R34LocalReport $file '{"step":2}'
        if((Read-R34LocalReport $file | ConvertFrom-Json).step -ne 2){throw 'Updated atomic report failed.'}
        Write-R34LocalProgress $progress 'first'
        Write-R34LocalProgress $progress 'second'
        if([IO.File]::ReadAllLines($progress).Length -ne 2){throw 'Progress append failed.'}
        if(@([IO.Directory]::GetFiles($dir)).Count -ne 2){throw 'Unexpected reporting temporary file.'}
    }finally{
        foreach($p in @($file,$progress)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
        [IO.Directory]::Delete($dir,$false)
    }
    Write-Host 'R34 local report lock retry and atomic snapshot self-tests passed.'
}

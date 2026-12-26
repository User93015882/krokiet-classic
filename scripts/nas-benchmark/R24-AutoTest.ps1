# One click: 41 owned-fixture safety invocations, then automatic warm-up and four isolated persistent-policy timings.
param([switch]$SelfTest)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
if($SelfTest){
    foreach($name in @('R24-AutoSafety.ps1','R24-AutoPerformance.ps1')){
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here $name) -SelfTest
        if($LASTEXITCODE -ne 0){throw "$name self-test failed"}
    }
    Write-Host 'R24 COMBINED SELFTEST PASS'
    exit 0
}
$here=[IO.Path]::GetFullPath($here)
$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($here))
if($drive.DriveType -ne [IO.DriveType]::Fixed){throw 'Extract the release onto a fixed local disk.'}
$item=Get-Item -LiteralPath $here -Force
while($null -ne $item){
    if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Reparse-point directory refused.'}
    $item=$item.Parent
}
$root=Join-Path $here ('R24-Auto-results-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8))
[void](New-Item -ItemType Directory -Path $root)
$report=Join-Path $root 'R24-Auto-summary.json'
$state=[ordered]@{status='STARTED';started=(Get-Date).ToString('o');ended=$null;safety=$null;performance=$null;error=$null;phase='safety'}
function Save-Report{$state | ConvertTo-Json -Depth 16 | Set-Content -LiteralPath $report -Encoding UTF8}
function Run-Child([string]$script,[string]$subdir,[string]$summary){
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here $script) -SuiteRoot $root | Out-Host
    $code=$LASTEXITCODE
    $p=Join-Path (Join-Path $root $subdir) $summary
    if(-not (Test-Path -LiteralPath $p -PathType Leaf)){throw "$script did not produce a summary (exit $code)."}
    $data=Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json
    return [pscustomobject]@{code=$code;data=$data}
}
try{
    Save-Report
    Write-Host 'R24 phase 1/2: 41 safety invocations (including two controlled interruptions). Do not open another Krokiet window.'
    $s=Run-Child 'R24-AutoSafety.ps1' 'safety' 'R24-Safety-summary.json'
    $state.safety=$s.data;Save-Report
    if($s.code -ne 0 -or $s.data.status -ne 'PASS_ALL_CASES' -or $s.data.cleanup -ne 'PASS' -or $s.data.persistent_scans.Count -ne 16){throw 'Safety suite not verified; performance scans were not started.'}
    $state.phase='performance';Save-Report
    Write-Host 'R24 phase 2/2: automatic warm-up then four timed full/Fast/Fast/full scans.'
    $p=Run-Child 'R24-AutoPerformance.ps1' 'performance' 'R24-Performance-summary.json'
    $state.performance=$p.data;Save-Report
    if($p.code -ne 0 -or $p.data.status -ne 'PASS_FOUR_RUNS_PARITY'){throw 'Performance verification did not complete.'}
    $state.status='PASS_ALL_R24_TESTS';$state.phase='complete'
}catch{
    $state.status='STOPPED_OR_NOT_VERIFIED';$state.error=$_.Exception.Message
    Write-Host ("STOPPED: "+$state.error)
}finally{
    $state.ended=(Get-Date).ToString('o');Save-Report
    Write-Host ("FINAL: "+$state.status)
    Write-Host "Upload only this report: $report"
}
if($state.status -ne 'PASS_ALL_R24_TESTS'){exit 1}
exit 0

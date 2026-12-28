# One click: 74 owned-fixture safety invocations, then automatic warm-up and eighty-eight isolated scheduled/ordinary timings.
param([switch]$SelfTest)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
if($SelfTest){
    foreach($name in @('R31-AutoSafety.ps1','R31-AutoPerformance.ps1')){
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here $name) -SelfTest
        if($LASTEXITCODE -ne 0){throw "$name self-test failed"}
    }
    Write-Host 'R31 COMBINED SELFTEST PASS'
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
$root=Join-Path $here ('R31-Auto-results-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8))
[void](New-Item -ItemType Directory -Path $root)
$report=Join-Path $root 'R31-Auto-summary.json'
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
    Write-Host 'R31 phase 1/2: 74 safety invocations (including two controlled interruptions). Do not open another Krokiet window.'
    $s=Run-Child 'R31-AutoSafety.ps1' 'safety' 'R31-Safety-summary.json'
    $state.safety=$s.data;Save-Report
    if($s.code -ne 0 -or $s.data.status -ne 'PASS_ALL_CASES' -or $s.data.cleanup -ne 'PASS' -or $s.data.scans.Count -ne 25 -or $s.data.persistent_scans.Count -ne 49){throw 'Safety suite not verified; performance scans were not started.'}
    $state.phase='performance';Save-Report
    Write-Host 'R31 phase 2/2: automatic warm-up then eighty-eight timed scans (maintenance, R27 regression and independent worker comparison).'
    $p=Run-Child 'R31-AutoPerformance.ps1' 'performance' 'R31-Performance-summary.json'
    $state.performance=$p.data;Save-Report
    if($p.code -ne 0 -or $p.data.status -ne 'PASS_EIGHTY_EIGHT_RUNS_PARITY' -or $p.data.scans.Count -ne 88){throw 'Performance verification did not complete.'}
    $probes=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-pair-*'})
    if($probes.Count -ne 3){throw 'R26 live pair fixture checks incomplete.'}
    if(@($probes | Where-Object {$_.sparse_probe.direct_supported -ne $true}).Count -gt 0){
        $state.performance.statistics.pair_recommendation='KEEP_DIRECTORY_FIXTURE_DIRECT_NOT_VERIFIED'
    }
    $chunks=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-chunk-*'})
    if($chunks.Count -ne 3 -or @($chunks | Where-Object {$_.traversal_profile.chunk -ne 1 -or $_.traversal_profile.scope -ne 'verified'}).Count -ne 0){throw 'R27 live scheduler fixture checks incomplete.'}
    foreach($label in @('3x2','4x3','4x4')){
        $profiles=@($s.data.persistent_scans | Where-Object {$_.stage -like "*-r28-$label-*"})
        if($profiles.Count -ne 3 -or @($profiles | Where-Object {$_.independent_worker_profile.request -ne $label -or $_.independent_worker_profile.scope -ne 'verified'}).Count -ne 0){throw "R28 live worker fixture checks incomplete: $label"}
    }
    $shadow=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r29-shadow-*'})
    if($shadow.Count -ne 3 -or @($shadow | Where-Object {-not $_.identity_shadow.all_match}).Count -ne 0){throw 'R29 owned-fixture metadata proof incomplete.'}
    $r30=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r30-shadow-*'})
    if($r30.Count -ne 3 -or @($r30 | Where-Object {$_.traversal_shadow.scope -ne 'verified' -or $_.traversal_shadow.native_queries -le 0}).Count -ne 0){throw 'R30 owned fixture traversal shadow incomplete.'}
    if(@($r30 | Where-Object {-not $_.traversal_shadow.all_match}).Count -gt 0){
        $state.performance.statistics.traversal_shadow.recommendation='KEEP_STANDARD_FIXTURE_FALLBACK'
    }
    $r31=@($s.data.persistent_scans | Where-Object {$_.stage -like '*-r31-native-*'})
    if($r31.Count -ne 3 -or @($r31 | Where-Object {$_.native_traversal.scope -ne 'verified' -or $_.native_traversal.native_queries -le 0}).Count -ne 0){throw 'R31 owned fixture native traversal evidence incomplete.'}
    if(@($r31 | Where-Object {-not $_.native_traversal.native_enabled}).Count -gt 0){
        $state.performance.statistics.native_traversal.recommendation='KEEP_STANDARD_FIXTURE_FALLBACK'
    }
    $state.status='PASS_ALL_R31_TESTS';$state.phase='complete'
}catch{
    $state.status='STOPPED_OR_NOT_VERIFIED';$state.error=$_.Exception.Message
    Write-Host ("STOPPED: "+$state.error)
}finally{
    $state.ended=(Get-Date).ToString('o');Save-Report
    Write-Host ("FINAL: "+$state.status)
    Write-Host "Upload only this report: $report"
}
if($state.status -ne 'PASS_ALL_R31_TESTS'){exit 1}
exit 0

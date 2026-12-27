# Safe explicit opt-in. No automatic scan or file actions.
param([ValidateSet('fast','full','baseline','persistent','tuned','pair','chunk','3x2','4x3','4x4')][string]$Policy='persistent')
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$here=Split-Path -Parent $PSCommandPath
$exe=Join-Path $here 'krokiet.exe'
try{
    if(-not (Test-Path -LiteralPath $exe -PathType Leaf)){throw 'Extract the whole R28 release ZIP.'}
    if(@(Get-Process -Name 'krokiet' -ErrorAction SilentlyContinue).Count -ne 0){throw 'Close existing Krokiet windows before launching R28.'}
    foreach($e in @(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_*'})){Remove-Item "Env:$($e.Name)" -ErrorAction SilentlyContinue}
    $verified=$false
    if($Policy -ne 'baseline'){
        $principal=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
        if($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run normally, not as administrator; mapped drives may be invisible when elevated.'}
        try{
            $w=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'"
            if($null -ne $w -and $w.DriveType -eq 4 -and ([string]$w.ProviderName).TrimEnd('\') -ieq '\\192.168.45.21\data'){
                $item=Get-Item -LiteralPath 'W:\Incoming' -Force
                $verified=$item.PSIsContainer -and (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0)
            }
        }catch{Write-Host 'Mapping/source verification failed.'}
    }
    if($verified){
        if($Policy -notin @('persistent','tuned','pair','chunk','3x2','4x3','4x4')){
            $env:KROKIET_R23_CACHE_POLICY=$Policy
            $env:KROKIET_R23_VERIFIED='verified-synology-data-share'
        }
        $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT='W:\Incoming'
        $env:KROKIET_V26L_DIRECTORY_ID_ROOT='W:\Incoming'
        $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1'
        $env:KROKIET_TRAVERSAL_WORKERS='4';$env:KROKIET_HARDLINK_WORKERS='2'
        if($Policy -eq 'tuned'){$env:KROKIET_R25_WORKER_PROFILE='6x4'}
        if($Policy -eq 'pair'){$env:KROKIET_R26_IDENTITY_PROFILE='pair'}
        if($Policy -eq 'chunk'){$env:KROKIET_R27_SCHEDULE='single';$env:KROKIET_R27_PROFILE='1';$env:KROKIET_V26O_TRAVERSAL_DIAG='1'}
        if($Policy -in @('3x2','4x3','4x4')){$env:KROKIET_R28_WORKER_PROFILE=$Policy;$env:KROKIET_R27_PROFILE='1';$env:KROKIET_V26O_TRAVERSAL_DIAG='1'}
        Write-Host "R28 $Policy requested. The engine independently verifies actual scan scope and maintenance state."
    }else{$env:KROKIET_R23_CACHE_POLICY='baseline';Write-Host 'R28 explicit standard baseline override (no Fast cache skip).'}
    $p=Start-Process -FilePath $exe -WorkingDirectory $here -PassThru -Wait
    exit $p.ExitCode
}catch{Write-Host ("R28 launch error: "+$_.Exception.Message);exit 1}

# R15: disposable Windows localhost SMB share tests; requires UAC elevation.
# Never changes or disconnects existing NAS shares, drive mappings or ACLs.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$folder = Split-Path -Parent $MyInvocation.MyCommand.Path
$exe = Join-Path $folder 'r15-czkawka-core-tests.exe'
$reports = Join-Path $folder 'R15-results'
New-Item -Path $reports -ItemType Directory -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log = Join-Path $reports "R15-$stamp.txt"
$json = Join-Path $reports "R15-$stamp.json"
function Record([string] $line) { $line | Tee-Object -FilePath $log -Append }
$state = [ordered]@{
    started = (Get-Date).ToString('o')
    isolated_share = 'NOT_CREATED'
    available_scan = 'NOT_RUN'
    concurrent_write_smoke = 'NOT_RUN'
    permission_denied = 'NOT_RUN'
    disconnected_share = 'NOT_RUN'
    recovered_scan = 'NOT_RUN'
    actual_mid_enumeration_disconnect = 'NOT_TESTED'
    actual_mid_enumeration_acl_change = 'NOT_TESTED'
    summary = 'INCOMPLETE'
    cleanup = 'NOT_NEEDED'
}
$createdShare = $false
$createdDir = $false
$share = $null
$root = $null
try {
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw 'Missing R15 test binary; extract the entire inner release ZIP.'
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Record 'Requesting administrator approval for isolated localhost SMB share creation.'
        $childArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + $PSCommandPath + '"'))
        $child = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $childArgs -Wait -PassThru -ErrorAction Stop
        $state.summary = 'ELEVATION_DELEGATED_TO_CHILD'
        $state.cleanup = 'DELEGATED'
        if ($child.ExitCode -ne 0) { throw "Elevated R15 runner exited with status $($child.ExitCode)" }
        Record 'Elevated runner finished. Use the latest R15-results JSON report.'
        return
    }
    foreach ($command in @('New-SmbShare','Remove-SmbShare','Get-SmbShare','Block-SmbShareAccess','Unblock-SmbShareAccess')) {
        if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
            throw "Windows SMB share management unavailable: $command"
        }
    }
    # The unique, user-owned directory is created under system Temp only.
    $nonce = ([guid]::NewGuid().ToString('N')).Substring(0,12)
    $share = "KrokietR15_$nonce"
    $root = Join-Path ([IO.Path]::GetTempPath()) "KrokietR15_$nonce"
    if (Test-Path -LiteralPath $root) { throw "Refusing to reuse nonempty test root: $root" }
    if (Get-SmbShare -Name $share -ErrorAction SilentlyContinue) { throw "Share name collision: $share" }
    New-Item -Path $root -ItemType Directory -ErrorAction Stop | Out-Null
    $createdDir = $true
    [IO.File]::WriteAllBytes((Join-Path $root 'a.dat'),[Text.Encoding]::ASCII.GetBytes('R15 same duplicate bytes'))
    [IO.File]::WriteAllBytes((Join-Path $root 'b.dat'),[Text.Encoding]::ASCII.GetBytes('R15 same duplicate bytes'))
    New-SmbShare -Name $share -Path $root -FullAccess $identity.Name -Description 'Disposable Krokiet R15 test share' -ErrorAction Stop | Out-Null
    $createdShare = $true
    $state.isolated_share = 'CREATED'
    $unc = "\\localhost\$share"
    $env:KROKIET_R15_UNC_ROOT = $unc
    $env:KROKIET_R15_ACK = 'isolated-local-share-only'
    $env:KROKIET_BENCHMARK_MODE = 'directory'
    $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT = $unc
    $env:KROKIET_V26L_DIRECTORY_ID_ROOT = $unc
    $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT = '1'
    Record "R15 isolated share $share; root created under Windows TEMP; no Synology share changes."
    function RunProbe([string] $expect, [string] $expectedMarker) {
        $env:KROKIET_R15_EXPECT = $expect
        $output = & $exe v26al_r15_isolated_smb_fault_probe --nocapture 2>&1 | Out-String
        Add-Content -LiteralPath $log -Value $output
        if ($LASTEXITCODE -ne 0 -or $output -notmatch 'test result: ok' -or $output -notmatch [regex]::Escape($expectedMarker)) {
            throw "R15 probe $expect failed or did not exercise expected fault; inspect $log"
        }
        Record "PASS: $expect"
    }
    # Confirm fresh SMB path is accessible before calling anything a passed test.
    if (-not (Test-Path -LiteralPath (Join-Path $unc 'a.dat') -PathType Leaf)) {
        throw "Cannot access newly created localhost SMB share ($unc); Windows SMB policy or loopback auth may prohibit it."
    }
    RunProbe 'available' 'R15_PASS SMB_AVAILABLE'
    $state.available_scan = 'PASS'
    $env:KROKIET_R15_EXPECT = 'available'
    $smoke = & $exe v26al_r15_concurrent_modification_smoke --nocapture 2>&1 | Out-String
    Add-Content -LiteralPath $log -Value $smoke
    if ($LASTEXITCODE -ne 0 -or $smoke -notmatch 'R15_PASS CONCURRENT_CHURN_SMOKE' -or $smoke -notmatch 'test result: ok') {
        throw 'R15 concurrent-write smoke test did not pass'
    }
    $state.concurrent_write_smoke = 'PASS'
    Record 'PASS: concurrent write smoke (no consistency guarantee)'
    # Block only the unique R15 share's SMB grant; no NTFS ACLs are changed.
    try {
        Block-SmbShareAccess -Name $share -AccountName $identity.Name -Force -ErrorAction Stop | Out-Null
        $denied = $true
        try {
            $null = [IO.File]::ReadAllBytes((Join-Path $unc 'a.dat'))
            $denied = $false
        } catch [System.UnauthorizedAccessException] {
            $denied = $true
        } catch {
            $denied = $true
            Record "SMB_DENIAL_ERROR_TYPE: $($_.Exception.GetType().Name)"
        }
        if ($denied) {
            RunProbe 'denied' 'R15_PASS SMB_DENIED'
            $state.permission_denied = 'PASS'
        } else {
            $state.permission_denied = 'NOT_EXERCISED_STILL_ACCESSIBLE'
            Record 'R15 permission denial not enforced; NOT PASSED.'
        }
    } finally {
        Unblock-SmbShareAccess -Name $share -AccountName $identity.Name -Force -ErrorAction Stop | Out-Null
    }
    # A local SMB share is removed and recreated. This does not touch a NAS,
    # an existing mapped drive or any existing SMB connection/share.
    Remove-SmbShare -Name $share -Force -ErrorAction Stop
    $createdShare = $false
    $missing = $false
    try {
        $null = [IO.File]::ReadAllBytes((Join-Path $unc 'a.dat'))
    } catch { $missing = $true }
    if (-not $missing) { throw 'Offline precondition failed: share still readable after removal' }
    RunProbe 'offline' 'R15_PASS SMB_OFFLINE'
    $state.disconnected_share = 'PASS'
    New-SmbShare -Name $share -Path $root -FullAccess $identity.Name -Description 'Disposable Krokiet R15 recovery share' -ErrorAction Stop | Out-Null
    $createdShare = $true
    RunProbe 'available' 'R15_PASS SMB_AVAILABLE'
    $state.recovered_scan = 'PASS'
    if ($state.permission_denied -eq 'PASS') {
        $state.summary = 'PASS_CONTROLLED_FAULT_TESTS'
    } else {
        $state.summary = 'PARTIAL_PERMISSION_DENIAL_NOT_EXERCISED'
    }
} catch {
    $state.summary = 'FAILED'
    Record ("R15_ERROR " + $_.Exception.Message)
} finally {
    # Cleanup only our uniquely named share and freshly created TEMP folder.
    try {
        if ($createdShare -and $share -and $root) {
            $existing = Get-SmbShare -Name $share -ErrorAction SilentlyContinue
            if ($existing -and $existing.Path -eq $root) {
                Remove-SmbShare -Name $share -Force -ErrorAction Stop
                $createdShare = $false
            } else {
                throw 'Refusing cleanup: share no longer points to our test root'
            }
        }
        if ($createdDir -and $root -and (Test-Path -LiteralPath $root)) {
            $tempParent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
            $parent = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($root)).TrimEnd('\')
            if ($parent -ne $tempParent -or [IO.Path]::GetFileName($root) -notlike 'KrokietR15_*') {
                throw 'Unsafe cleanup path; refusing deletion'
            }
            Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Stop
        }
        $state.cleanup = 'PASS'
    } catch {
        $state.cleanup = 'FAILED_MANUAL_REVIEW'
        $state.summary = 'FAILED_CLEANUP'
        Record ("CLEANUP_ERROR " + $_.Exception.Message)
    }
    $state.ended = (Get-Date).ToString('o')
    $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $json -Encoding UTF8
    Record "Results saved to $json"
    foreach ($name in @('KROKIET_R15_UNC_ROOT','KROKIET_R15_ACK','KROKIET_R15_EXPECT',
        'KROKIET_BENCHMARK_MODE','KROKIET_V26K_DIRECT_FALLBACK_ROOT','KROKIET_V26L_DIRECTORY_ID_ROOT',
        'KROKIET_V26W_SINGLE_CANDIDATE_DIRECT')) {
        Remove-Item "Env:$name" -ErrorAction SilentlyContinue
    }
}
if ($state.summary -eq 'FAILED' -or $state.summary -eq 'FAILED_CLEANUP') { exit 1 }

# Krokiet Classic v2.6AG - controlled NAS identity benchmark.
# Usage example:
# .\scripts\benchmark-identity.ps1 -Exe 'C:\Users\user\Downloads\Krokiet Dev\krokiet-classic-windows\krokiet26af.exe' -Root 'W:\Incoming' -Mode Direct
#
# Does NOT modify the scan engine, NAS files, cache or saved settings.
# Run exactly one mode at a time against the SAME directory and settings.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Baseline','Direct','Directory')][string]$Mode,
    [Parameter(Mandatory=$true)][string]$Exe,
    [Parameter(Mandatory=$true)][string]$Root
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$exePath = [System.IO.Path]::GetFullPath($Exe)
if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    throw "Executable not found: $exePath"
}
if (-not ($exePath -match '\.exe$')) { throw "Expected a Windows .exe" }
$rootPath = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
if (-not [System.IO.Path]::IsPathRooted($rootPath) -or
    -not (Test-Path -LiteralPath $rootPath -PathType Container)) {
    throw "An existing absolute scan folder is required: $rootPath"
}
# Avoid accidentally opting in an entire drive or share.
if ($rootPath -match '^[A-Za-z]:$' -or $rootPath -match '^\\\\[^\\]+\\[^\\]+$') {
    throw "Refusing an entire drive/share; choose the exact test subtree"
}
$keys = @(
    'KROKIET_V26K_DIRECT_FALLBACK_ROOT',
    'KROKIET_V26L_DIRECTORY_ID_ROOT',
    'KROKIET_V26W_SINGLE_CANDIDATE_DIRECT',
    'KROKIET_V26V_ID_TIMING',
    'KROKIET_V26Q_VALIDATE_ROOT',
    'KROKIET_V26Q_FAST_ROOT',
    'KROKIET_V26R_SAMPLE_ROOT',
    'KROKIET_V26U_LARGE_DIR_ROOT'
)
$old = @{}
foreach ($key in $keys) {
    $old[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
    [Environment]::SetEnvironmentVariable($key, $null, 'Process')
}
try {
    switch ($Mode) {
        Direct {
            [Environment]::SetEnvironmentVariable('KROKIET_V26K_DIRECT_FALLBACK_ROOT', $rootPath, 'Process')
        }
        Directory {
            [Environment]::SetEnvironmentVariable('KROKIET_V26K_DIRECT_FALLBACK_ROOT', $rootPath, 'Process')
            [Environment]::SetEnvironmentVariable('KROKIET_V26L_DIRECTORY_ID_ROOT', $rootPath, 'Process')
            [Environment]::SetEnvironmentVariable('KROKIET_V26V_ID_TIMING', '1', 'Process')
        }
    }
    Write-Host "KROKIET_IDENTITY_BENCHMARK mode=$Mode scope=$rootPath"
    Write-Host "Launch the scan using the same settings each time, then close Krokiet."
    Write-Host "No deletion or selection actions are needed."
    $started = Get-Date
    $proc = Start-Process -FilePath $exePath -PassThru -Wait
    Write-Host ("BENCHMARK_SESSION mode={0} started={1:o} ended={2:o} gui_exit_code={3}" -f $Mode,$started,(Get-Date),$proc.ExitCode)
    Write-Host "Compare NAS_DIAG_V26A hardlink_filter wall_ms and NAS_DIAG_V26K/V26L/V26V counters in the latest krokiet.log."
    Write-Host "Also compare removed-hardlinks and final duplicate-group counts. Do not judge by wall time alone."
} finally {
    foreach ($key in $keys) {
        [Environment]::SetEnvironmentVariable($key, $old[$key], 'Process')
    }
}

# R35a hardened release security gate. The original R35 audit proved that
# Start-MpScan on hosted runners can complete a command without actually
# covering excluded paths or archive members. This gate uses the vendor's
# scan-only forensic custom scan, including all excluded files and archives,
# with a positive control, strict output, and byte-for-byte inventory parity.
# No global security setting is weakened, no exclusions changed, no packaged
# program executed here, and no test-control file is included in the release.
param(
    [switch]$SelfTest,
    [string]$AuditExistingZip,
    [string]$ExpectedSha256
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$PSNativeCommandUseErrorActionPreference=$false

function Require([bool]$ok,[string]$message) {if(-not $ok){throw $message}}
function File-Hash([string]$path) {(Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash}
function Assert-Hash([string]$path,[string]$expected) {
    $actual=File-Hash $path
    Require ($actual -ceq $expected) "SHA-256 mismatch: $path"
    Write-Host "SHA256_VERIFIED $actual $([IO.Path]::GetFileName($path))"
}
function Assert-CleanScan([string]$output,[int]$code) {
    Require ($code -eq 0) "Defender diagnostic scan reported a detection or failure (exit $code)."
    Require ([regex]::Matches($output,'(?im)^\s*Scan finished\.\s*$').Count -eq 1) 'Missing or ambiguous Defender scan completion.'
    Require ([regex]::Matches($output,'(?im)^\s*Scanning .+ found no threats\.\s*$').Count -eq 1) 'Defender did not report exactly one clean result.'
    Require ($output -notmatch '(?im)^\s*Threat\s*:|LIST OF DETECTED THREATS|found\s+[1-9]\d*\s+threat|threat detected|malware detected|scan failed|scan error') 'Contradictory Defender detection or error output.'
}
function Assert-ControlScan([string]$output,[int]$code) {
    Require ($code -eq 2) "Positive control was not detected (exit $code)."
    Require ($output -match '(?im)^\s*Scan finished\.\s*$' -and
        $output -match '(?im)^\s*Scanning .+ found 1 threats?\.\s*$' -and
        $output -match '(?im)^\s*Threat\s*:\s*Virus:DOS/EICAR_Test_File\s*$') 'Positive control detection evidence incomplete.'
}
function Get-Inventory([string]$root) {
    Require (Test-Path -LiteralPath $root -PathType Container) "Inventory root missing: $root"
    $rootItem=Get-Item -LiteralPath $root -Force
    Require (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) 'Reparse inventory root refused.'
    $items=@(Get-ChildItem -LiteralPath $root -Recurse -Force | Sort-Object FullName)
    foreach($item in $items) {
        Require (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) 'Unexpected reparse point in release.'
        if(-not $item.PSIsContainer){
            [pscustomobject]@{path=[IO.Path]::GetRelativePath($root,$item.FullName);length=$item.Length;sha256=(File-Hash $item.FullName)}
        }
    }
}
function Assert-Inventory($a,$b) {
    Require ($a.Count -gt 0 -and $a.Count -eq $b.Count) 'File inventory count differs.'
    Require ((ConvertTo-Json -InputObject @($a) -Compress) -ceq (ConvertTo-Json -InputObject @($b) -Compress)) 'File inventory/hash mismatch.'
}
function Safe-Expand([string]$archive,[string]$destination) {
    Require (-not (Test-Path -LiteralPath $destination)) 'Extraction destination must not exist.'
    $z=[IO.Compression.ZipFile]::OpenRead($archive)
    try {
        $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $bytes=0L
        foreach($entry in $z.Entries) {
            $name=$entry.FullName.Replace('\','/')
            Require ($name -ne '' -and $name -notmatch '(^/|:|(^|/)\.\.?(/|$))') 'Unsafe archive path.'
            Require ($names.Add($name)) 'Duplicate archive path.'
            $attributes=$entry.ExternalAttributes
            Require ((($attributes -band 0x400) -eq 0) -and ((($attributes -shr 16) -band 0xf000) -ne 0xa000)) 'Symlink/reparse archive entry refused.'
            $bytes+=$entry.Length
            Require ($bytes -le 8GB -and $names.Count -le 5000) 'Archive size/entry limits exceeded.'
        }
        Require ($names.Count -gt 0) 'Empty release archive.'
        Write-Host "ZIP_ENTRIES count=$($names.Count) uncompressed_bytes=$bytes"
    }finally{$z.Dispose()}
    [IO.Compression.ZipFile]::ExtractToDirectory($archive,$destination)
}
function New-Events([long]$cursor,[string]$logName) {
    try {@(Get-WinEvent -LogName $logName -FilterXPath "*[System[EventRecordID > $cursor]]" -ErrorAction Stop)}
    catch {if($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*'){return};throw}
}
function Expect-Rejection([scriptblock]$test,[string]$name) {
    $rejected=$false
    try {& $test | Out-Null}catch{$rejected=$true}
    Require $rejected "Self-test accepted corrupt evidence: $name"
}
if($SelfTest) {
    $clean="Scan starting...`nScan finished.`nScanning C:\\fixture found no threats."
    $control="Scan finished.`nScanning C:\\positive-control.txt found 1 threats.`nThreat                  : Virus:DOS/EICAR_Test_File"
    Assert-CleanScan $clean 0
    Assert-ControlScan $control 2
    Expect-Rejection {Assert-CleanScan $clean 2} 'nonzero exit'
    Expect-Rejection {Assert-CleanScan ($clean.Replace('Scan finished.','Scan starting...')) 0} 'missing completion'
    Expect-Rejection {Assert-CleanScan ($clean.Replace('found no threats.','found 1 threats.')) 0} 'threat'
    Expect-Rejection {Assert-CleanScan ($clean+"`nThreat : Virus:DOS/EICAR_Test_File") 0} 'contradictory detection'
    Expect-Rejection {Assert-CleanScan ($clean+"`n"+$clean) 0} 'duplicate verdict'
    Expect-Rejection {Assert-ControlScan $clean 0} 'ineffective positive control'
    Expect-Rejection {Assert-ControlScan ($control.Replace('Virus:DOS/EICAR_Test_File','Other')) 2} 'wrong control'
    $tmp=Join-Path ([IO.Path]::GetTempPath()) ('r35a-gate-selftest-'+[Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $p=Join-Path $tmp 'stage';$zip=Join-Path $tmp 'test.zip';$out=Join-Path $tmp 'out'
        New-Item -ItemType Directory -Path $p | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'test.txt'),'benign fixture')
        $before=@(Get-Inventory $p)
        Compress-Archive -Path (Join-Path $p '*') -DestinationPath $zip -ErrorAction Stop
        Safe-Expand $zip $out
        $after=@(Get-Inventory $out)
        Assert-Inventory $before $after
        [IO.File]::WriteAllText((Join-Path $out 'test.txt'),'changed')
        Expect-Rejection {Assert-Inventory $before @(Get-Inventory $out)} 'changed extracted bytes'
        Expect-Rejection {Safe-Expand $zip $out} 'existing extraction path'
    }finally{
        # Only the fresh, randomly named self-test fixture is removed.
        Remove-Item -LiteralPath $tmp -Recurse -Force
    }
    Write-Host 'R35A_SECURITY_GATE_SELFTEST_PASSED'
    exit 0
}

Require ($env:GITHUB_ACTIONS -eq 'true' -and $env:RUNNER_OS -eq 'Windows' -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted') 'This security gate runs only in GitHub-hosted disposable Windows CI.'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$buildExe=Join-Path $root 'czkawka/target/release/krokiet.exe'
$stage=Join-Path $root 'release-staging'
$releaseZip=Join-Path $root 'krokiet-classic-release.zip'
$evidence=Join-Path $root 'security-evidence'
$base=Join-Path $env:RUNNER_TEMP ('r35a-release-audit-'+[Guid]::NewGuid().ToString('N'))
$copyZip=Join-Path $base 'krokiet-classic-release.zip'
$extracted=Join-Path $base 'extracted'
$logName='Microsoft-Windows-Windows Defender/Operational'
New-Item -ItemType Directory -Path $base,$evidence -Force | Out-Null
$passed=$false
$archiveHash='UNVERIFIED'
$fileCount=0
$binaryCount=0
$ref='none'
$failure=''
Start-Transcript -Path (Join-Path $evidence 'verification.log') -Force | Out-Null
try {
    Write-Host "BUILD_SHA=$env:GITHUB_SHA BUILD_RUN=$env:GITHUB_RUN_ID"
    $auditOnly=-not [string]::IsNullOrWhiteSpace($AuditExistingZip)
    if($auditOnly) {
        Require ($ExpectedSha256 -cmatch '^[A-Fa-f0-9]{64}$') 'Existing archive requires an explicit SHA-256.'
        $releaseZip=(Resolve-Path -LiteralPath $AuditExistingZip).Path
        Assert-Hash $releaseZip $ExpectedSha256.ToUpperInvariant()
        $ref='existing-archive'
    }else{
        Require (Test-Path -LiteralPath $buildExe -PathType Leaf) 'Missing built executable.'
        Require (Test-Path -LiteralPath $stage -PathType Container) 'Staged release directory missing.'
        Copy-Item -LiteralPath $buildExe -Destination (Join-Path $stage 'krokiet.exe') -Force
        $staged=@(Get-Inventory $stage)
        Require ($staged.Count -gt 1) 'Staged release incomplete.'
        if(Test-Path -LiteralPath $releaseZip){Remove-Item -LiteralPath $releaseZip -Force}
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $releaseZip -CompressionLevel Optimal -ErrorAction Stop
        $ref='built-candidate'
    }
    $archiveHash=File-Hash $releaseZip
    Copy-Item -LiteralPath $releaseZip -Destination $copyZip
    Assert-Hash $copyZip $archiveHash
    Safe-Expand $copyZip $extracted
    $inventory=@(Get-Inventory $extracted)
    $fileCount=$inventory.Count
    Require ($fileCount -gt 1) 'Incomplete extracted release.'
    if(-not $auditOnly){Assert-Inventory $staged $inventory}
    if($auditOnly){
        foreach($required in @('krokiet.exe','r35-czkawka-core-tests.exe','R35-AutoTest.cmd','R35-AutoTest.ps1','R35-AutoSafety.ps1','R35-AutoPerformance.ps1','R35-SingletonProfile.ps1','R34-RollingCache.ps1','R34-LocalReport.ps1','README-R35-AUTO.txt')){
            Require (Test-Path -LiteralPath (Join-Path $extracted $required) -PathType Leaf) "Required automated-test payload missing: $required"
        }
    }else{
        foreach($required in @('krokiet.exe','czkawka-core-tests.exe', '01-baseline.cmd', '02-direct-file-identity.cmd', '03-directory-identity-experimental.cmd', 'README-NAS-BENCHMARK.txt', 'R27-Profile.ps1', 'R28-WorkerProfile.ps1', 'R29-ShadowProfile.ps1', 'R30-ShadowProfile.ps1', 'R31-NativeProfile.ps1', 'R32-FreshnessProfile.ps1', 'R33-ScheduleProfile.ps1', 'R34-QueryProfile.ps1', 'R34-LocalReport.ps1', 'R34-RollingCache.ps1', 'R35-SingletonProfile.ps1', 'R36-TraversalProfile.ps1', 'R37-RetryProfile.ps1', 'R38-PrefixProfile.ps1', 'R39-RecoveryPairProfile.ps1', 'R40-WorkerReviewProfile.ps1', 'R41-CacheAuditProfile.ps1', 'R41-AutoSafety.ps1', 'R41-AutoPerformance.ps1', 'R41-AutoTest.ps1', 'R41-AutoTest.cmd', 'README-R41-AUTO.txt')){
            Require (Test-Path -LiteralPath (Join-Path $extracted $required) -PathType Leaf) "Required current payload missing: $required"
        }
        $executables=@(Get-ChildItem -LiteralPath $extracted -File -Recurse -Filter '*.exe')
        Require ($executables.Count -eq 2 -and @($executables | Where-Object {$_.Name -notin @('krokiet.exe','czkawka-core-tests.exe')}).Count -eq 0) 'Compact release must contain only the GUI and one core test executable.'
        Write-Host "R41_RELEASE_BYTES=$((Get-Item -LiteralPath $releaseZip).Length) SHARED_CORE_TEST_BYTES=$((Get-Item -LiteralPath (Join-Path $extracted 'czkawka-core-tests.exe')).Length)"
    }
    $inventory | Export-Csv -LiteralPath (Join-Path $evidence 'sha256-manifest.csv') -NoTypeInformation -Encoding UTF8
    "$archiveHash  krokiet-classic-release.zip" | Set-Content -LiteralPath (Join-Path $evidence 'release-sha256.txt') -Encoding ASCII
    $binaries=@(Get-ChildItem -LiteralPath $extracted -File -Recurse | Where-Object {$_.Extension -in '.exe','.dll','.sys'})
    $binaryCount=$binaries.Count
    Require ($binaryCount -ge 2) 'Expected main and test binaries are absent.'
    @($binaries | ForEach-Object {
        $sig=Get-AuthenticodeSignature -LiteralPath $_.FullName
        [pscustomobject]@{path=[IO.Path]::GetRelativePath($extracted,$_.FullName);status=[string]$sig.Status;signer=$(if($sig.SignerCertificate){$sig.SignerCertificate.Subject}else{''})}
    }) | Export-Csv -LiteralPath (Join-Path $evidence 'authenticode.csv') -NoTypeInformation
    Write-Host "AUDIT_INVENTORY files=$fileCount binaries=$binaryCount"

    $ready=$false
    for($i=1;$i -le 3;$i++) {
        try {
            Update-MpSignature -ErrorAction Stop
            $status=Get-MpComputerStatus -ErrorAction Stop
            Require ($status.AMServiceEnabled -and $status.AntivirusEnabled) 'Defender service inactive.'
            $ready=$true;break
        }catch{
            Write-Host "Defender signature refresh attempt $i failed: $($_.Exception.Message)"
            if($i -lt 3){Start-Sleep -Seconds (10*$i)}
        }
    }
    Require $ready 'Defender service or signature update unavailable.'
    $status | Select-Object AMServiceEnabled,AntivirusEnabled,RealTimeProtectionEnabled,AMProductVersion,AMEngineVersion,AntivirusSignatureVersion,AntivirusSignatureLastUpdated | Format-List | Out-Host
    $pref=Get-MpPreference -ErrorAction Stop
    Write-Host "INITIAL_ARCHIVE_SCANNING_DISABLED=$($pref.DisableArchiveScanning)"
    if($pref.DisableArchiveScanning) {
        # Strengthen protection on this disposable runner only.
        Set-MpPreference -DisableArchiveScanning $false -ErrorAction Stop
        $pref=Get-MpPreference -ErrorAction Stop
    }
    Require (-not $pref.DisableArchiveScanning) 'Archive scanning could not be enabled.'
    Write-Host 'ARCHIVE_SCANNING_ENABLED'
    $platform=Join-Path $env:ProgramData 'Microsoft\Windows Defender\Platform'
    $mp=@(Get-ChildItem -LiteralPath $platform -Directory | Sort-Object Name -Descending | ForEach-Object {Join-Path $_.FullName 'MpCmdRun.exe'} | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf}) | Select-Object -First 1
    if(-not $mp){$mp=Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'}
    Require (Test-Path -LiteralPath $mp -PathType Leaf) 'MpCmdRun missing.'
    # Microsoft documents that this *per-command diagnostic mode* scans
    # excluded paths and archives and reports results in command output.
    # Do not change exclusions or global remediation settings.
    $exclusionOutput=& $mp -CheckExclusion -Path $base 2>&1
    $exclusionCode=$LASTEXITCODE
    Write-Host "HOSTED_EXCLUSION_STATUS exit=$exclusionCode $exclusionOutput"
    Require ($exclusionCode -in 0,1) 'Exclusion check failed.'
    $controlDir=Join-Path $env:RUNNER_TEMP ('r35a-control-'+[Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $controlDir | Out-Null
    $control=Join-Path $controlDir 'control.txt'
    try {
        # Official harmless EICAR positive-control text. Never executed,
        # never distributed, outside release staging and scan directory.
        $test='X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
        Require ($test.Length -eq 68) 'Positive control string length differs.'
        [IO.File]::WriteAllText($control,$test,[Text.Encoding]::ASCII)
        $controlOutput=& $mp -Scan -ScanType 3 -File $control -DisableRemediation 2>&1
        $controlCode=$LASTEXITCODE
        $controlOutput | ForEach-Object {Write-Host $_}
        Assert-ControlScan ($controlOutput -join "`n") $controlCode
        Write-Host 'SCAN_ONLY_POSITIVE_CONTROL_PASSED'
    }finally{
        if(Test-Path -LiteralPath $control -PathType Leaf){Remove-Item -LiteralPath $control -Force}
        [IO.Directory]::Delete($controlDir)
    }
    $cursor=[long](Get-WinEvent -LogName $logName -MaxEvents 1 -ErrorAction Stop).RecordId
    $scanStart=Get-Date
    # Scan the exact binary-equivalent extracted payload and exact archive.
    $scanOutput=& $mp -Scan -ScanType 3 -File $base -DisableRemediation 2>&1
    $scanCode=$LASTEXITCODE
    $scanOutput | ForEach-Object {Write-Host $_}
    $scanOutput | Set-Content -LiteralPath (Join-Path $evidence 'scan-output.txt') -Encoding UTF8
    Write-Host "MPCMDRUN_EXIT=$scanCode elapsed_seconds=$([Math]::Round(((Get-Date)-$scanStart).TotalSeconds,1))"
    Assert-CleanScan ($scanOutput -join "`n") $scanCode
    $events=@(New-Events $cursor $logName)
    @($events | ForEach-Object {$_.ToXml()}) | Set-Content -LiteralPath (Join-Path $evidence 'defender-events.txt') -Encoding UTF8
    Require (@($events | Where-Object {$_.Id -in 1002,1006,1007,1008,1116,1117,1118,1119}).Count -eq 0) 'Unexpected cancellation/detection/remediation after positive control.'
    $token=Split-Path -Leaf $base
    $detections=@(Get-MpThreatDetection -ErrorAction Stop | Where-Object {(@($_.Resources) -join ' ') -like "*$token*"})
    Require ($detections.Count -eq 0) 'Defender recorded a detection for the release.'
    Assert-Inventory $inventory @(Get-Inventory $extracted)
    if(-not $auditOnly){Assert-Inventory $staged @(Get-Inventory $stage)}
    Assert-Hash $copyZip $archiveHash
    Assert-Hash $releaseZip $archiveHash
    Write-Host 'R35A_SECURITY_VERIFICATION_PASSED'
    $passed=$true
}catch{
    $failure=$_.Exception.Message
    Write-Host "R35A_SECURITY_VERIFICATION_FAILED: $failure"
}finally{
    @(
        "TimestampUtc=$([datetime]::UtcNow.ToString('o'))",
        "GitHubSha=$env:GITHUB_SHA",
        "GitHubRunId=$env:GITHUB_RUN_ID",
        "Mode=$ref",
        "Status=$(if($passed){'PASSED'}else{'FAILED_OR_UNVERIFIED'})",
        "ReleaseSHA256=$archiveHash",
        "ExtractedFiles=$fileCount",
        "BinaryFiles=$binaryCount",
        'Notes=EICAR positive control, exact archive and extracted file inventory verified; scan-only mode includes excluded files. Defender result is not a Google Safe Browsing clearance.',
        "Errors=$failure"
    ) | Set-Content -LiteralPath (Join-Path $evidence 'verification-summary.txt') -Encoding UTF8
    Stop-Transcript | Out-Null
}
if(-not $passed){exit 1}

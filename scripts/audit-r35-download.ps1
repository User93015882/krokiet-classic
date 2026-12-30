# Security audit of the original blocked R35 artifact. Never launch extracted
# files, change them, alter global protection/exclusions, or publish a replacement ZIP.
# Defender diagnostic scan-only mode ignores configured exclusions; neither
# the positive-control file nor the original artifact is ever executed.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$PSNativeCommandUseErrorActionPreference=$false
$expectedOuter='9FA5F92373FB7BCA46B7B90E11CB2A5F41C144DBBA033E25214CC242D14CF06D'
$expectedInner='2D861B7C64105B017CC2DC21D555F583245E48B717B21D6FECB8F38F7B009C67'
$artifactId='18264336476'
$evidence=Join-Path $env:GITHUB_WORKSPACE 'r35-audit-evidence'
$base=Join-Path $env:RUNNER_TEMP ('r35-original-audit-'+[Guid]::NewGuid().ToString('N'))
$outer=Join-Path $base 'krokiet-classic-windows.zip'
$outerDir=Join-Path $base 'outer'
$innerDir=Join-Path $base 'extracted'
$inner=Join-Path $outerDir 'krokiet-classic-release.zip'
$logName='Microsoft-Windows-Windows Defender/Operational'
New-Item -ItemType Directory -Path $base,$evidence | Out-Null
function Check([bool]$ok,[string]$message) { if(-not $ok) {throw $message} }
function Assert-Hash([string]$path,[string]$expected) {
    $actual=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    Check ($actual -ceq $expected) "Unexpected SHA-256 for $path"
    Write-Host "SHA256_VERIFIED $actual $([IO.Path]::GetFileName($path))"
}
function Safe-Expand([string]$archive,[string]$destination,[bool]$outerLayer) {
    $z=[IO.Compression.ZipFile]::OpenRead($archive)
    try {
        $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $bytes=0L
        foreach($entry in $z.Entries){
            $name=$entry.FullName.Replace('\','/')
            Check ($name -ne '' -and $name -notmatch '(^/|:|(^|/)\.\.?(/|$))') 'Unsafe archive path.'
            Check ($names.Add($name)) 'Duplicate archive path.'
            $attributes=$entry.ExternalAttributes
            Check ((($attributes -band 0x400) -eq 0) -and ((($attributes -shr 16) -band 0xf000) -ne 0xa000)) 'Reparse/symlink archive entry refused.'
            $bytes+=$entry.Length
            Check ($bytes -le 8GB -and $names.Count -le 5000) 'Archive limits exceeded.'
        }
        if($outerLayer) { Check ($names.Count -eq 1 -and $names.Contains('krokiet-classic-release.zip')) 'Unexpected outer archive contents.' }
        Write-Host "ZIP_ENTRIES count=$($names.Count) uncompressed_bytes=$bytes"
    } finally {$z.Dispose()}
    [IO.Compression.ZipFile]::ExtractToDirectory($archive,$destination)
}
function Get-Inventory {
    @(Get-ChildItem -LiteralPath $base -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        Check (($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) 'Unexpected reparse point in extracted release.'
        [pscustomobject]@{path=[IO.Path]::GetRelativePath($base,$_.FullName);length=$_.Length;sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}
    })
}
function New-Events([long]$cursor) {
    try {
        @(Get-WinEvent -LogName $logName -FilterXPath "*[System[EventRecordID > $cursor]]" -ErrorAction Stop)
    } catch {
        if($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*'){return}
        throw
    }
}
function Event-Data($event) {
    $xml=[xml]$event.ToXml()
    $map=@{}
    foreach($d in $xml.Event.EventData.Data){
        $map[$d.GetAttribute('Name')]=$d.InnerText
    }
    return $map
}
Start-Transcript -Path (Join-Path $evidence 'audit.log') -Force | Out-Null
$passed=$false
try {
    Write-Host 'Original R35 build run 52792898584, commit b5b7f663a0249876f2b3e4325d9494573f9cba80'
    # Refresh the vendor engine before bringing the untrusted ZIP onto this
    # disposable runner; preserve its normal remediation behavior.
    $ready=$false
    for($i=1;$i -le 3;$i++){
        try {
            Update-MpSignature -ErrorAction Stop
            $status=Get-MpComputerStatus -ErrorAction Stop
            Check ($status.AMServiceEnabled -and $status.AntivirusEnabled) 'Defender inactive.'
            $ready=$true;break
        } catch { Write-Host "Defender refresh attempt $i failed: $($_.Exception.Message)"; if($i -lt 3){Start-Sleep -Seconds 10} }
    }
    Check $ready 'Defender not ready.'
    $status | Select-Object AMServiceEnabled,AntivirusEnabled,RealTimeProtectionEnabled,AMProductVersion,AMEngineVersion,AntivirusSignatureVersion,AntivirusSignatureLastUpdated | Format-List | Out-Host
    $pref=Get-MpPreference
    Write-Host "INITIAL_ARCHIVE_SCANNING_DISABLED=$($pref.DisableArchiveScanning)"
    if($pref.DisableArchiveScanning){
        # This strengthens protection only on the disposable hosted runner.
        # Do not alter any exclusion, user machine, or real-time policy.
        Set-MpPreference -DisableArchiveScanning $false -ErrorAction Stop
        $pref=Get-MpPreference -ErrorAction Stop
    }
    Check (-not $pref.DisableArchiveScanning) 'Defender archive scanning could not be enabled.'
    Write-Host 'ARCHIVE_SCANNING_ENABLED'
    $platform=Join-Path $env:ProgramData 'Microsoft\Windows Defender\Platform'
    $mp=@(Get-ChildItem -LiteralPath $platform -Directory | Sort-Object Name -Descending | ForEach-Object {Join-Path $_.FullName 'MpCmdRun.exe'} | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf}) | Select-Object -First 1
    if(-not $mp){$mp=Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'}
    Check (Test-Path -LiteralPath $mp -PathType Leaf) 'MpCmdRun not found.'
    # Hosted images have broad exclusions. The vendor's documented
    # custom scan-only mode ignores file exclusions and scans archives.
    # It reports detections via output/exit status (not necessarily the
    # normal detection event log). Do NOT set global Defender preferences
    # to disable remediation or exclusions.
    $exclusionOutput=& $mp -CheckExclusion -Path $base 2>&1
    $exclusionCode=$LASTEXITCODE
    Write-Host "Hosted scan path exclusion status: $exclusionOutput (exit=$exclusionCode)"
    Check ($exclusionCode -in 0,1) 'Exclusion status unavailable.'
    # Positive control: the standard, harmless 68-byte EICAR test string
    # in a separate isolated directory. It is NOT an executable, and
    # proves detection with the very command flags used on the release.
    $controlDir=Join-Path $env:RUNNER_TEMP ('r35-scan-control-'+[Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $controlDir | Out-Null
    $control=Join-Path $controlDir 'control.txt'
    try {
        $test='X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
        Check ($test.Length -eq 68) 'Positive control has unexpected length.'
        [IO.File]::WriteAllText($control,$test,[Text.Encoding]::ASCII)
        $controlOutput=& $mp -Scan -ScanType 3 -File $control -DisableRemediation 2>&1
        $controlCode=$LASTEXITCODE
        $controlOutput | ForEach-Object { Write-Host $_ }
        Check ($controlCode -eq 2 -and ($controlOutput -join ' ') -match 'EICAR') 'Defender scan-only positive control did not identify EICAR; no release verdict.'
        Write-Host 'SCAN_ONLY_POSITIVE_CONTROL_PASSED'
    } finally {
        if(Test-Path -LiteralPath $control -PathType Leaf){Remove-Item -LiteralPath $control -Force}
        [IO.Directory]::Delete($controlDir)
    }
    # Cursor covers arrival and extraction as well as the explicit scan.
    $cursor=[long](Get-WinEvent -LogName $logName -MaxEvents 1 -ErrorAction Stop).RecordId
    Check (-not [string]::IsNullOrWhiteSpace($env:GH_TOKEN)) 'Missing read-only artifact token.'
    & curl.exe --fail --location --silent --show-error --retry 3 -H "Authorization: Bearer $env:GH_TOKEN" -H 'Accept: application/vnd.github+json' -o $outer "https://api.github.com/repos/$env:GITHUB_REPOSITORY/actions/artifacts/$artifactId/zip"
    Check ($LASTEXITCODE -eq 0) 'Original artifact retrieval failed.'
    Remove-Item Env:GH_TOKEN
    Assert-Hash $outer $expectedOuter
    Safe-Expand $outer $outerDir $true
    Assert-Hash $inner $expectedInner
    Safe-Expand $inner $innerDir $false
    $inventory=Get-Inventory
    Check ($inventory.Count -gt 2) 'Extracted inventory empty.'
    $inventory | Export-Csv -LiteralPath (Join-Path $evidence 'original-file-hashes.csv') -NoTypeInformation
    $binaries=@(Get-ChildItem -LiteralPath $innerDir -Recurse -File | Where-Object {$_.Extension -in '.exe','.dll','.sys'})
    Check ($binaries.Count -ge 2) 'Expected main and test executables.'
    @($binaries | ForEach-Object {
        $sig=Get-AuthenticodeSignature -LiteralPath $_.FullName
        [pscustomobject]@{path=[IO.Path]::GetRelativePath($innerDir,$_.FullName);status=[string]$sig.Status;signer=$(if($sig.SignerCertificate){$sig.SignerCertificate.Subject}else{''})}
    }) | Export-Csv -LiteralPath (Join-Path $evidence 'authenticode.csv') -NoTypeInformation
    Write-Host "Auditing $($inventory.Count) files including both archives and $($binaries.Count) executables/libraries."
    # All original unpacked files and both archive layers are in this
    # one directory. Scan-only expressly ignores configured exclusions,
    # even broad hosted-runner exclusions. No file in it is executed.
    $scanStart=Get-Date
    $scanOutput=& $mp -Scan -ScanType 3 -File $base -DisableRemediation 2>&1
    $code=$LASTEXITCODE
    $scanOutput | ForEach-Object { Write-Host $_ }
    $scanOutput | Set-Content -LiteralPath (Join-Path $evidence 'scan-output.txt') -Encoding UTF8
    Write-Host "MPCMDRUN_EXIT=$code elapsed_seconds=$([Math]::Round(((Get-Date)-$scanStart).TotalSeconds,1))"
    Check ($code -eq 0) 'Defender scan-only reported a detection or failed.'
    # With no remediation possible in scan-only mode, code 0 cannot be
    # explained by a successful remediation. Also require a completion
    # statement and refuse any explicit detection or error indicators.
    $scanText=$scanOutput -join "`n"
    Check ($scanText -match '(?im)scan (finished|completed)') 'Defender did not state that the scan completed.'
    Check ($scanText -notmatch '(?im)threat name\s*:|threat detected|malware detected|scan failed|scan error|error code\s*[:=]\s*(?!0x0(?:\s|$)|0(?:\s|$))') 'Scan output includes detection or error evidence.'
    # Normal event logs are supplementary only in this documented mode;
    # detection outcomes are reported directly by MpCmdRun.
    $allEvents=@(New-Events $cursor)
    @($allEvents | ForEach-Object { $_.ToXml() }) | Set-Content -LiteralPath (Join-Path $evidence 'defender-events.txt') -Encoding UTF8
    $threatEvents=@($allEvents | Where-Object {$_.Id -in 1006,1007,1008,1116,1117,1118,1119})
    Check ($threatEvents.Count -eq 0) 'Threat or remediation event after positive-control cleanup.'
    $token=Split-Path -Leaf $base
    $detections=@(Get-MpThreatDetection -ErrorAction Stop | Where-Object {(@($_.Resources) -join ' ') -like "*$token*"})
    Check ($detections.Count -eq 0) 'Threat detection associated with original files.'
    $after=Get-Inventory
    Check ((ConvertTo-Json -InputObject $inventory -Compress) -ceq (ConvertTo-Json -InputObject $after -Compress)) 'File inventory changed during verification.'
    Assert-Hash $outer $expectedOuter
    Assert-Hash $inner $expectedInner
    Write-Host 'ORIGINAL_ARTIFACT_AUDIT_PASSED'
    $passed=$true
} finally {
    @("OriginalArtifactId=$artifactId","OuterSHA256=$expectedOuter","InnerSHA256=$expectedInner","Result=$(if($passed){'NO_DEFENDER_DETECTION_SCAN_ONLY_POSITIVE_CONTROL_PASSED'}else{'FAILED_OR_UNVERIFIED'})",'No original binaries or scripts executed. Microsoft documented scan-only custom mode included excluded files; positive control required. No replacement download produced. Not a Google Safe Browsing clearance.') | Set-Content -LiteralPath (Join-Path $evidence 'result.txt')
    Stop-Transcript | Out-Null
}

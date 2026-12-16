# R14 Windows/Synology SMB resilience harness.
# One click; generates its own disposable test fixtures via the Rust core.
# Does NOT disconnect a NAS share, alter SMB ACLs, or touch existing user files.
$ErrorActionPreference = "Stop"
$base = Split-Path -Parent $MyInvocation.MyCommand.Path
$exe = Join-Path $base "r14-czkawka-core-tests.exe"
$parent = "W:\Incoming"
$out = Join-Path $base "R14-results"
New-Item -ItemType Directory -Path $out -Force | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$log = Join-Path $out "R14-$stamp.txt"
$summary = Join-Path $out "R14-$stamp.json"
function Write-Record([string]$message) {
    $message | Tee-Object -FilePath $log -Append
}
$results = [ordered]@{
    started = (Get-Date).ToString("o")
    fixture_parent = $parent
    baseline = "NOT_RUN"
    directory = "NOT_RUN"
    hardlink_support = "INSPECT_OUTPUT"
    missing_file_fallback = "NOT_RUN"
    renamed_parent_fallback = "NOT_RUN"
    delete_recreate = "NOT_RUN"
    share_disconnection = "NOT_TESTED_NEEDS_ISOLATED_SHARE"
    smb_acl_permission_denial = "NOT_TESTED_NEEDS_ISOLATED_TEST_ACCOUNT"
    simultaneous_enumeration_mutation = "NOT_TESTED_REQUIRES_DETERMINISTIC_RACE_HOOK"
}
try {
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw "Missing R13 test executable. Extract the complete release ZIP."
    }
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        throw "Cannot access W:\Incoming. Make sure the normal NAS drive is mapped."
    }
    $item = Get-Item -LiteralPath $parent -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Fixture parent is a reparse point; refusing to run."
    }
    Write-Record "R14 start $stamp; disposable fixtures only beneath W:\Incoming."
    $env:KROKIET_R13_FIXTURE_PARENT = $parent
    $env:KROKIET_R13_ACK = "disposable-fixtures-only"
    $env:KROKIET_PARITY_FINGERPRINT = "1"
    $env:KROKIET_V26Q_FAST_ROOT = ""
    $env:KROKIET_V26U_LARGE_DIR_LIST = ""
    foreach ($mode in @("baseline", "directory")) {
        $env:KROKIET_BENCHMARK_MODE = $mode
        $env:KROKIET_BENCHMARK_RUN_ID = "R13-$stamp-$mode"
        if ($mode -eq "directory") {
            $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT = $parent
            $env:KROKIET_V26L_DIRECTORY_ID_ROOT = $parent
            $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT = "1"
            $env:KROKIET_V26V_ID_TIMING = "1"
        } else {
            $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT = ""
            $env:KROKIET_V26L_DIRECTORY_ID_ROOT = ""
            $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT = ""
            $env:KROKIET_V26V_ID_TIMING = ""
        }
        Write-Record "START $mode"
        $lines = & $exe v26al_r13_smb_fixture_test --nocapture 2>&1 | Out-String
        Add-Content -LiteralPath $log -Value $lines
        if ($lines -match "R13_HARDLINK_UNSUPPORTED") { $results.hardlink_support = "SKIPPED_UNSUPPORTED_BY_SMB_OR_WINDOWS" }
        elseif ($lines -match "hardlink_created=true") { $results.hardlink_support = "CREATED_AND_EXERCISED" }
        if ($LASTEXITCODE -ne 0 -or $lines -notmatch "test result: ok") {
            $results[$mode] = "FAIL"
            throw "$mode failed: see $log"
        }
        $faultOutput = & $exe v26al_r14_ --nocapture 2>&1 | Out-String
        Add-Content -LiteralPath $log -Value $faultOutput
        if ($LASTEXITCODE -ne 0 -or $faultOutput -notmatch '3 passed; 0 failed') {
            $results[$mode] = "FAIL_R14_FAULT_TEST"
            throw "$mode R14 fault simulation failed: see $log"
        }
        foreach ($expected in @("missing_file_retained", "unavailable_parent_retained", "replacement_no_stale_result")) {
            if ($faultOutput -notmatch "R14_PASS $expected") {
                throw "$mode R14 missing PASS marker: $expected"
            }
        }
        $results.missing_file_fallback = "PASS"
        $results.renamed_parent_fallback = "PASS"
        $results.delete_recreate = "PASS"
        $results[$mode] = "PASS"
        Write-Record "PASS $mode including R14 deterministic fault checks"
    }
    Write-Record "R14 fixture and deterministic file disappearance tests passed. Real outage, ACL denial and concurrent enumeration remain NOT TESTED."
} catch {
    Write-Record ("FAIL: " + $_.Exception.Message)
} finally {
    $results.ended = (Get-Date).ToString("o")
    $results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $summary -Encoding UTF8
    Write-Record "Saved results: $summary"
    Remove-Item Env:KROKIET_R13_FIXTURE_PARENT -ErrorAction SilentlyContinue
    Remove-Item Env:KROKIET_R13_ACK -ErrorAction SilentlyContinue
    if ($results.baseline -ne "PASS" -or $results.directory -ne "PASS") { exit 1 }
}

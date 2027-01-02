# R22 automatic live-Synology fixture safety suite. Windows PowerShell 5.1.
# No production config/cache access, no existing NAS files modified, no map changes.
param([switch]$SelfTest,[string]$SuiteRoot='')
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path (Split-Path -Parent $PSCommandPath) "R27-Profile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R28-WorkerProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R29-ShadowProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R30-ShadowProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R31-NativeProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R32-FreshnessProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R33-ScheduleProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R34-QueryProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R35-SingletonProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R41-CacheAuditProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R38-PrefixProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R39-RecoveryPairProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R34-LocalReport.ps1")
function Require([bool]$ok,[string]$message){if(-not $ok){throw $message}}
function OneMatch([string]$inputText,[string]$pattern,[string]$description){
    $m=[regex]::Matches($inputText,$pattern,[Text.RegularExpressions.RegexOptions]::Multiline)
    Require ($m.Count -eq 1) "Expected exactly one $description; found $($m.Count)"
    return $m[0]
}
$cacheFiles=@('cache_duplicates_Blake3_prehash_120.bin','cache_duplicates_Blake3_120.bin')
$seedFiles=@($cacheFiles+@('cache_duplicates_Blake3_prehash_120.json','cache_duplicates_Blake3_120.json'))
function Read-Log([string]$path){
    Require (Test-Path -LiteralPath $path -PathType Leaf) "Required log missing: $([IO.Path]::GetFileName($path))"
    return [string](Get-Content -LiteralPath $path -Raw -Encoding UTF8)
}
function Expected-Action([string]$case,[string]$mode){
    if($case -in @('scope-fallback','cleanup-disabled')){return 'standard'}
    if($case -eq 'idle'){return 'idle'}
    if($case -in @('missing-marker','expired-marker','future-marker','malformed-marker','manual-full')){return 'full'}
    if($mode -eq 'reference'){return 'full'}
    return 'fast'
}
function Parse-Case([string]$case,[string]$mode,[string]$stdout,[string]$engine,[string]$checkpoint){
    [void](OneMatch $stdout 'test result: ok\. 1 passed; 0 failed;' 'single successful Rust test')
    $p=OneMatch $stdout ("(?m)\bR22_PASS case="+[regex]::Escape($case)+" mode="+[regex]::Escape($mode)+' groups=(\d+) members=(\d+) fingerprint=([a-f0-9]{64}|none) critical_error=(true|false)[ \t\r]*$') 'exact fixture membership oracle'
    $g=[int]$p.Groups[1].Value;$n=[int]$p.Groups[2].Value;$fp=$p.Groups[3].Value
    if($case -eq 'unavailable'){
        Require (($g -eq 0) -and ($n -eq 0) -and ($fp -eq 'none') -and ($p.Groups[4].Value -eq 'true')) 'Unavailable source was accepted as successful results.'
        return [pscustomobject][ordered]@{case=$case;mode=$mode;groups=$g;members=$n;fingerprint=$fp;critical_error=$true;cache_profiles=@();new_hashes=$null;legacy_hits=$null}
    }
    Require (($p.Groups[4].Value -eq 'false') -and ($g -gt 0) -and ($n -gt $g) -and ($fp -ne 'none')) 'Invalid successful fixture result.'
    $d=OneMatch $engine 'NAS_DIAG_V26O traversal .*?read_dir_failures=(\d+).*?file_type_failures=(\d+).*?metadata_failures=(\d+)' 'traversal diagnostics'
    Require (($d.Groups[1].Value -eq '0') -and ($d.Groups[2].Value -eq '0') -and ($d.Groups[3].Value -eq '0')) 'Traversal, type or metadata failure.'
    $h=OneMatch $checkpoint 'FULL_HASH_CACHE_SUMMARY\s+algorithm=Blake3 candidates=(\d+) legacy_hits=(\d+) sqlite_hits=(\d+) misses=(\d+) bytes_to_hash=(\d+)' 'BLAKE3 cache accounting'
    $candidates=[long]$h.Groups[1].Value;$legacy=[long]$h.Groups[2].Value;$sqlite=[long]$h.Groups[3].Value;$miss=[long]$h.Groups[4].Value;$bytes=[long]$h.Groups[5].Value
    Require (($candidates -eq $legacy+$sqlite+$miss) -and ($bytes -eq $miss*524288)) 'Hash accounting mismatch.'
    Require ($sqlite -eq 0) 'SQLite should be fresh for every test; unexpected checkpoint reuse.'
    $rows=@()
    if($case -eq 'seed'){
        Require (($legacy -eq 0) -and ($miss -gt 0)) 'Seed was not a fresh-cache scan.'
    }else{
        Require ($legacy -gt 0) 'Legacy cache was not exercised.'
        $expectedMin=@{warm=0;deleted=0;renamed=1;modified=2;added=3;outside=3;reconnected=3;idle=3;'missing-marker'=3;'expired-marker'=3;'future-marker'=3;'malformed-marker'=3;'manual-full'=3;'scope-fallback'=3;'cleanup-disabled'=3}[$case]
        Require ($miss -ge $expectedMin) 'Expected fresh full hashes for renamed, modified or new fixtures.'
        if($case -in @('warm','deleted')){Require ($miss -eq 0) 'Unchanged surviving files should be fully cached.'}
        foreach($file in $cacheFiles){
            $name=[regex]::Escape($file)
            $action=Expected-Action $case $mode
            [void](OneMatch $engine ("NAS_DIAG_R23 selection cache="+$name+' mode=(fast|full) action='+$action+' reason=\w+ ordinary_due=(true|false) marker_fresh=(true|false)') 'R23 production policy selection')
            $x=OneMatch $engine ("NAS_DIAG_R23 result cache="+$name+" action="+$action+' skipped_exists=(\d+) entries_before=(\d+) entries_after=(\d+)') 'R23 maintenance counters'
            $skip=[long]$x.Groups[1].Value;$before=[long]$x.Groups[2].Value;$after=[long]$x.Groups[3].Value
            Require ($before -gt 0) 'Missing seed cache records.'
            $outsideCount=0
            if($action -eq 'fast'){Require ($skip -gt 0) 'Fast production policy did not skip any scoped checks.'}
            else{Require ($skip -eq 0) 'Unexpected skip outside Fast policy.'}
            if($action -in @('fast','full')){
                $markerWritten=if($action -eq 'full'){'true'}else{'false'}
                [void](OneMatch $engine ("NAS_DIAG_R23 committed cache="+$name+" action="+$action+" full_marker_written="+$markerWritten) 'successful post-save maintenance commit')
            }else{
                Require ($engine -notmatch ("NAS_DIAG_R23 committed cache="+$name+" ")) 'Unmanaged action unexpectedly committed.'
            }
            $rows+= [pscustomobject][ordered]@{cache=$file;action=$action;skipped_exists=$skip;outside_scope=$outsideCount;entries_before=$before;entries_after=$after}
        }
    }
    return [pscustomobject][ordered]@{case=$case;mode=$mode;groups=$g;members=$n;fingerprint=$fp;critical_error=$false;cache_profiles=$rows;new_hashes=$miss;legacy_hits=$legacy}
}
function Equal-Case($a,$b){
    Require (($a.groups -eq $b.groups) -and ($a.members -eq $b.members) -and ($a.fingerprint -ceq $b.fingerprint) -and ($a.critical_error -eq $b.critical_error)) "Reference/Fast result mismatch in $($a.case)"
    if(-not $a.critical_error){
        Require ($a.cache_profiles.Count -eq 2 -and $b.cache_profiles.Count -eq 2) 'Missing profile counters.'
        for($i=0;$i -lt 2;$i++){Require ($a.cache_profiles[$i].entries_before -eq $b.cache_profiles[$i].entries_before) 'Reference/Fast seed mismatch.'}
    }
}
# Start the process directly with .NET, retaining the actual process handle.
# Start-Process -PassThru on Windows PowerShell 5.1 can return an object with
# no ExitCode for a very short console process, despite successful completion.
# Do not accept a missing or nonzero code as a successful scan.
function Invoke-CapturedProcess([string]$file,[string]$arguments,[string]$directory,[string]$stdout,[string]$stderr,[int]$timeout){
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=$file;$info.Arguments=$arguments;$info.WorkingDirectory=$directory
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $utf8=[Text.UTF8Encoding]::new($false)
    $info.StandardOutputEncoding=$utf8;$info.StandardErrorEncoding=$utf8
    $p=[Diagnostics.Process]::new();$p.StartInfo=$info
    $started=$false
    try{
        Require ($p.Start()) 'Could not start fixture process.'
        $started=$true;$script:running=$p
        [void]$p.Handle
        # Drain both streams concurrently; neither pipe can block the child.
        $outTask=$p.StandardOutput.ReadToEndAsync()
        $errTask=$p.StandardError.ReadToEndAsync()
        $timedOut=-not $p.WaitForExit($timeout)
        if($timedOut -and -not $p.HasExited){
            try{$p.Kill()}catch{if(-not $p.HasExited){throw}}
            Require ($p.WaitForExit(10000)) 'Timed-out fixture process did not stop.'
        }
        Require $p.HasExited 'Fixture process is still running.'
        $p.WaitForExit()
        $code=$p.ExitCode
        Require ($null -ne $code -and $code -is [int]) 'Fixture process did not provide an integer exit status.'
        Require ($outTask.Wait(10000) -and $errTask.Wait(10000)) 'Process output was not fully captured.'
        [IO.File]::WriteAllText($stdout,$outTask.Result,$utf8)
        [IO.File]::WriteAllText($stderr,$errTask.Result,$utf8)
        if($timedOut){throw 'Fixture scan timed out; suite stopped.'}
        return $code
    }finally{
        if($started -and -not $p.HasExited){
            try{$p.Kill();Require ($p.WaitForExit(10000)) 'Fixture process did not stop.'}catch{if(-not $p.HasExited){$script:unsafeRunning=$true}}
        }
        if(-not $started -or $p.HasExited){
            $p.Dispose();$script:running=$null
        }else{$script:unsafeRunning=$true}
    }
}
function Read-DiagnosticTail([string]$path,[int]$lines){
    try{
        if(-not (Test-Path -LiteralPath $path -PathType Leaf)){return '[not present]'}
        $item=Get-Item -LiteralPath $path -Force
        if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return '[reparse point refused]'}
        foreach($line in @(Get-Content -LiteralPath $path -Encoding UTF8 -Tail $lines)){
            $t=[string]$line
            if($t.Length -gt 900){$t=$t.Substring(0,900)+' [truncated]'}
            $t
        }
    }catch{return ('[diagnostic read failed: '+$_.Exception.Message+']')}
}
# R24 phases all reuse one owned local config + cache in fresh Rust processes.
# Marker aging changes only these copied test files; system time and production
# cache are never changed. The fixture content remains unchanged throughout.
function State-Snapshot([string]$cache){
    $out=[ordered]@{}
    foreach($name in $cacheFiles+@('cleaning_timestamps.json')){
        $file=if($name -eq 'cleaning_timestamps.json'){$name}else{"r23-full-$name.stamp"}
        $p=Join-Path $cache $file
        $out[$file]=if(Test-Path -LiteralPath $p -PathType Leaf){Assert-Regular $p;[string](Get-Content -LiteralPath $p -Raw)}else{'<missing>'}
    }
    return $out
}
function Set-TestWeekly([string]$cache,[long]$epoch){
    $ts=@($cacheFiles | ForEach-Object { @{cache_file_name=$_;last_cleaned_timestamp=$epoch} })
    @{timestamps=$ts} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $cache 'cleaning_timestamps.json') -Encoding ascii
}
function Set-TestFullAge([string]$cache,[long]$epoch){
    foreach($name in $cacheFiles){Set-Content -LiteralPath (Join-Path $cache "r23-full-$name.stamp") -Value $epoch -Encoding ascii}
}
function Parse-Persistent([string]$stage,[string]$action,[bool]$interrupt,[bool]$enabled,[int]$beforePending,[int]$afterPending,[bool]$override,[string]$stdout,[string]$engine){
    [void](OneMatch $stdout 'test result: ok\. 1 passed; 0 failed;' 'single successful R24 process')
    $e=([string]$enabled).ToLowerInvariant();$o=([string]$override).ToLowerInvariant()
    [void](OneMatch $stdout ("R24_STATE before enabled=$e pending=$beforePending override=$o") 'persistent state before scan')
    [void](OneMatch $stdout ("R24_STATE after enabled=$e pending=$afterPending override=$o") 'persistent state after scan')
    $fp=$null;$g=$null;$m=$null;$rows=@()
    if($interrupt){
        [void](OneMatch $stdout 'R24_INTERRUPTED verified=true' 'actual cooperative interruption')
        [void](OneMatch $engine 'NAS_DIAG_R24 test_interrupt_after_prehash_save' 'interruption after real prehash save')
        [void](OneMatch $engine 'NAS_DIAG_R24 scan_commit_rejected saved=1 stopped=true completed=false' 'deferred commit refusal')
        Require ($engine -notmatch 'NAS_DIAG_R23 committed cache=') 'Interrupted scan committed maintenance.'
        Require ($stdout -notmatch 'R22_PASS case=') 'Interrupted scan claimed completed results.'
    }else{
        $r=OneMatch $stdout 'R22_PASS case=reconnected mode=fast groups=(\d+) members=(\d+) fingerprint=([a-f0-9]{64}) critical_error=false' 'fixture exact membership'
        $g=[int]$r.Groups[1].Value;$m=[int]$r.Groups[2].Value;$fp=$r.Groups[3].Value
        Require ($g -eq 4 -and $m -eq 9) 'Unexpected persistent fixture membership.'
        foreach($file in $cacheFiles){
            $name=[regex]::Escape($file)
            if($action -eq 'standard' -and -not $override){
                [void](OneMatch $engine ("NAS_DIAG_R24 policy cache="+$name+' source=persistent mode=standard') 'persisted standard fallback')
                Require ($engine -notmatch ("NAS_DIAG_R23 selection cache="+$name+" ")) 'Unchecked preference unexpectedly selected a managed action.'
                $skip=0
            }else{
                $mode=if($override){'baseline'}elseif($action -eq 'full' -and $beforePending -gt 0){'full'}else{'fast'}
                if($action -eq 'standard' -and $override){$mode='baseline'}
                [void](OneMatch $engine ("NAS_DIAG_R23 selection cache="+$name+" mode="+$mode+" action="+$action+' reason=\w+ ordinary_due=(true|false) marker_fresh=(true|false)') 'persistent policy selection')
                $x=OneMatch $engine ("NAS_DIAG_R23 result cache="+$name+" action="+$action+' skipped_exists=(\d+) entries_before=(\d+) entries_after=(\d+)') 'persistent cache counters'
                $skip=[long]$x.Groups[1].Value
                if($action -eq 'fast'){Require ($skip -gt 0) 'No scoped Fast probes skipped.'}else{Require ($skip -eq 0) 'Non-Fast policy skipped probes.'}
            }
            if($action -in @('fast','full')){
                $w=if($action -eq 'full'){'true'}else{'false'}
                [void](OneMatch $engine ("NAS_DIAG_R23 committed cache="+$name+" action="+$action+" full_marker_written="+$w) 'deferred completed-scan commit')
                if($action -eq 'full' -and $beforePending -gt 0){
                    [void](OneMatch $engine ("NAS_DIAG_R24 full_request_ack cache="+$name+" acknowledged=true") 'durable request acknowledgement')
                }
            }else{
                Require ($engine -notmatch ("NAS_DIAG_R23 committed cache="+$name+" ")) 'Idle/Standard advanced managed state.'
            }
            $rows+=[pscustomobject]@{cache=$file;action=$action;skipped_exists=$skip}
        }
    }
    return [pscustomobject][ordered]@{stage=$stage;status='PASS';action=$action;interrupted=$interrupt;enabled=$enabled;pending_before=$beforePending;pending_after=$afterPending;override=$override;groups=$g;members=$m;fingerprint=$fp;cache_profiles=$rows}
}
function Assert-WorkerProfile([string]$engine,[string]$requested,[string]$scope,[int]$traversal,[int]$hardlink){
    [void](OneMatch $engine "NAS_DIAG_R25 profile stage=traversal requested=$requested scope=$scope workers=$traversal(?:\s|$)" 'R25 traversal profile')
    [void](OneMatch $engine "NAS_DIAG_R25 profile stage=hardlink requested=$requested scope=$scope workers=$hardlink(?:\s|$)" 'R25 hardlink profile')
    [void](OneMatch $engine "NAS_DIAG_V26C traversal_effective workers=$traversal(?:\s|$)" 'effective traversal pool')
    [void](OneMatch $engine "NAS_DIAG_V26C hardlink_effective workers=$hardlink(?:\s|$)" 'effective hardlink pool')
}
function Run-Persistent([string]$stage,[string]$operation,[string]$action,[bool]$enabled,[int]$beforePending,[int]$afterPending,[switch]$Interrupt,[switch]$Override,[switch]$Tuned,[switch]$Sparse,[switch]$Chunk,[string]$Independent='',[string]$Shadow='',[string]$TraversalShadow='',[string]$NativeTraversal='',[string]$Freshness='',[string]$DirectorySchedule='',[string]$QueryProfile='',[string]$SingletonProfile='',[string]$R36Refusal=''){
    $state.active_case=[ordered]@{case=$stage;mode='persistent';exit_code=$null};Save-Summary
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $caseDir=Join-Path $persistentRoot $stage
    [void](New-Item -ItemType Directory -Path $caseDir)
    $script:activeCaseDir=$caseDir
    $cache=$persistentCache;$config=$persistentConfig
    foreach($name in @('r22-engine.log','duplicate_checkpoint_events.log')){
        $old=Join-Path $cache $name
        Require (-not (Test-Path -LiteralPath $old)) 'Previous stage log not archived.'
    }
    $start=State-Snapshot $cache;$now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach($ev in @(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_R23_*' -or $_.Name -like 'KROKIET_R24_*' -or $_.Name -like 'KROKIET_R25_*' -or $_.Name -like 'KROKIET_R26_*' -or $_.Name -like 'KROKIET_R27_*' -or $_.Name -like 'KROKIET_R28_*' -or $_.Name -like 'KROKIET_R29_*' -or $_.Name -like 'KROKIET_R30_*' -or $_.Name -like 'KROKIET_R31_*' -or $_.Name -like 'KROKIET_R32_*' -or $_.Name -like 'KROKIET_R33_*' -or $_.Name -like 'KROKIET_R34_*' -or $_.Name -like 'KROKIET_R35_*' -or $_.Name -eq 'KROKIET_R21_CACHE_PROFILE' -or $_.Name -eq 'KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT'})){Remove-Item "Env:$($ev.Name)" -ErrorAction SilentlyContinue}
    $env:CZKAWKA_CACHE_PATH=$cache;$env:CZKAWKA_CONFIG_PATH=$config;$env:LOCALAPPDATA=$persistentApp
    $env:KROKIET_R22_CASE='reconnected';$env:KROKIET_R22_CACHE=$cache;$env:KROKIET_R22_CONFIG=$config
    $env:KROKIET_R23_TEST_ACTION=$action;$env:KROKIET_R23_TEST_LABEL='fast'
    $env:KROKIET_R24_TEST_STAGE=$stage;$env:KROKIET_R24_TEST_OP=$operation
    $env:KROKIET_BENCHMARK_RUN_ID="R21-R22-$nonce-r24-$stage"
    if($Interrupt){$env:KROKIET_R24_TEST_INTERRUPT='1'}
    if($Override){$env:KROKIET_R23_CACHE_POLICY='baseline'}
    if($Tuned){$env:KROKIET_R25_WORKER_PROFILE='6x4'}
    if($Chunk){$env:KROKIET_R27_SCHEDULE='single';$env:KROKIET_R27_PROFILE='1'}
    if($Independent){[void](Get-R28Workers $Independent);$env:KROKIET_R28_WORKER_PROFILE=$Independent;$env:KROKIET_R27_PROFILE='1'}
    if($R36Refusal){$env:KROKIET_R28_WORKER_PROFILE=$R36Refusal}
    if($Shadow){$env:KROKIET_R29_IDENTITY_SHADOW=$Shadow}
    if($TraversalShadow){$env:KROKIET_R30_TRAVERSAL_SHADOW=$TraversalShadow}
    if($NativeTraversal){$env:KROKIET_R31_NATIVE_TRAVERSAL=$NativeTraversal}
    if($Freshness){$env:KROKIET_R32_FRESHNESS_SHADOW=$Freshness}
    if($DirectorySchedule){$env:KROKIET_R33_HARDLINK_SCHEDULE=$DirectorySchedule}
    if($QueryProfile){$env:KROKIET_R34_QUERY_PROFILE=$QueryProfile}
    if($SingletonProfile){$env:KROKIET_R35_SINGLETON_PROFILE=$SingletonProfile}
    if($Sparse){
        $env:KROKIET_R26_IDENTITY_PROFILE='pair'
        $env:KROKIET_R26_TEST_PAIR='1'
    }
    $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
    Note "R36 persistent: $stage / $action"
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $code=Invoke-CapturedProcess $binary 'v26al_r22_run_owned_fixture_case --nocapture --test-threads=1' $here $stdout $stderr 180000
    $timer.Stop();$state.active_case.exit_code=$code
    Require ($code -eq 0) "R24 persistent process failed: $stage"
    $enginePath=Join-Path $cache 'r22-engine.log'
    $engine=Read-Log $enginePath
    $entry=Parse-Persistent $stage $action ([bool]$Interrupt) $enabled $beforePending $afterPending ([bool]$Override) (Read-Log $stdout) $engine
    if($NativeTraversal){
        $r31Scope=if($NativeTraversal -ne '1'){'invalid'}elseif($Tuned){'conflict'}else{'verified'}
        $r31=Read-R31Native $engine $r31Scope
        if($r31Scope -eq 'verified'){
            Require ($r31.dirs -gt 0 -and $r31.native_queries -gt 0) 'R31 owned fixture did not exercise a native query.'
            $identity=OneMatch $engine 'NAS_DIAG_V26L directory_identity queries=(\d+) errors=(\d+) file_hits=(\d+) per_file_fallbacks=(\d+)' 'independent R31 identity query'
            Require ([long]$identity.Groups[1].Value -gt 0 -and $identity.Groups[2].Value -eq '0') 'R31 owned fixture did not retain independent native identity lookup.'
        }
        $entry | Add-Member -NotePropertyName native_traversal -NotePropertyValue $r31
    }else{[void](Read-R31Native $engine 'absent')}
    if($QueryProfile){
        $r34Scope=if($QueryProfile -eq 'invalid'){'invalid'}elseif($Tuned){'conflict'}else{'verified'}
        $r34=Read-R34Query $engine $QueryProfile $r34Scope
        if($r34Scope -eq 'verified'){
            $id34=OneMatch $engine 'NAS_DIAG_V26L directory_identity queries=(\d+) errors=(\d+) file_hits=(\d+) per_file_fallbacks=(\d+)' 'R34 fixture identity'
            $direct34=OneMatch $engine 'NAS_DIAG_V26K direct_fallback attempts=(\d+) usable=(\d+) unusable=(\d+)' 'R34 fixture direct identity'
            $single34=OneMatch $engine 'NAS_DIAG_V26W direct_single_candidate_files=(\d+)' 'R34 fixture singleton'
            Assert-R34Accounting $r34 ([long]$id34.Groups[1].Value) ([long]$id34.Groups[2].Value) ([long]$single34.Groups[1].Value) ([long]$direct34.Groups[3].Value)
            Require ($r34.directory.dirs -gt 0 -and $r34.directory.errors -eq 0 -and $direct34.Groups[3].Value -eq '0') 'R34 fixture identity evidence incomplete.'
        }
        $entry | Add-Member -NotePropertyName query_profile -NotePropertyValue $r34
    }else{[void](Read-R34Query $engine 'default' 'absent')}
    if($SingletonProfile){
        $s35=if($SingletonProfile -eq 'invalid'){'invalid'}elseif($Tuned){'conflict'}else{'verified'}
        $r35=Read-R35Singleton $engine $SingletonProfile $s35
        if($s35 -eq 'verified'){
            $direct35=OneMatch $engine 'NAS_DIAG_V26K direct_fallback attempts=(\d+) usable=(\d+) unusable=(\d+)' 'R35 fixture direct identity'
            $single35=OneMatch $engine 'NAS_DIAG_V26W direct_single_candidate_files=(\d+)' 'R35 fixture singleton'
            Assert-R35Accounting $r35 ([long]$single35.Groups[1].Value) ([long]$direct35.Groups[3].Value)
        }
        $entry | Add-Member -NotePropertyName singleton_profile -NotePropertyValue $r35
    }else{[void](Read-R35Singleton $engine 'default' 'absent')}
    if($DirectorySchedule){
        $r33Scope=if($DirectorySchedule -ne 'directory'){'invalid'}elseif($Tuned){'conflict'}else{'verified'}
        $r33=Read-R33Schedule $engine $r33Scope
        if($r33Scope -eq 'verified'){
            $identity=OneMatch $engine 'NAS_DIAG_V26L directory_identity queries=(\d+) errors=(\d+) file_hits=(\d+) per_file_fallbacks=(\d+)' 'R33 fixture identity'
            $direct=OneMatch $engine 'NAS_DIAG_V26K direct_fallback attempts=(\d+) usable=(\d+) unusable=(\d+)' 'R33 fixture direct identity'
            $single=OneMatch $engine 'NAS_DIAG_V26W direct_single_candidate_files=(\d+)' 'R33 fixture singleton'
            Assert-R33Identity $r33 ([long]$direct.Groups[1].Value) ([long]$identity.Groups[1].Value) ([long]$identity.Groups[2].Value) ([long]$identity.Groups[3].Value) ([long]$identity.Groups[4].Value) ([long]$single.Groups[1].Value)
            Require ($r33.dir_queries -gt 0 -and $r33.dir_errors -eq 0 -and $direct.Groups[3].Value -eq '0') 'R33 live schedule fixture incomplete.'
        }
        $entry | Add-Member -NotePropertyName directory_schedule -NotePropertyValue $r33
    }else{[void](Read-R33Schedule $engine 'absent')}
    if($Freshness){
        $r32Scope=if($Freshness -ne '1'){'invalid'}elseif($Tuned){'conflict'}else{'verified'}
        $r32=Read-R32Evidence $engine $r32Scope
        if($r32Scope -eq 'verified'){
            Require ($r32.accepted -eq $r31.native_dirs -and $r32.queries -eq [long]$identity.Groups[1].Value -and $r32.queries -gt 0) 'R32 fixture source accounting differs.'
        }
        $entry | Add-Member -NotePropertyName freshness_shadow -NotePropertyValue $r32
    }else{[void](Read-R32Evidence $engine 'absent')}
    if($TraversalShadow){
        $r30Scope=if($TraversalShadow -ne '1'){'invalid'}elseif($Tuned){'conflict'}else{'verified'}
        $r30=Read-R30Shadow $engine $r30Scope
        if($r30Scope -eq 'verified'){
            Require ($r30.dirs -gt 0 -and $r30.native_queries -gt 0 -and $r30.identity_queries -gt 0) 'R30 owned fixture did not exercise shadow.'
        }
        $entry | Add-Member -NotePropertyName traversal_shadow -NotePropertyValue $r30
    }else{[void](Read-R30Shadow $engine 'absent')}
    if($Shadow){
        $shadowScope=if($Shadow -ne '1'){'invalid'}elseif($Tuned){'conflict'}else{'verified'}
        $shadowResult=Read-R29Shadow $engine $shadowScope
        if($shadowScope -eq 'verified'){Require ($shadowResult.all_match -and $shadowResult.dirs -gt 0) 'Owned fixture R29 metadata differs.'}
        $entry | Add-Member -NotePropertyName identity_shadow -NotePropertyValue $shadowResult
    }else{[void](Read-R29Shadow $engine 'absent')}
    if($R36Refusal){
        $r36Reason=if($Tuned){'conflict'}else{'invalid'}
        $r36Request=if($R36Refusal -eq '5x2'){'5x2'}else{'invalid'}
        Assert-WorkerProfile $engine $(if($Tuned){'6x4'}else{'default'}) $(if($Tuned){'fallback'}else{'not-requested'}) 4 2
        Assert-R28Workers $engine $r36Request 'fallback' $r36Reason 4 2
        $entry | Add-Member -NotePropertyName worker_profile -NotePropertyValue '4x2'
        $entry | Add-Member -NotePropertyName r36_refusal -NotePropertyValue ([pscustomobject]@{request=$r36Request;reason=$r36Reason;traversal=4;hardlinks=2})
    }elseif($Tuned){
        Assert-WorkerProfile $engine '6x4' 'verified' 6 4
        $entry | Add-Member -NotePropertyName worker_profile -NotePropertyValue '6x4'
    }elseif($Independent){
        $counts=Get-R28Workers $Independent
        Assert-WorkerProfile $engine 'default' 'not-requested' $counts.traversal $counts.hardlinks
        Assert-R28Workers $engine $Independent 'verified' 'verified' $counts.traversal $counts.hardlinks
        $profile=Read-R27Profile $engine 'default' 'not-requested' 2 $counts.traversal
        $entry | Add-Member -NotePropertyName worker_profile -NotePropertyValue $Independent
        $entry | Add-Member -NotePropertyName independent_worker_profile -NotePropertyValue ([pscustomobject]@{request=$Independent;scope='verified';traversal=$counts.traversal;hardlinks=$counts.hardlinks})
        $entry | Add-Member -NotePropertyName traversal_profile -NotePropertyValue $profile
    }else{$entry | Add-Member -NotePropertyName worker_profile -NotePropertyValue '4x2'}
    if($Sparse){
        Assert-WorkerProfile $engine 'default' 'not-requested' 4 2
        $x=OneMatch (Read-Log $stdout) 'R26_PAIR_ORACLE direct_supported=(true|false) distinct_members=true once_per_parent=true missing_fallback=true' 'R26 live exact identity, reuse and missing fallback oracle'
        $entry | Add-Member -NotePropertyName sparse_probe -NotePropertyValue ([pscustomobject]@{status='PASS';direct_supported=($x.Groups[1].Value -eq 'true');distinct_members=$true;once_per_parent=$true;missing_fallback=$true})
    }
    if($Chunk){
        Assert-WorkerProfile $engine 'default' 'not-requested' 4 2
        $profile=Read-R27Profile $engine 'single' 'verified' 1 4
        $entry | Add-Member -NotePropertyName traversal_profile -NotePropertyValue $profile
    }
    # Independent inspection of the actual persisted files, not log claims.
    $end=State-Snapshot $cache
    $weekly='cleaning_timestamps.json'
    foreach($name in $cacheFiles){
        $key="r23-full-$name.stamp"
        if($action -eq 'full' -and -not $Interrupt){
            $stamp=[long]$end[$key].Trim()
            Require ($stamp -ge $now -and $stamp -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) 'Full maintenance record not committed.'
        }else{Require ($start[$key] -ceq $end[$key]) 'Unexpected change to full-maintenance record.'}
    }
    if($action -in @('fast','full') -and -not $Interrupt){
        $timestamps=ConvertFrom-Json -InputObject $end[$weekly]
        foreach($file in $cacheFiles){
            $rows=@($timestamps.timestamps | Where-Object {$_.cache_file_name -eq $file})
            Require ($rows.Count -eq 1 -and [long]$rows[0].last_cleaned_timestamp -ge $now) 'Ordinary maintenance timestamp not committed.'
        }
    }else{
        Require ($start[$weekly] -ceq $end[$weekly]) 'Idle, interrupted or non-due standard scan advanced the weekly record.'
    }
    if(-not $Interrupt){
        $oracle=@($state.cases | Where-Object {$_.case -eq 'reconnected'})[0]
        Require ($entry.fingerprint -ceq $oracle.fingerprint) 'Persistent process results differ from the R23 exact membership.'
    }
    $entry | Add-Member -NotePropertyName wall_ms -NotePropertyValue $timer.ElapsedMilliseconds
    $entry | Add-Member -NotePropertyName records_before -NotePropertyValue $start
    $entry | Add-Member -NotePropertyName records_after -NotePropertyValue $end
    foreach($name in @('r22-engine.log','duplicate_checkpoint_events.log')){
        $p=Join-Path $cache $name
        if(Test-Path -LiteralPath $p -PathType Leaf){Move-Item -LiteralPath $p -Destination (Join-Path $caseDir $name)}
    }
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.persistent_scans+=$entry;$state.active_case=$null;$script:activeCaseDir=$null;Save-Summary
    Note "PASS persistent $stage pending=$afterPending"
}

if($SelfTest){
    R27-ProfileSelfTest
    R28-WorkerSelfTest
    R29-ShadowSelfTest
    R30-ShadowSelfTest
    R31-NativeSelfTest
    R32-FreshnessSelfTest
    R33-ScheduleSelfTest
    R34-QuerySelfTest
    R35-SingletonSelfTest
    $nl=[Environment]::NewLine;$fp='a'*64
    $stdout="R22_PASS case=warm mode=fast groups=4 members=9 fingerprint=$fp critical_error=false"+$nl+'test result: ok. 1 passed; 0 failed; 3 filtered out'
    $engine='NAS_DIAG_V26O traversal total_ms=1 read_dir_failures=0 file_type_failures=0 metadata_failures=0'
    foreach($f in $cacheFiles){
        $engine+=$nl+"NAS_DIAG_R23 selection cache=$f mode=fast action=fast reason=weekly_due ordinary_due=true marker_fresh=true"
        $engine+=$nl+"NAS_DIAG_R23 result cache=$f action=fast skipped_exists=10 entries_before=12 entries_after=12"
        $engine+=$nl+"NAS_DIAG_R23 committed cache=$f action=fast full_marker_written=false"
    }
    $checkpoint='FULL_HASH_CACHE_SUMMARY algorithm=Blake3 candidates=10 legacy_hits=10 sqlite_hits=0 misses=0 bytes_to_hash=0'
    $r=Parse-Case 'warm' 'fast' $stdout $engine $checkpoint
    Require ($r.groups -eq 4 -and $r.legacy_hits -eq 10 -and $r.cache_profiles.Count -eq 2) 'Warm self-test failed.'
    $bad=$false
    try{[void](Parse-Case 'warm' 'fast' $stdout ($engine.Replace('skipped_exists=10','skipped_exists=0')) $checkpoint)}catch{$bad=$true}
    Require $bad 'Unexercised Fast mode accepted.'
    $bad=$false
    try{[void](Parse-Case 'modified' 'fast' ($stdout.Replace('case=warm','case=modified')) $engine $checkpoint)}catch{$bad=$true}
    Require $bad 'Modified test accepted without new hashes.'
    $n=Parse-Case 'unavailable' 'reference' ('R22_PASS case=unavailable mode=reference groups=0 members=0 fingerprint=none critical_error=true'+$nl+'test result: ok. 1 passed; 0 failed;') '' ''
    Require $n.critical_error 'Unavailable self-test failed.'
    # Regression for the real seed: Rust puts the test name before R22_PASS.
    $seedOut="test tools::duplicate::core::v26al_r22_cache_safety_tests::v26al_r22_run_owned_fixture_case ... R22_PASS case=seed mode=reference groups=5 members=11 fingerprint=$fp critical_error=false"+$nl+'ok'+$nl+'test result: ok. 1 passed; 0 failed; 267 filtered out'
    $seedHash='FULL_HASH_CACHE_SUMMARY algorithm=Blake3 candidates=12 legacy_hits=0 sqlite_hits=0 misses=12 bytes_to_hash=6291456'
    $seed=Parse-Case 'seed' 'reference' $seedOut $engine $seedHash
    Require ($seed.groups -eq 5 -and $seed.members -eq 11 -and $seed.new_hashes -eq 12) 'Seed regression failed.'
    # Exercise real short-lived Windows processes, including a non-zero exit
    # and both output pipes. No Krokiet executable or NAS is used in self-test.
    $script:running=$null;$script:unsafeRunning=$false
    $temp=Join-Path ([IO.Path]::GetTempPath()) ('Krokiet_R22_ProcessTest_'+[Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $temp)
    try{
        $o=Join-Path $temp 'stdout.txt';$e=Join-Path $temp 'stderr.txt'
        for($i=0;$i -lt 3;$i++){
            $code=Invoke-CapturedProcess $env:ComSpec '/d /c "echo R22_STDOUT&echo R22_STDERR 1>&2&exit /b 0"' $temp $o $e 10000
            Require ($code -eq 0 -and (Read-Log $o) -match 'R22_STDOUT' -and (Read-Log $e) -match 'R22_STDERR') 'Fast process regression failed.'
        }
        $code=Invoke-CapturedProcess $env:ComSpec '/d /c "echo R22_FAILURE&exit /b 7"' $temp $o $e 10000
        Require ($code -eq 7 -and (Read-Log $o) -match 'R22_FAILURE') 'Nonzero-exit regression failed.'
        Require ((@(Read-DiagnosticTail $o 8) -join ' ') -match 'R22_FAILURE') 'Diagnostic-tail regression failed.'
    }finally{
        if(-not $script:unsafeRunning){
            foreach($name in @('stdout.txt','stderr.txt')){
                $p=Join-Path $temp $name
                if(Test-Path -LiteralPath $p -PathType Leaf){Remove-Item -LiteralPath $p}
            }
            [IO.Directory]::Delete($temp,$false)
        }
    }
    $interrupted="R24_STATE before enabled=true pending=2 override=false`nR24_STATE after enabled=true pending=2 override=false`nR24_INTERRUPTED verified=true`ntest result: ok. 1 passed; 0 failed;"
    $stopLog="NAS_DIAG_R24 test_interrupt_after_prehash_save`nNAS_DIAG_R24 scan_commit_rejected saved=1 stopped=true completed=false"
    $test=Parse-Persistent 'selftest' 'full' $true $true 2 2 $false $interrupted $stopLog
    Require $test.interrupted 'Interruption parser regression.'
    $bad=$false
    try{[void](Parse-Persistent 'selftest' 'full' $true $true 2 2 $false $interrupted ($stopLog+"`nNAS_DIAG_R23 committed cache=x"))}catch{$bad=$true}
    Require $bad 'Interrupted commit was accepted.'
    R41-CacheAuditSelfTest
    Write-Host 'R41 SAFETY SELFTEST PASS' 
    exit 0
}
function Assert-Dir([string]$path){
    $i=Get-Item -LiteralPath $path -Force
    Require ($i.PSIsContainer -and (($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0)) "Unsafe directory: $path"
}
function Assert-Local([string]$path){
    $p=[IO.Path]::GetFullPath($path)
    $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($p))
    Require ($drive.DriveType -eq [IO.DriveType]::Fixed) 'Extract the test release on a fixed local disk.'
    $i=Get-Item -LiteralPath $p -Force
    while($null -ne $i){Assert-Dir $i.FullName;$i=$i.Parent}
    return $p
}
function Assert-Share{
    $w=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'"
    Require ($null -ne $w) 'W: is not mapped in this non-administrator session.'
    Require (($w.DriveType -eq 4) -and (([string]$w.ProviderName).TrimEnd('\') -ieq '\\192.168.45.21\data')) 'W: is not the verified Synology data share.'
    Assert-Dir 'W:\Incoming'
}
function Assert-Regular([string]$path){
    $i=Get-Item -LiteralPath $path -Force
    Require ((-not $i.PSIsContainer) -and (($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0)) "Unsafe file: $path"
}
$here=Assert-Local (Split-Path -Parent $PSCommandPath)
$binary=Join-Path $here 'czkawka-core-tests.exe'
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$nonce=[Guid]::NewGuid().ToString('N')
$token=[Guid]::NewGuid().ToString('N')
$results=if($SuiteRoot){Join-Path (Assert-Local $SuiteRoot) 'safety'}else{Join-Path $here "R41-Safety-results-$stamp-$($nonce.Substring(0,8))"}
[void](New-Item -ItemType Directory -Path $results)
$report=Join-Path $results 'R41-Safety-summary.json'
$progress=Join-Path $results 'R41-Safety-progress.txt'
$root=Join-Path 'W:\Incoming' "Krokiet_R22_Test_$nonce"
$offline=$root+'_offline'
$outside=Join-Path 'W:\' "Incoming_R22_Test_$nonce"
$marker='.krokiet-r22-owned'
$createdIn=$false;$createdOut=$false;$running=$null;$unsafeRunning=$false;$seedCache=$null;$activeCaseDir=$null
$state=[ordered]@{status='STARTED';runner='R41-cache-audit-safety';started=(Get-Date).ToString('o');ended=$null;mapping='NOT_VERIFIED';fixture='NOT_CREATED';test_binary_sha256=$null;scans=@();cases=@();persistent_scans=@();freshness_mutation=$null;owned_schedule=$null;owned_query=$null;owned_prefix=$null;owned_pair=$null;owned_access=$null;local_access=$null;owned_cache_audit=$null;local_cache_audit=$null;cleanup='NOT_NEEDED';error=$null;error_location=$null;reporting_revision='R41';active_case=$null;failure_details=$null;network_test='Owned folder unavailable/restored; actual NAS or W: disconnection not performed';cache_policy='Fresh seed; identical legacy BLAKE3 prehash/full-hash caches; production caches untouched; fresh SQLite per scan'}
function Note([string]$message){Write-R34LocalProgress $progress $message}
function Save-Summary{Write-R34LocalReport $report ($state | ConvertTo-Json -Depth 10)}
$baseTime=[DateTime]::UtcNow.AddMinutes(-10)
$inManifest=@{'a1.dat'=1;'a2.dat'=1;'a3.dat'=1;'b1.dat'=2;'b2.dat'=2;'c1.dat'=3;'c2.dat'=3;'r1.dat'=4;'r2.dat'=4;'u1.dat'=5}
$outManifest=@{'o1.dat'=6;'o2.dat'=6}
function Fixture-Bytes([int]$tag){
    $data=New-Object byte[] 524288
    $data[262144]=[byte]$tag
    return ,$data
}
$hashes=@{}
for($i=1;$i -le 6;$i++){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$hashes[$i]=([BitConverter]::ToString($sha.ComputeHash([byte[]](Fixture-Bytes $i)))).Replace('-','')}finally{$sha.Dispose()}
}
function Assert-Owned([string]$dir){
    Assert-Share
    Require ($dir -ceq $root -or $dir -ceq $offline -or $dir -ceq $outside) 'Refusing non-fixture path.'
    Assert-Dir $dir
    $owner=Join-Path $dir $marker
    Assert-Regular $owner
    Require ([IO.File]::ReadAllText($owner) -ceq $token) 'Fixture ownership token mismatch.'
}
function Assert-Manifest([string]$dir,$manifest){
    Assert-Owned $dir
    $children=@(Get-ChildItem -LiteralPath $dir -Force)
    Require ($children.Count -eq $manifest.Count+1) "Fixture has unexpected or missing children: $dir"
    foreach($child in $children){
        Assert-Regular $child.FullName
        if($child.Name -ceq $marker){continue}
        Require ($manifest.ContainsKey($child.Name)) "Unexpected fixture filename: $($child.Name)"
        Require (($child.Length -eq 524288) -and ((Get-FileHash -LiteralPath $child.FullName -Algorithm SHA256).Hash -eq $hashes[[int]$manifest[$child.Name]])) "Fixture changed unexpectedly: $($child.Name)"
    }
}
function Create-File([string]$dir,[string]$name,[int]$tag){
    Assert-Owned $dir
    Require ($name -match '^[a-z][1-3]\.dat$') 'Unexpected fixture name.'
    $p=Join-Path $dir $name
    $f=[IO.File]::Open($p,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$data=[byte[]](Fixture-Bytes $tag);$f.Write($data,0,$data.Length)}finally{$f.Dispose()}
    [IO.File]::SetLastWriteTimeUtc($p,$baseTime)
}
function Create-Owned([string]$dir){
    Assert-Share
    Require ($dir -ceq $root -or $dir -ceq $outside) 'Refusing new fixture path.'
    Require (-not (Test-Path -LiteralPath $dir)) 'Fixture name collision.'
    [void](New-Item -ItemType Directory -Path $dir)
    if($dir -ceq $root){$script:createdIn=$true}else{$script:createdOut=$true}
    $owner=Join-Path $dir $marker
    $f=[IO.File]::Open($owner,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$b=[Text.Encoding]::ASCII.GetBytes($token);$f.Write($b,0,$b.Length)}finally{$f.Dispose()}
}
function Copy-Seed([string]$destination){
    foreach($name in $seedFiles){
        $p=Join-Path $script:seedCache $name
        Assert-Regular $p
        Copy-Item -LiteralPath $p -Destination (Join-Path $destination $name)
        Require ((Get-FileHash -LiteralPath $p).Hash -eq (Get-FileHash -LiteralPath (Join-Path $destination $name)).Hash) 'Seed copy differed.'
    }
}
function Run-Case([string]$case,[string]$mode){
    $script:activeCaseDir=$null
    $state.active_case=[ordered]@{case=$case;mode=$mode;exit_code=$null}
    Save-Summary
    if($case -eq 'unavailable'){
        Require (-not (Test-Path -LiteralPath $root)) 'Unavailable root still exists.'
        Assert-Manifest $offline $inManifest
    }else{Assert-Manifest $root $inManifest}
    Assert-Manifest $outside $outManifest
    $caseDir=Join-Path $results "$case-$mode"
    $cache=Join-Path $caseDir 'cache';$config=Join-Path $caseDir 'config';$app=Join-Path $caseDir 'localappdata'
    [void](New-Item -ItemType Directory -Path $caseDir)
    $script:activeCaseDir=$caseDir
    [void](New-Item -ItemType Directory -Path $cache,$config,$app)
    if($case -ne 'seed'){Copy-Seed $cache}
    $env:CZKAWKA_CACHE_PATH=$cache;$env:CZKAWKA_CONFIG_PATH=$config;$env:LOCALAPPDATA=$app
    $env:KROKIET_R22_NONCE=$nonce;$env:KROKIET_R22_TOKEN=$token;$env:KROKIET_R22_ACK='verified-synology-owned-fixtures-only'
    $env:KROKIET_R22_CASE=$case;$env:KROKIET_R22_CACHE=$cache;$env:KROKIET_R22_CONFIG=$config
    $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT='W:\Incoming';$env:KROKIET_V26L_DIRECTORY_ID_ROOT='W:\Incoming'
    $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1';$env:KROKIET_V26O_TRAVERSAL_DIAG='1'
    $env:KROKIET_TRAVERSAL_WORKERS='4';$env:KROKIET_HARDLINK_WORKERS='2'
    Remove-Item Env:KROKIET_R25_WORKER_PROFILE,Env:KROKIET_R26_IDENTITY_PROFILE,Env:KROKIET_R26_TEST_PAIR,Env:KROKIET_R27_SCHEDULE,Env:KROKIET_R27_PROFILE,Env:KROKIET_R28_WORKER_PROFILE,Env:KROKIET_R29_IDENTITY_SHADOW,Env:KROKIET_R30_TRAVERSAL_SHADOW,Env:KROKIET_R31_NATIVE_TRAVERSAL,Env:KROKIET_R32_FRESHNESS_SHADOW,Env:KROKIET_R33_HARDLINK_SCHEDULE,Env:KROKIET_R34_QUERY_PROFILE,Env:KROKIET_R35_SINGLETON_PROFILE -ErrorAction SilentlyContinue
    if($case -eq 'scope-fallback'){
        $env:KROKIET_R25_WORKER_PROFILE='6x4'
        $env:KROKIET_R26_IDENTITY_PROFILE='pair'
        $env:KROKIET_R27_SCHEDULE='single'
        $env:KROKIET_R28_WORKER_PROFILE=if($mode -eq 'fast'){'6x2'}else{'4x3'}
        $env:KROKIET_R29_IDENTITY_SHADOW='1'
        $env:KROKIET_R30_TRAVERSAL_SHADOW='1'
        $env:KROKIET_R31_NATIVE_TRAVERSAL='1'
        $env:KROKIET_R32_FRESHNESS_SHADOW='1'
        $env:KROKIET_R33_HARDLINK_SCHEDULE='directory'
        $env:KROKIET_R34_QUERY_PROFILE='baseline'
        $env:KROKIET_R35_SINGLETON_PROFILE='baseline'
    }
    $env:KROKIET_BENCHMARK_RUN_ID="R21-R22-$nonce-$case-$mode";$env:KROKIET_BENCHMARK_MODE='directory'
    Remove-Item Env:KROKIET_R21_CACHE_PROFILE,Env:KROKIET_V26X_SKIP_CACHE_EXISTS_ROOT -ErrorAction SilentlyContinue
    $action=Expected-Action $case $mode
    $env:KROKIET_R23_TEST_ACTION=$action;$env:KROKIET_R23_TEST_LABEL=$mode
    $env:KROKIET_R23_VERIFIED='verified-synology-data-share'
    $env:KROKIET_R23_CACHE_POLICY=if($mode -eq 'reference' -or $case -eq 'manual-full'){'full'}else{'fast'}
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if($case -notin @('seed','unavailable')){
        $freshWeekly=$case -in @('idle','missing-marker','expired-marker','future-marker','malformed-marker','manual-full')
        if($freshWeekly){
            $ts=@($cacheFiles | ForEach-Object { @{cache_file_name=$_;last_cleaned_timestamp=$now} })
            @{timestamps=$ts} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $cache 'cleaning_timestamps.json') -Encoding ascii
        }
        if($case -ne 'missing-marker'){
            $markerValue=if($case -eq 'expired-marker'){$now-29*86400}elseif($case -eq 'future-marker'){$now+86400}elseif($case -eq 'malformed-marker'){'bad-marker'}else{$now}
            foreach($name in $cacheFiles){Set-Content -LiteralPath (Join-Path $cache "r23-full-$name.stamp") -Value $markerValue -Encoding ascii}
        }
    }
    $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
    Note "Running $case / $mode"
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $code=Invoke-CapturedProcess $binary 'v26al_r22_run_owned_fixture_case --nocapture --test-threads=1' $here $stdout $stderr 180000
    $timer.Stop()
    $state.active_case.exit_code=$code
    Require ($code -eq 0) "R22 engine test failed ($case/$mode, exit $code); see failure_details in the summary."
    $engine=Read-Log (Join-Path $cache 'r22-engine.log')
    $checkpoint=''
    if($case -ne 'unavailable'){$checkpoint=Read-Log (Join-Path $cache 'duplicate_checkpoint_events.log')}
    $entry=Parse-Case $case $mode (Read-Log $stdout) $engine $checkpoint
    if($case -eq 'scope-fallback'){
        Assert-WorkerProfile $engine '6x4' 'fallback' 4 2
        $entry | Add-Member -NotePropertyName worker_profile -NotePropertyValue '6x4-refused-multiple-roots'
        [void](OneMatch $engine 'NAS_DIAG_R26 plan requested=pair scope=fallback pair_dirs=0(?:\s|$)' 'R26 multi-root refusal')
        [void](OneMatch $engine 'NAS_DIAG_R26 pair_summary attempts=0 successes=0 fallbacks=0 direct_calls=0 direct_ns=0(?:\s|$)' 'no R26 work outside scope')
        $entry | Add-Member -NotePropertyName sparse_profile -NotePropertyValue 'pair-refused-multiple-roots'
        Assert-R27Schedule $engine 'single' 'fallback' 2
        $entry | Add-Member -NotePropertyName traversal_schedule -NotePropertyValue 'single-refused-multiple-roots'
        $refused=if($mode -eq 'fast'){'6x2'}else{'4x3'}
        Assert-R28Workers $engine $refused 'fallback' 'scope' 4 2
        $entry | Add-Member -NotePropertyName independent_worker_profile -NotePropertyValue "$refused-refused-multiple-roots" 
        $entry | Add-Member -NotePropertyName identity_shadow -NotePropertyValue (Read-R29Shadow $engine 'scope')
        $entry | Add-Member -NotePropertyName traversal_shadow -NotePropertyValue (Read-R30Shadow $engine 'scope')
        $entry | Add-Member -NotePropertyName native_traversal -NotePropertyValue (Read-R31Native $engine 'scope')
        $entry | Add-Member -NotePropertyName freshness_shadow -NotePropertyValue (Read-R32Evidence $engine 'scope')
        $entry | Add-Member -NotePropertyName directory_schedule -NotePropertyValue (Read-R33Schedule $engine 'scope')
        $entry | Add-Member -NotePropertyName query_profile -NotePropertyValue (Read-R34Query $engine 'baseline' 'scope')
        $entry | Add-Member -NotePropertyName singleton_profile -NotePropertyValue (Read-R35Singleton $engine 'baseline' 'scope')
    }else{[void](Read-R34Query $engine 'default' 'absent');[void](Read-R35Singleton $engine 'default' 'absent')}
    if($case -eq 'unavailable'){
        foreach($name in $seedFiles){
            Require ((Get-FileHash -LiteralPath (Join-Path $cache $name)).Hash -eq (Get-FileHash -LiteralPath (Join-Path $script:seedCache $name)).Hash) 'Unavailable source modified seeded cache.'
        }
        Require (-not (Test-Path -LiteralPath (Join-Path $cache 'duplicate_checkpoint_events.log'))) 'Unavailable source unexpectedly began hashing.'
        Assert-Manifest $offline $inManifest
    }else{Assert-Manifest $root $inManifest}
    Assert-Manifest $outside $outManifest
    if($case -notin @('seed','unavailable')){
        foreach($name in $cacheFiles){
            $p=Join-Path $cache "r23-full-$name.stamp"
            $record=[string](Get-Content -LiteralPath $p -Raw)
            if($action -eq 'full'){
                $value=[long]$record.Trim()
                Require ($value -ge $now -and $value -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) 'Full marker was not refreshed.'
            }else{
                Require ($record.Trim() -eq [string]$markerValue) 'Fast, Idle or Standard unexpectedly changed full marker.'
            }
        }
    }
    $entry | Add-Member -NotePropertyName wall_ms -NotePropertyValue $timer.ElapsedMilliseconds
    $entry | Add-Member -NotePropertyName exit_code -NotePropertyValue $code
    $state.scans+= $entry
    $state.active_case=$null;$script:activeCaseDir=$null
    Save-Summary
    Note "PASS $case / $mode groups=$($entry.groups) members=$($entry.members)"
    if($case -eq 'seed'){$script:seedCache=$cache}
    return $entry
}
function Run-Pair([string]$case){
    $r=Run-Case $case 'reference'
    $f=Run-Case $case 'fast'
    Equal-Case $r $f
    $state.cases+= [pscustomobject][ordered]@{case=$case;status='PASS';groups=$f.groups;members=$f.members;fingerprint=$f.fingerprint;reference_new_hashes=$r.new_hashes;fast_new_hashes=$f.new_hashes}
    Save-Summary
}
function Cleanup-Owned([string]$dir,$manifest){
    Assert-Manifest $dir $manifest
    # Only individually verified owned files and marker; never recursive delete.
    foreach($name in $manifest.Keys){$p=Join-Path $dir $name;Assert-Regular $p;Remove-Item -LiteralPath $p}
    Remove-Item -LiteralPath (Join-Path $dir $marker)
    Require (@(Get-ChildItem -LiteralPath $dir -Force).Count -eq 0) 'Fixture changed during cleanup; leave directory.'
    [IO.Directory]::Delete($dir,$false)
}
$original=@{};$envKeys=@('CZKAWKA_CACHE_PATH','CZKAWKA_CONFIG_PATH','LOCALAPPDATA','DISABLE_FILE_LOGGING')
foreach($e in @(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_*' -or $_.Name -in $envKeys})){$original[$e.Name]=$e.Value}
try{
    Note 'R36 safety: 25 original and 88 persistent scans plus four real owned SMB and one local access test invocation.'
    $principal=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    Require (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) 'Run normally, not as administrator.'
    Require ((@(Get-Process -Name 'krokiet','r24-czkawka-core-tests','r29-czkawka-core-tests','r30-czkawka-core-tests','r31-czkawka-core-tests','r32-czkawka-core-tests','r33-czkawka-core-tests','r34-czkawka-core-tests','r35-czkawka-core-tests','r36-czkawka-core-tests','czkawka-core-tests' -ErrorAction SilentlyContinue)).Count -eq 0) 'Close Krokiet and any existing R22 test process.'
    Assert-Share;Assert-Regular $binary
    $state.mapping='VERIFIED_192.168.45.21_DATA'
    $state.test_binary_sha256=(Get-FileHash -LiteralPath $binary).Hash.ToLowerInvariant()
    foreach($e in @(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_*' -or $_.Name -in $envKeys})){if($e.Name -ne 'LOCALAPPDATA'){Remove-Item "Env:$($e.Name)" -ErrorAction SilentlyContinue}}
    Require (-not (Test-Path -LiteralPath $offline)) 'Offline fixture name collision.'
    Create-Owned $root;Create-Owned $outside
    foreach($name in $inManifest.Keys){Create-File $root $name $inManifest[$name]}
    foreach($name in $outManifest.Keys){Create-File $outside $name $outManifest[$name]}
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.fixture='CREATED_12_DISPOSABLE_FILES';Save-Summary
    [void](Run-Case 'seed' 'reference')
    Run-Pair 'warm'

    Assert-Manifest $root $inManifest
    Remove-Item -LiteralPath (Join-Path $root 'a3.dat');$inManifest.Remove('a3.dat')
    Run-Pair 'deleted'

    Assert-Manifest $root $inManifest
    [IO.File]::Move((Join-Path $root 'r2.dat'),(Join-Path $root 'r3.dat'))
    $inManifest.Remove('r2.dat');$inManifest['r3.dat']=4
    Run-Pair 'renamed'

    Assert-Manifest $root $inManifest
    $p=Join-Path $root 'b2.dat';$before=[IO.File]::GetLastWriteTimeUtc($p)
    $f=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$data=[byte[]](Fixture-Bytes 3);$f.Write($data,0,$data.Length)}finally{$f.Dispose()}
    $inManifest['b2.dat']=3
    [IO.File]::SetLastWriteTimeUtc($p,$baseTime.AddSeconds(30))
    Require (([IO.File]::GetLastWriteTimeUtc($p)-$before).TotalSeconds -ge 2) 'SMB modification timestamp did not change.'
    Run-Pair 'modified'

    Assert-Manifest $root $inManifest
    Create-File $root 'b3.dat' 2;$inManifest['b3.dat']=2
    Run-Pair 'added'

    Assert-Manifest $outside $outManifest
    Remove-Item -LiteralPath (Join-Path $outside 'o1.dat');$outManifest.Remove('o1.dat')
    Run-Pair 'outside'

    Assert-Manifest $root $inManifest
    Require (-not (Test-Path -LiteralPath $offline)) 'Offline fixture name collision.'
    [IO.Directory]::Move($root,$offline)
    try{Run-Pair 'unavailable'}finally{
        if(-not $unsafeRunning){
            Assert-Manifest $offline $inManifest
            Require (-not (Test-Path -LiteralPath $root)) 'Original fixture name unexpectedly exists; refuse restore.'
            [IO.Directory]::Move($offline,$root)
        }
    }
    Run-Pair 'reconnected'
    foreach($case in @('idle','missing-marker','expired-marker','future-marker','malformed-marker','manual-full','scope-fallback','cleanup-disabled')){
        $r=Run-Case $case 'fast'
        $state.cases+=[pscustomobject][ordered]@{case=$case;status='PASS';groups=$r.groups;members=$r.members;fingerprint=$r.fingerprint;expected_action=(Expected-Action $case 'fast')}
        Save-Summary
    }
    Require ($state.scans.Count -eq 25 -and $state.cases.Count -eq 16) 'Incomplete original suite.'
    $persistentRoot=Join-Path $results 'persistent'
    $persistentCache=Join-Path $persistentRoot 'cache';$persistentConfig=Join-Path $persistentRoot 'config';$persistentApp=Join-Path $persistentRoot 'localappdata'
    [void](New-Item -ItemType Directory -Path $persistentRoot)
    [void](New-Item -ItemType Directory -Path $persistentCache,$persistentConfig,$persistentApp)
    Copy-Seed $persistentCache
    Run-Persistent '01-initial-full' 'enable' 'full' $true 0 0
    Run-Persistent '02-next-launch-idle' 'none' 'idle' $true 0 0
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '03-week-due-fast' 'none' 'fast' $true 0 0
    Set-TestFullAge $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-86400)
    Run-Persistent '04-request-interrupted' 'request' 'full' $true 2 2 -Interrupt
    Run-Persistent '05-retry-request' 'none' 'full' $true 2 0
    Run-Persistent '06-request-not-sticky' 'none' 'idle' $true 0 0
    Set-TestFullAge $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-29*86400)
    Run-Persistent '07-full-28-day-due' 'none' 'full' $true 0 0
    Run-Persistent '08-disable' 'disable' 'standard' $false 0 0
    Run-Persistent '09-manual-while-standard' 'request' 'full' $false 2 0
    Run-Persistent '10-manual-one-shot-complete' 'none' 'standard' $false 0 0
    Run-Persistent '11-enable-again' 'enable' 'idle' $true 0 0
    Run-Persistent '12-baseline-override' 'none' 'standard' $true 0 0 -Override
    Run-Persistent '13-second-interruption' 'request' 'full' $true 2 2 -Interrupt
    Run-Persistent '14-cancel-pending' 'cancel' 'idle' $true 0 0
    Set-Content -LiteralPath (Join-Path $persistentConfig 'r24-nas-maintenance.json') -Value 'invalid JSON' -Encoding ascii
    Run-Persistent '15-invalid-preference' 'none' 'standard' $false 0 0
    Run-Persistent '16-repair-preference' 'enable' 'idle' $true 0 0
    Run-Persistent '17-tuned-idle' 'none' 'idle' $true 0 0 -Tuned
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '18-tuned-weekly-fast' 'none' 'fast' $true 0 0 -Tuned
    Run-Persistent '19-tuned-manual-full' 'request' 'full' $true 2 0 -Tuned
    Run-Persistent '20-pair-idle' 'none' 'idle' $true 0 0 -Sparse
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '21-pair-weekly-fast' 'none' 'fast' $true 0 0 -Sparse
    Run-Persistent '22-pair-manual-full' 'request' 'full' $true 2 0 -Sparse
    Run-Persistent '23-chunk-idle' 'none' 'idle' $true 0 0 -Chunk
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '24-chunk-weekly-fast' 'none' 'fast' $true 0 0 -Chunk
    Run-Persistent '25-chunk-manual-full' 'request' 'full' $true 2 0 -Chunk
    Run-Persistent '26-r28-3x2-idle' 'none' 'idle' $true 0 0 -Independent '3x2'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '27-r28-3x2-weekly-fast' 'none' 'fast' $true 0 0 -Independent '3x2'
    Run-Persistent '28-r28-3x2-manual-full' 'request' 'full' $true 2 0 -Independent '3x2'
    Run-Persistent '29-r28-4x3-idle' 'none' 'idle' $true 0 0 -Independent '4x3'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '30-r28-4x3-weekly-fast' 'none' 'fast' $true 0 0 -Independent '4x3'
    Run-Persistent '31-r28-4x3-manual-full' 'request' 'full' $true 2 0 -Independent '4x3'
    Run-Persistent '32-r28-4x4-idle' 'none' 'idle' $true 0 0 -Independent '4x4'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '33-r28-4x4-weekly-fast' 'none' 'fast' $true 0 0 -Independent '4x4'
    Run-Persistent '34-r28-4x4-manual-full' 'request' 'full' $true 2 0 -Independent '4x4'
    Run-Persistent '35-r29-shadow-idle' 'none' 'idle' $true 0 0 -Shadow '1'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '36-r29-shadow-weekly-fast' 'none' 'fast' $true 0 0 -Shadow '1'
    Run-Persistent '37-r29-shadow-manual-full' 'request' 'full' $true 2 0 -Shadow '1'
    Run-Persistent '38-r29-invalid-idle' 'none' 'idle' $true 0 0 -Shadow 'invalid'
    Run-Persistent '39-r29-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -Shadow '1'
    Run-Persistent '40-r30-shadow-idle' 'none' 'idle' $true 0 0 -TraversalShadow '1'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '41-r30-shadow-weekly-fast' 'none' 'fast' $true 0 0 -TraversalShadow '1'
    Run-Persistent '42-r30-shadow-manual-full' 'request' 'full' $true 2 0 -TraversalShadow '1'
    Run-Persistent '43-r30-invalid-idle' 'none' 'idle' $true 0 0 -TraversalShadow 'invalid'
    Run-Persistent '44-r30-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -TraversalShadow '1'
    Run-Persistent '45-r31-native-idle' 'none' 'idle' $true 0 0 -NativeTraversal '1'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '46-r31-native-weekly-fast' 'none' 'fast' $true 0 0 -NativeTraversal '1'
    Run-Persistent '47-r31-native-manual-full' 'request' 'full' $true 2 0 -NativeTraversal '1'
    Run-Persistent '48-r31-invalid-idle' 'none' 'idle' $true 0 0 -NativeTraversal 'invalid'
    Run-Persistent '49-r31-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -NativeTraversal '1'
    Run-Persistent '50-r32-shadow-idle' 'none' 'idle' $true 0 0 -NativeTraversal '1' -Freshness '1'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '51-r32-shadow-weekly-fast' 'none' 'fast' $true 0 0 -NativeTraversal '1' -Freshness '1'
    Run-Persistent '52-r32-shadow-manual-full' 'request' 'full' $true 2 0 -NativeTraversal '1' -Freshness '1'
    Run-Persistent '53-r32-invalid-idle' 'none' 'idle' $true 0 0 -NativeTraversal '1' -Freshness 'invalid'
    Run-Persistent '54-r32-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -NativeTraversal '1' -Freshness '1'
    Run-Persistent '55-r33-scheduled-idle' 'none' 'idle' $true 0 0 -DirectorySchedule 'directory'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '56-r33-scheduled-weekly-fast' 'none' 'fast' $true 0 0 -DirectorySchedule 'directory'
    Run-Persistent '57-r33-scheduled-manual-full' 'request' 'full' $true 2 0 -DirectorySchedule 'directory'
    Run-Persistent '58-r33-invalid-idle' 'none' 'idle' $true 0 0 -DirectorySchedule 'invalid'
    Run-Persistent '59-r33-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -DirectorySchedule 'directory'
    Run-Persistent '60-r34-baseline-idle' 'none' 'idle' $true 0 0 -QueryProfile 'baseline'
    Run-Persistent '61-r34-b128-idle' 'none' 'idle' $true 0 0 -QueryProfile 'b128'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '62-r34-b128-weekly-fast' 'none' 'fast' $true 0 0 -QueryProfile 'b128'
    Run-Persistent '63-r34-b128-manual-full' 'request' 'full' $true 2 0 -QueryProfile 'b128'
    Run-Persistent '64-r34-b256-idle' 'none' 'idle' $true 0 0 -QueryProfile 'b256'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '65-r34-b256-weekly-fast' 'none' 'fast' $true 0 0 -QueryProfile 'b256'
    Run-Persistent '66-r34-b256-manual-full' 'request' 'full' $true 2 0 -QueryProfile 'b256'
    Run-Persistent '67-r34-attrs-idle' 'none' 'idle' $true 0 0 -QueryProfile 'attrs'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '68-r34-attrs-weekly-fast' 'none' 'fast' $true 0 0 -QueryProfile 'attrs'
    Run-Persistent '69-r34-attrs-manual-full' 'request' 'full' $true 2 0 -QueryProfile 'attrs'
    Run-Persistent '70-r34-invalid-idle' 'none' 'idle' $true 0 0 -QueryProfile 'invalid'
    Run-Persistent '71-r34-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -QueryProfile 'b128'
    Run-Persistent '72-r35-baseline-idle' 'none' 'idle' $true 0 0 -SingletonProfile 'baseline'
    Run-Persistent '73-r35-exact-idle' 'none' 'idle' $true 0 0 -SingletonProfile 'exact'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '74-r35-exact-weekly-fast' 'none' 'fast' $true 0 0 -SingletonProfile 'exact'
    Run-Persistent '75-r35-exact-manual-full' 'request' 'full' $true 2 0 -SingletonProfile 'exact'
    Run-Persistent '76-r35-audit-idle' 'none' 'idle' $true 0 0 -SingletonProfile 'audit'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '77-r35-audit-weekly-fast' 'none' 'fast' $true 0 0 -SingletonProfile 'audit'
    Run-Persistent '78-r35-audit-manual-full' 'request' 'full' $true 2 0 -SingletonProfile 'audit'
    Run-Persistent '79-r35-invalid-idle' 'none' 'idle' $true 0 0 -SingletonProfile 'invalid'
    Run-Persistent '80-r35-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -SingletonProfile 'exact'
    Run-Persistent '81-r36-5x2-idle' 'none' 'idle' $true 0 0 -Independent '5x2'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '82-r36-5x2-weekly-fast' 'none' 'fast' $true 0 0 -Independent '5x2'
    Run-Persistent '83-r36-5x2-manual-full' 'request' 'full' $true 2 0 -Independent '5x2'
    Run-Persistent '84-r36-6x2-idle' 'none' 'idle' $true 0 0 -Independent '6x2'
    Set-TestWeekly $persistentCache ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-8*86400)
    Run-Persistent '85-r36-6x2-weekly-fast' 'none' 'fast' $true 0 0 -Independent '6x2'
    Run-Persistent '86-r36-6x2-manual-full' 'request' 'full' $true 2 0 -Independent '6x2'
    Run-Persistent '87-r36-invalid-idle' 'none' 'idle' $true 0 0 -R36Refusal '7x2'
    Run-Persistent '88-r36-conflict-idle' 'none' 'idle' $true 0 0 -Tuned -R36Refusal '5x2'
    Require ($state.persistent_scans.Count -eq 88) 'Persistent sequence incomplete.'  
    # Real SMB mutations use a new empty child of the verified owned fixture.
    # The Rust case explicitly removes only its own named files on success.
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=[ordered]@{case='r32-owned-mutation';mode='freshness';exit_code=$null};Save-Summary
    $caseDir=Join-Path $results 'r32-owned-mutation';[void](New-Item -ItemType Directory -Path $caseDir)
    $script:activeCaseDir=$caseDir
    $env:KROKIET_R32_FIXTURE_NONCE=$nonce;$env:KROKIET_R32_FIXTURE_TOKEN=$token
    $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
    Note 'R32: running real SMB freshness mutations in owned fixture.'
    $code=Invoke-CapturedProcess $binary 'r32_owned_smb_freshness --nocapture --test-threads=1' $here $stdout $stderr 180000
    $state.active_case.exit_code=$code
    Remove-Item Env:KROKIET_R32_FIXTURE_NONCE,Env:KROKIET_R32_FIXTURE_TOKEN -ErrorAction SilentlyContinue
    Require ($code -eq 0) 'R32 real SMB mutation test failed.'
    $state.freshness_mutation=Read-R32Mutation (Read-Log $stdout)
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=$null;$script:activeCaseDir=$null;Save-Summary   
    # Compare actual ordinary and scheduled hardlink reduction, including
    # missing-name/dir fallbacks and cross-directory hardlinks, on owned SMB.
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=[ordered]@{case='r33-owned-schedule';mode='schedule';exit_code=$null};Save-Summary
    $caseDir=Join-Path $results 'r33-owned-schedule';[void](New-Item -ItemType Directory -Path $caseDir)
    $script:activeCaseDir=$caseDir
    $env:KROKIET_R33_FIXTURE_NONCE=$nonce;$env:KROKIET_R33_FIXTURE_TOKEN=$token
    $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
    Note 'R33: real SMB cross-directory hardlink and unknown-identity parity test.'
    $code=Invoke-CapturedProcess $binary 'r33_owned_smb_schedule --nocapture --test-threads=1' $here $stdout $stderr 180000
    $state.active_case.exit_code=$code
    Remove-Item Env:KROKIET_R33_FIXTURE_NONCE,Env:KROKIET_R33_FIXTURE_TOKEN -ErrorAction SilentlyContinue
    Require ($code -eq 0) 'R33 real SMB schedule test failed.'
    $state.owned_schedule=Read-R33Owned (Read-Log $stdout)
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=$null;$script:activeCaseDir=$null;Save-Summary
    # Real multi-batch directory identity map and metadata-only advisory comparison.
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=[ordered]@{case='r34-owned-query';mode='query';exit_code=$null};Save-Summary
    $caseDir=Join-Path $results 'r34-owned-query';[void](New-Item -ItemType Directory -Path $caseDir)
    $script:activeCaseDir=$caseDir
    $env:KROKIET_R34_FIXTURE_NONCE=$nonce;$env:KROKIET_R34_FIXTURE_TOKEN=$token
    $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
    Note 'R34: comparing real SMB query buffers and attribute shadow with 421-entry disposable directory.'
    $code=Invoke-CapturedProcess $binary 'r34_owned_smb_query_parity --nocapture --test-threads=1' $here $stdout $stderr 300000
    $state.active_case.exit_code=$code
    Remove-Item Env:KROKIET_R34_FIXTURE_NONCE,Env:KROKIET_R34_FIXTURE_TOKEN -ErrorAction SilentlyContinue
    Require ($code -eq 0) 'R34 real SMB query test failed.'
    $state.owned_query=Read-R34Owned (Read-Log $stdout)
    $state.owned_prefix=Read-R38Owned (Read-Log $stdout)
    $state.owned_pair=Read-R39OwnedPair (Read-Log $stdout)
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=$null;$script:activeCaseDir=$null;Save-Summary
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=[ordered]@{case='r35-local-access';mode='access';exit_code=$null};Save-Summary
    $caseDir=Join-Path $results 'r35-local-access';[void](New-Item -ItemType Directory -Path $caseDir)
    $script:activeCaseDir=$caseDir
    $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
    Note 'R35: local full-rights access and sharing denial, fresh identity and reparse fixture.'
    $code=Invoke-CapturedProcess $binary 'r35_local_permission_and_fallback --nocapture --test-threads=1' $here $stdout $stderr 300000
    $state.active_case.exit_code=$code
    Require ($code -eq 0) 'R35 local permission fixture failed.'
    $state.local_access=Read-R35Local (Read-Log $stdout)
    $state.active_case=$null;$script:activeCaseDir=$null;Save-Summary
    $state.active_case=[ordered]@{case='r35-owned-access';mode='access';exit_code=$null};Save-Summary
    $caseDir=Join-Path $results 'r35-owned-access';[void](New-Item -ItemType Directory -Path $caseDir)
    $script:activeCaseDir=$caseDir
    $env:KROKIET_R35_FIXTURE_NONCE=$nonce;$env:KROKIET_R35_FIXTURE_TOKEN=$token
    $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
    Note 'R35: real SMB full-rights access, denial, fresh identity, hardlink and reparse fixture.'
    $code=Invoke-CapturedProcess $binary 'r35_owned_smb_permissions --nocapture --test-threads=1' $here $stdout $stderr 300000
    $state.active_case.exit_code=$code
    Remove-Item Env:KROKIET_R35_FIXTURE_NONCE,Env:KROKIET_R35_FIXTURE_TOKEN -ErrorAction SilentlyContinue
    Require ($code -eq 0) 'R35 owned access test failed.'
    $state.owned_access=Read-R35Owned (Read-Log $stdout)
    Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
    $state.active_case=$null;$script:activeCaseDir=$null;Save-Summary
    foreach($kind in @('LOCAL','OWNED')){
        Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
        $caseName="r41-cache-$($kind.ToLowerInvariant())"
        $state.active_case=[ordered]@{case=$caseName;mode='cache-audit';exit_code=$null};Save-Summary
        $caseDir=Join-Path $results $caseName;[void](New-Item -ItemType Directory -Path $caseDir)
        $script:activeCaseDir=$caseDir
        $stdout=Join-Path $caseDir 'stdout.txt';$stderr=Join-Path $caseDir 'stderr.txt'
        $test=if($kind -eq 'OWNED'){
            $env:KROKIET_R41_FIXTURE_NONCE=$nonce;$env:KROKIET_R41_FIXTURE_TOKEN=$token
            'r41_owned_smb_cache_grouping'
        }else{'r41_local_cache_grouping'}
        Note "R41: $kind grouped existence, replacement, alias and unavailable-directory shadow proof."
        $code=Invoke-CapturedProcess $binary "$test --nocapture --test-threads=1" $here $stdout $stderr 300000
        $state.active_case.exit_code=$code
        Remove-Item Env:KROKIET_R41_FIXTURE_NONCE,Env:KROKIET_R41_FIXTURE_TOKEN -ErrorAction SilentlyContinue
        Require ($code -eq 0) "R41 $kind fixture failed."
        $proof=Read-R41Fixture (Read-Log $stdout) $kind
        if($kind -eq 'OWNED'){$state.owned_cache_audit=$proof}else{$state.local_cache_audit=$proof}
        Assert-Manifest $root $inManifest;Assert-Manifest $outside $outManifest
        $state.active_case=$null;$script:activeCaseDir=$null;Save-Summary
    }
    $state.status='PASS_ALL_CASES'    
}catch{
    $state.status='STOPPED_OR_NOT_VERIFIED';$state.error=$_.Exception.Message;$state.error_location=Get-R34ErrorLocation $_
    $state.failure_details=[ordered]@{case=$(if($null -ne $state.active_case){$state.active_case.case}else{$null});last_completed_persistent=$(if($state.persistent_scans.Count -gt 0){$state.persistent_scans[-1].stage}else{$null});location=$state.error_location}
    Note ("STOPPED: "+$state.error)
    # Only logs from the isolated current fixture case; bounded and text-only.
    if($null -ne $activeCaseDir){
        $logDir=Join-Path $activeCaseDir 'cache'
        if($state.active_case.mode -eq 'persistent'){$logDir=$persistentCache}
        $state.failure_details=[ordered]@{
            case=$state.active_case.case;mode=$state.active_case.mode;exit_code=$state.active_case.exit_code;location=$state.error_location
            stdout_tail=@(Read-DiagnosticTail (Join-Path $activeCaseDir 'stdout.txt') 25)
            stderr_tail=@(Read-DiagnosticTail (Join-Path $activeCaseDir 'stderr.txt') 25)
            engine_tail=@(Read-DiagnosticTail (Join-Path $logDir 'r22-engine.log') 35)
            checkpoint_tail=@(Read-DiagnosticTail (Join-Path $logDir 'duplicate_checkpoint_events.log') 20)
        }
    }
}finally{
    if($null -ne $running -and -not $running.HasExited){
        try{$running.Kill();Require ($running.WaitForExit(10000)) 'Fixture process still running'}catch{$unsafeRunning=$true}
    }
    try{
        if($unsafeRunning){throw 'Fixture process may still be running; cleanup refused.'}
        if($createdIn){
            $a=Test-Path -LiteralPath $root;$b=Test-Path -LiteralPath $offline
            Require ($a -xor $b) 'Missing or ambiguous owned fixture; cleanup refused.'
            if($a){Cleanup-Owned $root $inManifest}else{Cleanup-Owned $offline $inManifest}
        }
        if($createdOut){Cleanup-Owned $outside $outManifest}
        if($createdIn -or $createdOut){$state.cleanup='PASS'}
    }catch{
        $state.cleanup='FAILED_MANUAL_REVIEW';$state.status='STOPPED_OR_NOT_VERIFIED'
        $msg=$_.Exception.Message
        if($null -eq $state.error){$state.error=$msg}else{$state.error+="; cleanup: $msg"}
        Note ("CLEANUP REFUSED: "+$msg)
    }
    $state.ended=(Get-Date).ToString('o');Save-Summary
    foreach($e in @(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_*' -or $_.Name -in $envKeys})){Remove-Item "Env:$($e.Name)" -ErrorAction SilentlyContinue}
    foreach($key in $original.Keys){Set-Item "Env:$key" $original[$key]}
    Note ("FINAL "+$state.status+" cleanup="+$state.cleanup)
    Note "Upload only $report"
}
if($state.status -ne 'PASS_ALL_CASES'){exit 1}
exit 0


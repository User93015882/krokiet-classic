# R34 full R33 regression and eight balanced four-profile SMB query blocks. Windows PowerShell 5.1.
# Uses the existing release GUI CLI, not synthetic key presses.
# All benchmark writes are confined to a new local results directory.
param([switch]$SelfTest,[string]$SuiteRoot='')
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest

. (Join-Path (Split-Path -Parent $PSCommandPath) "R27-Profile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R28-WorkerProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R29-ShadowProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R30-ShadowProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R31-NativeProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R32-FreshnessProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R33-ScheduleProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R34-QueryProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R34-LocalReport.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R34-RollingCache.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R35-SingletonProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R36-TraversalProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R37-RetryProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R38-PrefixProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R39-RecoveryPairProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R40-WorkerReviewProfile.ps1")
. (Join-Path (Split-Path -Parent $PSCommandPath) "R41-CacheAuditProfile.ps1")
function Require([bool]$condition,[string]$message){
    if(-not $condition){throw $message}
}
function OneMatch([string]$inputText,[string]$pattern,[string]$description){
    $matchesFound=[regex]::Matches($inputText,$pattern,[Text.RegularExpressions.RegexOptions]::Multiline)
    Require ($matchesFound.Count -eq 1) "Expected exactly one $description; found $($matchesFound.Count)"
    return $matchesFound[0]
}
function Capture([string]$log,[string]$pattern,[string]$description){
    $m=OneMatch $log $pattern $description
    return [int64]$m.Groups[1].Value
}
function Parse-Run([string]$runId,[string]$mode,[string]$stages,[string]$engine,[string]$parity,[string]$checkpoint,[switch]$Warmup,[switch]$UnverifiedAttempt,[switch]$UnverifiedWarmup){
    $escaped=[regex]::Escape($runId)
    # The CLI --exit path can close before the GUI stage logger flushes.
    # Use core duration consistently for every run, not only as a fallback.
    $done=OneMatch $engine '(?m)^.*\[czkawka_core::tools::duplicate::traits\][^\r\n]* - find_duplicates: Done in (\d+(?:\.\d+)?)(ms|s)[ \t\r]*$' 'completed duplicate engine scan'
    $elapsed=[double]::Parse($done.Groups[1].Value,[Globalization.CultureInfo]::InvariantCulture)
    $end=[int64][Math]::Round($(if($done.Groups[2].Value -eq 's'){$elapsed*1000}else{$elapsed}))
    Require ($end -gt 0) 'Invalid engine scan duration.'
    $guiEnds=[regex]::Matches($stages,'(?m)\bSCAN_ENDED\s+stage=scan duration_ms=(\d+)[ \t\r]*$')
    Require ($guiEnds.Count -le 1) 'Multiple GUI scan completion records.'
    $guiEnd=$null
    if($guiEnds.Count -eq 1){$guiEnd=[int64]$guiEnds[0].Groups[1].Value}
    $start=OneMatch $engine ("NAS_BENCHMARK_CONFIG run_id="+$escaped+' requested=directory effective=directory label_matches=true pid=\d+ candidate_files=(\d+) direct_matches=(\d+) directory_matches=(\d+)') 'verified engine mode'
    Require (($start.Groups[1].Value -eq $start.Groups[2].Value) -and ($start.Groups[1].Value -eq $start.Groups[3].Value)) 'Not all hard-link candidates were inside the verified NAS root.'
    $p=OneMatch $parity ("(?m)^run_id="+$escaped+' mode=directory groups=(\d+) members=(\d+) blake3=([a-f0-9]{64})\s*$') 'duplicate membership fingerprint'
    Require (([int]$p.Groups[1].Value -gt 0) -and ([int]$p.Groups[2].Value -gt [int]$p.Groups[1].Value)) 'Empty or invalid duplicate groups.'
    $engineParity=OneMatch $engine ("NAS_RESULT_PARITY run_id="+$escaped+' mode=directory groups=(\d+) members=(\d+) blake3=([a-f0-9]{64})(?:\s|$)') 'engine duplicate membership fingerprint'
    Require (($engineParity.Groups[1].Value -eq $p.Groups[1].Value) -and ($engineParity.Groups[2].Value -eq $p.Groups[2].Value) -and ($engineParity.Groups[3].Value -ceq $p.Groups[3].Value) -and ($engineParity.Index -lt $done.Index)) 'Engine completion and duplicate parity disagree.'
    $pre=Capture $stages 'STAGE_END\s+stage=Duplicate\(LoadingPreHashCache\(Loading\)\) duration_ms=(\d+)' 'prehash cache stage'
    $full=Capture $stages 'STAGE_END\s+stage=Duplicate\(LoadingHashCache\(Loading\)\) duration_ms=(\d+)' 'full hash cache stage'
    $trav=Capture $stages 'STAGE_END\s+stage=CollectingFiles\(Size\) duration_ms=(\d+)' 'directory stage'
    $hard=Capture $stages 'STAGE_END\s+stage=Duplicate\(HidingHardLinks\) duration_ms=(\d+)' 'hard-link stage'
    $d=OneMatch $engine 'NAS_DIAG_V26O traversal .*?read_dir_failures=(\d+).*?file_type_failures=(\d+).*?metadata_failures=(\d+)' 'traversal diagnostics'
    Require (($d.Groups[1].Value -eq '0') -and ($d.Groups[2].Value -eq '0') -and ($d.Groups[3].Value -eq '0')) 'Traversal or metadata failure; refusing timing comparison.'
    $identity=OneMatch $engine 'NAS_DIAG_V26L directory_identity queries=(\d+) errors=(\d+) file_hits=(\d+) per_file_fallbacks=(\d+)' 'identity diagnostics'
    Require ($identity.Groups[2].Value -eq '0' -or ($Warmup -and $UnverifiedWarmup)) 'Directory identity had errors.'
    $nativeMode=$mode -in @('r31-native-idle','r32-base-idle','r32-shadow-idle')
    $r31=Read-R31Native $engine $(if($nativeMode){'verified'}else{'absent'})
    $freshMode=$mode -eq 'r32-shadow-idle'
    $r32=Read-R32Evidence $engine $(if($freshMode){'verified'}else{'absent'})
    if($freshMode){
        Require ($r32.accepted -eq $r31.native_dirs -and $r32.queries -eq [long]$identity.Groups[1].Value) 'R32 independent reference accounting differs.'
    }
    $traversalShadowMode=$mode -eq 'r30-shadow-idle'
    $r30=Read-R30Shadow $engine $(if($traversalShadowMode){'verified'}else{'absent'})
    if($traversalShadowMode){
        Require ($r30.identity_queries -eq [long]$identity.Groups[1].Value) 'R30 identity coverage differs from live native queries.'
    }
    $shadowMode=$mode -eq 'r29-shadow-idle'
    $shadow=Read-R29Shadow $engine $(if($shadowMode){'verified'}else{'absent'})
    if($shadowMode){
        Require ($shadow.dirs -eq [long]$identity.Groups[1].Value) 'Shadow coverage differs from native query count.'
        Require ($shadow.candidates -eq ([long]$identity.Groups[3].Value + [long]$identity.Groups[4].Value - (Capture $engine 'NAS_DIAG_V26W direct_single_candidate_files=(\d+)' 'shadow singleton count'))) 'Shadow candidate count disagrees with identity accounting.'
    }
    $pairMode=$mode -in @('pair-idle','r39-pair-direct-idle')
    $pairRequested=if($pairMode){'pair'}else{'default'}
    $pairScope=if($pairMode){'verified'}else{'not-requested'}
    $plan=OneMatch $engine "NAS_DIAG_R26 plan requested=$pairRequested scope=$pairScope pair_dirs=(\d+)(?:\s|$)" 'R26 pair plan'
    $pair=OneMatch $engine 'NAS_DIAG_R26 pair_summary attempts=(\d+) successes=(\d+) fallbacks=(\d+) direct_calls=(\d+) direct_ns=(\d+)' 'R26 pair summary'
    $planned=[long]$plan.Groups[1].Value;$attempts=[long]$pair.Groups[1].Value
    $successes=[long]$pair.Groups[2].Value;$fallbacks=[long]$pair.Groups[3].Value;$directCalls=[long]$pair.Groups[4].Value
    Require ($attempts -eq $planned -and $attempts -eq $successes+$fallbacks) 'Pair planner/lookup accounting differs.'
    Require ($directCalls -ge 2*$successes -and $directCalls -le 2*$attempts) 'Invalid direct identity probe count.'
    if(-not $pairMode){Require ($planned -eq 0 -and $directCalls -eq 0) 'Default unexpectedly used R26.'}
    Require (([long]$identity.Groups[1].Value+$successes) -gt 0) 'No native or pair identity lookup was exercised.'
    $nativeTime=OneMatch $engine 'NAS_DIAG_V26V identity_call_timing timed_queries=(\d+) query_total_ms=(\d+(?:\.\d+)?) query_mean_ms=(\d+(?:\.\d+)?) query_max_ms=(\d+(?:\.\d+)?)' 'native identity latency'
    Require ([long]$nativeTime.Groups[1].Value -eq [long]$identity.Groups[1].Value) 'Native timing count differs.'
    $direct=OneMatch $engine 'NAS_DIAG_V26K direct_fallback attempts=(\d+) usable=(\d+) unusable=(\d+)' 'all identity results'
    $identityReliability=Read-R37IdentityEvidence $engine ([long]$direct.Groups[1].Value) ([long]$direct.Groups[2].Value) ([long]$direct.Groups[3].Value)
    Require ($direct.Groups[1].Value -eq $start.Groups[1].Value) 'Incomplete file identity coverage.'
    Require ($identityReliability.unusable -eq 0 -or ($UnverifiedAttempt -and -not $Warmup) -or ($Warmup -and $UnverifiedWarmup)) 'Unusable file identities; strict pass refused.' 
    Require ([long]$identity.Groups[3].Value+[long]$identity.Groups[4].Value -eq [long]$direct.Groups[1].Value) 'Identity source accounting differs.'
    $singleton=Capture $engine 'NAS_DIAG_V26W direct_single_candidate_files=(\d+)' 'singleton count'
    $prefixProfile=if($mode -match '^r38-(baseline|audit)-idle$'){$Matches[1]}else{'default'}
    $r38=Read-R38Prefix $engine $prefixProfile ([long]$identity.Groups[1].Value) ([long]$direct.Groups[1].Value) $singleton
    $qprofile=if($mode -match '^r34-(baseline|b128|b256|attrs)-idle$'){$Matches[1]}else{'default'}
    $r34=Read-R34Query $engine $qprofile $(if($qprofile -ne 'default'){'verified'}else{'absent'})
    if($qprofile -ne 'default'){
        Assert-R34Accounting $r34 ([long]$identity.Groups[1].Value) ([long]$identity.Groups[2].Value) $singleton ([long]$direct.Groups[3].Value)
        Require ($r34.directory.dirs -gt 0 -and $r34.singleton.files -gt 0 -and $r34.directory.errors -eq 0 -and ($r34.singleton.unknown -eq 0 -or ($UnverifiedAttempt -and $r34.singleton.unknown -le $identityReliability.unusable))) 'R34 query or singleton coverage incomplete.'
    }
    $sprofile=if($mode -match '^r35-(baseline|exact|audit)-idle$'){$Matches[1]}else{'default'}
    $r35=Read-R35Singleton $engine $sprofile $(if($sprofile -ne 'default'){'verified'}else{'absent'})
    if($sprofile -ne 'default'){
        Assert-R35Accounting $r35 $singleton ([long]$direct.Groups[3].Value)
        Require ($r35.singleton.files -gt 0 -and ($r35.singleton.unknown -eq 0 -or ($UnverifiedAttempt -and $r35.singleton.unknown -le $identityReliability.unusable))) 'R35 singleton coverage incomplete.'
    }
    $scheduledMode=$mode -eq 'r33-scheduled-idle'
    $r33=Read-R33Schedule $engine $(if($scheduledMode){'verified'}else{'absent'})
    if($scheduledMode){
        Assert-R33Identity $r33 ([long]$direct.Groups[1].Value) ([long]$identity.Groups[1].Value) ([long]$identity.Groups[2].Value) ([long]$identity.Groups[3].Value) ([long]$identity.Groups[4].Value) $singleton
        Require ($r33.dir_errors -eq 0 -and $r33.singleton_errors -eq 0) 'R33 scheduled query failed; refusing timing comparison.'
    }
    $legacyTime=Capture $engine 'NAS_DIAG_V26J fallback_timing cumulative_ms=(\d+)' 'legacy direct probe latency'
    $dirs=Capture $engine 'NAS_DIAG_V26O traversal .*?read_dir_calls=(\d+)' 'directory read call count'
    $readSum=OneMatch $engine 'NAS_DIAG_V26O traversal .*?read_dir_sum_ms=(\d+(?:\.\d+)?)' 'directory read cumulative time'
    $invariant=[Globalization.CultureInfo]::InvariantCulture
    $tuned=$mode -in @('tuned-idle','r40-worker-tuned-idle')
    $requested=if($tuned){'6x4'}else{'default'}
    $scope=if($tuned){'verified'}else{'not-requested'}
    $tw=if($tuned){6}else{4};$hw=if($tuned){4}else{2}
    $r28Profile='default';$r28Scope='not-requested';$r28Reason='not-requested'
    if($mode -match '^(?:r28-(3x2|4x3|4x4)|r36-(5x2|6x2))-idle$'){
        $r28Profile=if($mode -like 'r36-*'){$Matches[2]}else{$Matches[1]}
        $selection=Get-R28Workers $r28Profile
        $tw=$selection.traversal;$hw=$selection.hardlinks
        $r28Scope='verified';$r28Reason='verified'
    }
    Assert-R28Workers $engine $r28Profile $r28Scope $r28Reason $tw $hw
    [void](OneMatch $engine "NAS_DIAG_R25 profile stage=traversal requested=$requested scope=$scope workers=$tw(?:\s|$)" 'R25 traversal selection')
    [void](OneMatch $engine "NAS_DIAG_R25 profile stage=hardlink requested=$requested scope=$scope workers=$hw(?:\s|$)" 'R25 hard-link selection')
    [void](OneMatch $engine "NAS_DIAG_V26C traversal_effective workers=$tw(?:\s|$)" 'effective traversal workers')
    [void](OneMatch $engine "NAS_DIAG_V26C hardlink_effective workers=$hw(?:\s|$)" 'effective hard-link workers')
    $chunkMode=$mode -eq 'chunk-idle'
    $r27Requested=if($chunkMode){'single'}else{'default'}
    $r27Scope=if($chunkMode){'verified'}else{'not-requested'}
    $r27Chunk=if($chunkMode){1}else{2}
    $profile=Read-R27Profile $engine $r27Requested $r27Scope $r27Chunk $tw
    if($nativeMode){
        Require ($r31.dirs -eq $dirs -and $r31.native_entries+$r31.standard_entries -eq $profile.entries) 'R31 complete logical traversal differs from R27 and V26O diagnostics.'
    }
    if($traversalShadowMode){
        Require ($r30.dirs -eq $dirs -and $r30.standard_entries -eq $profile.entries -and $r30.native_queries -eq $dirs) 'R30 full traversal coverage differs from R27 and V26O diagnostics.'
    }
    $cacheRows=@()
    if(-not $Warmup){foreach($file in @('cache_duplicates_Blake3_prehash_120.bin','cache_duplicates_Blake3_120.bin')){
        $name=[regex]::Escape($file)
        if($mode -eq 'standard-idle'){
            [void](OneMatch $engine ("NAS_DIAG_R24 policy cache="+$name+' source=persistent mode=standard(?:\s|$)') 'standard preference')
            Require ($engine -notmatch ("NAS_DIAG_R23 selection cache="+$name+" ")) 'Standard scan selected a managed cache action.'
            continue
        }
        $action=if($mode -in @('reference','r41-cache-baseline-full','r41-cache-audit-full')){'full'}elseif($mode -eq 'fast'){'fast'}else{'idle'}
        $policy=if($action -eq 'full'){'full'}else{'fast'}
        $pending=if($action -eq 'full'){'true'}else{'false'}
        $due=if($action -eq 'idle'){'false'}else{'true'}
        $markerWritten=if($action -eq 'full'){'true'}else{'false'}
        [void](OneMatch $engine ("NAS_DIAG_R24 policy cache="+$name+" source=persistent mode="+$policy+" request_pending="+$pending) 'R24 persistent policy selection')
        [void](OneMatch $engine ("NAS_DIAG_R23 selection cache="+$name+" mode="+$policy+" action="+$action+" reason=\w+ ordinary_due="+$due+" marker_fresh=true") 'R23 production policy selection')
        $r=OneMatch $engine ("NAS_DIAG_R23 result cache="+$name+" action="+$action+' skipped_exists=(\d+) entries_before=(\d+) entries_after=(\d+)') 'R23 cache maintenance report'
        $skips=[int64]$r.Groups[1].Value
        $before=[int64]$r.Groups[2].Value
        if($action -eq 'fast'){Require ($skips -gt 0) 'Fast policy did not exercise scoped checks.'}
        else{Require ($skips -eq 0) 'Non-Fast unexpectedly skipped existence checks.'}
        if($action -in @('full','fast')){
            [void](OneMatch $engine ("NAS_DIAG_R23 committed cache="+$name+" action="+$action+" full_marker_written="+$markerWritten) 'post-save maintenance commit')
            if($action -eq 'full'){
                [void](OneMatch $engine ("NAS_DIAG_R24 full_request_ack cache="+$name+" acknowledged=true") 'queued full request acknowledgement')
            }
        }else{
            Require ($engine -notmatch ("NAS_DIAG_R23 committed cache="+$name+" ")) 'Idle cache advanced managed state.'
        }
        $cacheRows+= [pscustomobject][ordered]@{cache=$file; skipped_exists=$skips; entries_before=$before; entries_after=[int64]$r.Groups[3].Value}
    }}
    if($mode -like '*idle'){Require ($engine -notmatch 'NAS_DIAG_R23 committed cache=|NAS_DIAG_R24 full_request_ack cache=') 'Idle maintenance changed managed state.'}
    $hash=OneMatch $checkpoint 'FULL_HASH_CACHE_SUMMARY\s+algorithm=Blake3 candidates=(\d+) legacy_hits=(\d+) sqlite_hits=(\d+) misses=(\d+) bytes_to_hash=(\d+)' 'BLAKE3 full hash cache summary'
    if(-not $Warmup){
    Require (([int64]$hash.Groups[4].Value -eq 0) -and ([int64]$hash.Groups[5].Value -eq 0)) 'This is not a fully cached scan (new hashes required); do not compare it with the earlier warm runs.'
    Require (([int64]$hash.Groups[1].Value -eq [int64]$p.Groups[2].Value) -and (([int64]$hash.Groups[2].Value+[int64]$hash.Groups[3].Value) -eq [int64]$hash.Groups[1].Value)) 'Cached hash accounting differs from the expected duplicate members.'
    }
    $auditProfile=if($mode -match '^r41-cache-(baseline|audit)-full$'){$Matches[1]}else{'absent'}
    $cacheAudit=@(Read-R41Evidence $engine $auditProfile $cacheRows)
    $skipped=if($Warmup -or $cacheRows.Count -eq 0){0}else{($cacheRows | Measure-Object -Property skipped_exists -Sum).Sum}
    return [pscustomobject][ordered]@{
        run_id=$runId; mode=$mode; total_ms=$end; timing_source='engine_find_duplicates'; gui_total_ms=$guiEnd; traversal_ms=$trav; hardlinks_ms=$hard
        prehash_cache_ms=$pre; full_hash_cache_ms=$full; cache_total_ms=($pre+$full); metadata_ms=($trav+$hard); traversal_workers=$tw; hardlink_workers=$hw
        groups=[int]$p.Groups[1].Value; members=[int]$p.Groups[2].Value; fingerprint=$p.Groups[3].Value
        candidates=[int64]$hash.Groups[1].Value; legacy_hits=[int64]$hash.Groups[2].Value; sqlite_hits=[int64]$hash.Groups[3].Value; new_hashes=[int64]$hash.Groups[4].Value
        identity_queries=[int64]$identity.Groups[1].Value; skipped_exists=[int64]$skipped; cache_records=$cacheRows; cache_audit=$cacheAudit
        identity_reliability=$identityReliability; directory_identity_errors=[long]$identity.Groups[2].Value; identity_candidate_files=[long]$direct.Groups[1].Value; shared_identity_hits=[long]$identity.Groups[3].Value; per_file_fallbacks=[long]$identity.Groups[4].Value; singleton_direct_files=$singleton
        native_identity_total_ms=[double]::Parse($nativeTime.Groups[2].Value,$invariant); native_identity_max_ms=[double]::Parse($nativeTime.Groups[4].Value,$invariant); legacy_direct_cumulative_ms=$legacyTime
        pair_planned=$planned; pair_attempts=$attempts; pair_successes=$successes; pair_fallbacks=$fallbacks; pair_direct_calls=$directCalls; pair_direct_cumulative_ms=([long]$pair.Groups[5].Value/1000000.0)
        independent_worker_profile=[pscustomobject]@{request=$r28Profile;scope=$r28Scope;reason=$r28Reason;traversal=$tw;hardlinks=$hw}
        prefix_profile=$r38; query_profile=$r34; singleton_profile=$r35; directory_schedule=$r33; freshness_shadow=$r32; native_traversal=$r31; traversal_shadow=$r30; identity_shadow=$shadow; traversal_profile=$profile; read_dir_calls=$dirs; read_dir_cumulative_ms=[double]::Parse($readSum.Groups[1].Value,$invariant)
    }
}
function Assert-LocalFolder([string]$path){
    Require ([IO.Path]::IsPathRooted($path)) 'Expected an absolute local folder.'
    $full=[IO.Path]::GetFullPath($path)
    $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))
    Require ($drive.DriveType -eq [IO.DriveType]::Fixed) 'Benchmark files must be on a fixed local Windows disk, not the NAS.'
    $item=Get-Item -LiteralPath $full -Force
    Require ($item.PSIsContainer) 'Expected a directory.'
    while($null -ne $item){
        Require (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) 'A local directory is a reparse point; refusing ambiguous writes.'
        $item=$item.Parent
    }
    return $full
}
function Assert-Share{
    $drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='W:'" -ErrorAction Stop
    Require ($null -ne $drive) 'W: is not visible to this process.'
    Require (($drive.DriveType -eq 4) -and (([string]$drive.ProviderName).TrimEnd('\') -ieq '\\192.168.45.21\data')) 'W: does not map to the expected Synology share.'
    Require (Test-Path -LiteralPath 'W:\Incoming' -PathType Container) 'W:\Incoming is unavailable.'
    $item=Get-Item -LiteralPath 'W:\Incoming' -Force
    Require (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) 'Source is a reparse point; refusing scan.'
}
function Copy-PlainFile([string]$source,[string]$destination){
    $item=Get-Item -LiteralPath $source -Force
    Require ((-not $item.PSIsContainer) -and (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0)) 'Source snapshot contains a non-regular file.'
    Copy-Item -LiteralPath $source -Destination $destination
}
function Read-Log([string]$path){
    Require (Test-Path -LiteralPath $path -PathType Leaf) "Missing expected local log: $([IO.Path]::GetFileName($path))"
    return [string](Get-Content -LiteralPath $path -Raw -Encoding UTF8)
}
function Stats($rows,[string]$field){
    $v=@($rows | ForEach-Object {[double]($_.$field)/1000.0} | Sort-Object)
    Require ($v.Count -gt 0) 'No timings available.'
    $mean=($v | Measure-Object -Average).Average
    if($v.Count % 2 -eq 0){$median=($v[$v.Count/2-1]+$v[$v.Count/2])/2}
    else{$median=$v[[int][Math]::Floor($v.Count/2)]}
    return [ordered]@{n=$v.Count; mean_s=[Math]::Round($mean,3); median_s=[Math]::Round($median,3); min_s=$v[0];max_s=$v[-1]; values_s=$v}
}
function Compare-Blocks($rows,[string]$candidate,[string]$stage){
    $pairs=@()
    for($b=1;$b -le 6;$b++){
        $base=@($rows | Where-Object {$_.benchmark_block -eq $b -and $_.mode -eq 'idle'})
        $test=@($rows | Where-Object {$_.benchmark_block -eq $b -and $_.mode -eq $candidate})
        Require ($base.Count -eq 1 -and $test.Count -eq 1) "R27 block $b missing a matched observation."
        Require ($base[0].total_ms -gt 0 -and $base[0].$stage -gt 0 -and $test[0].total_ms -gt 0 -and $test[0].$stage -gt 0) 'Invalid matched block timing.'
        $pairs+=[pscustomobject]@{block=$b; baseline_ms=$base[0].total_ms; candidate_ms=$test[0].total_ms; gain_pct=100.0*(1.0-$test[0].total_ms/[double]$base[0].total_ms);stage_gain_pct=100.0*(1.0-$test[0].$stage/[double]$base[0].$stage)}
    }
    $ordered=@($pairs | ForEach-Object {$_.gain_pct} | Sort-Object)
    $stages=@($pairs | ForEach-Object {$_.stage_gain_pct} | Sort-Object)
    $median=($ordered[2]+$ordered[3])/2
    $stageMedian=($stages[2]+$stages[3])/2
    $wins=@($pairs | Where-Object {$_.gain_pct -gt 0}).Count
    return [ordered]@{matched_blocks=$pairs;wins=$wins;median_gain_pct=[Math]::Round($median,2);median_stage_gain_pct=[Math]::Round($stageMedian,2);meets_review_gate=($wins -ge 5 -and $median -ge 5 -and $stageMedian -gt 0)}
}
function Compare-R28Blocks($rows,[string]$candidate,[string]$stage){
    $pairs=@()
    for($b=1;$b -le 8;$b++){
        $base=@($rows | Where-Object {$_.r28_block -eq $b -and $_.mode -eq 'r28-base-idle'})
        $test=@($rows | Where-Object {$_.r28_block -eq $b -and $_.mode -eq $candidate})
        Require ($base.Count -eq 1 -and $test.Count -eq 1) "R28 block $b missing a matched observation."
        Require ($base[0].total_ms -gt 0 -and $base[0].$stage -gt 0 -and $test[0].total_ms -gt 0 -and $test[0].$stage -gt 0) 'Invalid R28 matched timing.'
        $pairs+=[pscustomobject]@{block=$b;baseline_ms=$base[0].total_ms;candidate_ms=$test[0].total_ms;gain_pct=100.0*(1.0-$test[0].total_ms/[double]$base[0].total_ms);stage_gain_pct=100.0*(1.0-$test[0].$stage/[double]$base[0].$stage)}
    }
    $ordered=@($pairs | ForEach-Object {$_.gain_pct} | Sort-Object)
    $stages=@($pairs | ForEach-Object {$_.stage_gain_pct} | Sort-Object)
    $median=($ordered[3]+$ordered[4])/2
    $stageMedian=($stages[3]+$stages[4])/2
    $wins=@($pairs | Where-Object {$_.gain_pct -gt 0}).Count
    return [ordered]@{matched_blocks=$pairs;wins=$wins;median_gain_pct=[Math]::Round($median,2);median_stage_gain_pct=[Math]::Round($stageMedian,2);meets_review_gate=($wins -ge 7 -and $median -ge 5 -and $stageMedian -gt 0)}
}
if($SelfTest){
    R34-RollingCacheSelfTest
    R27-ProfileSelfTest
    R28-WorkerSelfTest
    R29-ShadowSelfTest
    R30-ShadowSelfTest
    R31-NativeSelfTest
    R32-FreshnessSelfTest
    R33-ScheduleSelfTest
    R34-QuerySelfTest
    R35-SingletonSelfTest
    R36-TraversalSelfTest
    R37-RetrySelfTest
    R38-PrefixSelfTest
    R39-RecoveryPairSelfTest
    R40-WorkerReviewSelfTest
    R41-CacheAuditSelfTest
    # Synthetic aggregate logs: no filesystem or NAS access.
    $id='R21-auto-test-1-fast'; $fp='a'*64
    $s=@'
STAGE_END stage=CollectingFiles(Size) duration_ms=1000
STAGE_END stage=Duplicate(HidingHardLinks) duration_ms=2000
STAGE_END stage=Duplicate(LoadingPreHashCache(Loading)) duration_ms=3000
STAGE_END stage=Duplicate(LoadingHashCache(Loading)) duration_ms=4000
SCAN_ENDED stage=scan duration_ms=10000
'@
    $e=@"
NAS_BENCHMARK_CONFIG run_id=$id requested=directory effective=directory label_matches=true pid=123 candidate_files=4 direct_matches=4 directory_matches=4
NAS_DIAG_V26O traversal total_ms=1000 read_dir_calls=7 read_dir_failures=0 read_dir_sum_ms=1000.0 entries=14 file_type_calls=14 file_type_failures=0 metadata_calls=4 metadata_failures=0
NAS_DIAG_V26L directory_identity queries=2 errors=0 file_hits=4 per_file_fallbacks=0
NAS_DIAG_V26V identity_call_timing timed_queries=2 query_total_ms=40.000 query_mean_ms=20.000 query_max_ms=20.000
NAS_DIAG_V26K direct_fallback attempts=4 usable=4 unusable=0
NAS_DIAG_V26W direct_single_candidate_files=0
NAS_DIAG_V26J fallback_timing cumulative_ms=0
NAS_DIAG_R27 schedule requested=default scope=not-requested chunk=2
NAS_DIAG_R27 histogram kind=listing count=7 total_ns=7000000 max_ns=1000000 bins=0,7,0,0,0,0,0
NAS_DIAG_R27 histogram kind=directory-task count=7 total_ns=14000000 max_ns=2000000 bins=0,7,0,0,0,0,0
NAS_DIAG_R27 waves count=2 directories=7 wall_ns=10000000 narrow_count=1 narrow_wall_ns=3000000 max_frontier=6 max_wave_ns=7000000 workers=4 entries=14 entry_failures=0
NAS_DIAG_R26 plan requested=default scope=not-requested pair_dirs=0
NAS_DIAG_R26 pair_summary attempts=0 successes=0 fallbacks=0 direct_calls=0 direct_ns=0
NAS_DIAG_R25 profile stage=traversal requested=default scope=not-requested workers=4
NAS_DIAG_R25 profile stage=hardlink requested=default scope=not-requested workers=2
NAS_DIAG_R28 profile stage=traversal request=default scope=not-requested count=4 reason=not-requested
NAS_DIAG_R28 profile stage=hardlink request=default scope=not-requested count=2 reason=not-requested
NAS_DIAG_V26C traversal_effective workers=4
NAS_DIAG_V26C hardlink_effective workers=2
"@
    foreach($f in @('cache_duplicates_Blake3_prehash_120.bin','cache_duplicates_Blake3_120.bin')){
        $e+="`nNAS_DIAG_R24 policy cache=$f source=persistent mode=fast request_pending=false`nNAS_DIAG_R23 selection cache=$f mode=fast action=fast reason=weekly_due ordinary_due=true marker_fresh=true`nNAS_DIAG_R23 result cache=$f action=fast skipped_exists=2 entries_before=3 entries_after=3`nNAS_DIAG_R23 committed cache=$f action=fast full_marker_written=false"
    }
    $p="run_id=$id mode=directory groups=1 members=2 blake3=$fp"
    $e+="`n2026-01-01 00:00:10.010 [INFO] [czkawka_core::tools::duplicate::core] (15) core.rs:1128 - NAS_RESULT_PARITY $p (canonical_group_membership; no_paths)`n2026-01-01 00:00:10.012 [INFO] [czkawka_core::tools::duplicate::traits] (15) traits.rs:76 - find_duplicates: Done in 10.00s"
    $c='FULL_HASH_CACHE_SUMMARY algorithm=Blake3 candidates=2 legacy_hits=2 sqlite_hits=0 misses=0 bytes_to_hash=0'
    $r=Parse-Run $id 'fast' $s $e $p $c
    Require (($r.total_ms -eq 10000) -and ($r.gui_total_ms -eq 10000) -and ($r.skipped_exists -eq 4) -and ($r.cache_total_ms -eq 7000)) 'Synthetic Fast test failed.'
    # Regression: auto-exit left SavingHashCache open, but engine and parity completed.
    $truncated=$s.Replace('SCAN_ENDED stage=scan duration_ms=10000','STAGE_START stage=Duplicate(SavingHashCache)')
    $cli=Parse-Run $id 'fast' $truncated $e $p $c
    Require (($cli.total_ms -eq 10000) -and ($null -eq $cli.gui_total_ms) -and ($cli.skipped_exists -eq 4)) 'Auto-exit regression failed.'
    $bad=$false
    try{[void](Parse-Run $id 'fast' $truncated ($e.Replace('find_duplicates: Done in','find_duplicates: interrupted after')) $p $c)}catch{$bad=$true}
    Require $bad 'Incomplete engine scan was accepted.'
    $bad=$false
    try{[void](Parse-Run $id 'fast' $truncated $e ($p.Replace($fp,('b'*64))) $c)}catch{$bad=$true}
    Require $bad 'Mismatched engine/parity fingerprint was accepted.'
    $bad=$false
    try{[void](Parse-Run $id 'fast' $truncated ($e+"`n"+($e -split "`n")[-1]) $p $c)}catch{$bad=$true}
    Require $bad 'Multiple engine completion records were accepted.'
    $bad=$false
    try{[void](Parse-Run $id 'fast' $s ($e.Replace('skipped_exists=2','skipped_exists=0')) $p $c)}catch{$bad=$true}
    Require $bad 'Unexercised fast run was accepted.'
    $refEngine=($e -replace 'mode=fast','mode=full' -replace 'action=fast','action=full' -replace 'skipped_exists=2','skipped_exists=0' -replace 'full_marker_written=false','full_marker_written=true' -replace 'request_pending=false','request_pending=true')
    foreach($f in @('cache_duplicates_Blake3_prehash_120.bin','cache_duplicates_Blake3_120.bin')){$refEngine+="`nNAS_DIAG_R24 full_request_ack cache=$f acknowledged=true"}
    $ref=Parse-Run $id 'reference' $s $refEngine $p $c
    Require ($ref.skipped_exists -eq 0) 'Synthetic Reference test failed.'
    $r41Base=$refEngine;$r41Audit=$refEngine
    foreach($f in @('cache_duplicates_Blake3_prehash_120.bin','cache_duplicates_Blake3_120.bin')){
        $r41Base+="`nNAS_DIAG_R41 cache=$f profile=baseline candidate_authority=false scoped=3 unscoped=0 present=3 missing=0 captured=3 overflow=0 authority_ns=600 filter_wall_ns=300 dirs=0 guards=0 listings=0 entries=0 metadata=0 errors=0 matched=0 false_present=0 false_missing=0 unknown=0 candidate_wall_ns=0"
        $r41Audit+="`nNAS_DIAG_R41 cache=$f profile=audit candidate_authority=false scoped=3 unscoped=0 present=3 missing=0 captured=3 overflow=0 authority_ns=600 filter_wall_ns=300 dirs=1 guards=1 listings=1 entries=3 metadata=3 errors=0 matched=3 false_present=0 false_missing=0 unknown=0 candidate_wall_ns=200"
    }
    $rb=Parse-Run $id 'r41-cache-baseline-full' $s $r41Base $p $c
    $ra=Parse-Run $id 'r41-cache-audit-full' $s $r41Audit $p $c
    Require ($rb.cache_audit.Count -eq 2 -and $ra.cache_audit.Count -eq 2 -and $ra.cache_audit[0].matched -eq 3) 'R41 integrated parser failed.'
    $fixture41=Read-R41Fixture 'R41_OWNED_GROUPING parity=true replacement=true alias_unknown=true unavailable_unknown=true mismatch_accounting=true cleanup=PASS' 'OWNED'
    $synthetic41=@()
    $modes41=@(Get-R41Sequence)
    for($j=0;$j -lt $modes41.Count;$j++){
        $source41=if($modes41[$j] -eq 'r41-cache-baseline-full'){$rb}else{$ra}
        $synthetic41+=[pscustomobject]@{mode=$source41.mode;sequence_index=252+$j;fingerprint=$source41.fingerprint;cache_audit=$source41.cache_audit;total_ms=$source41.total_ms;cache_total_ms=$source41.cache_total_ms}
    }
    $review41=Compare-R41Cache $synthetic41 $fixture41 $true
    Require ($review41.matched_blocks.Count -eq 8 -and $review41.meets_review_gate -and -not $review41.candidate_authority -and -not $review41.automatic_rollout) 'R41 paired review failed.'
    $retry41=Compare-R41Cache $synthetic41 $fixture41 $false
    Require (-not $retry41.meets_review_gate) 'R41 retry gate failed.'

    foreach($badEngine in @($r41Audit.Replace('matched=3','matched=2'),$r41Audit.Replace('candidate_authority=false','candidate_authority=true'))){
        $rejected=$false;try{[void](Parse-Run $id 'r41-cache-audit-full' $s $badEngine $p $c)}catch{$rejected=$true}
        Require $rejected 'R41 inconsistent audit accepted.'
    }
    $rejected=$false;try{[void](Parse-Run $id 'reference' $s $r41Audit $p $c)}catch{$rejected=$true}
    Require $rejected 'R41 candidate active outside opt-in profile.' 
    $idle=$e -replace 'action=fast','action=idle' -replace 'ordinary_due=true','ordinary_due=false' -replace 'skipped_exists=2','skipped_exists=0' -replace '(?m)^.*NAS_DIAG_R23 committed cache=.*\r?\n',''
    $i=Parse-Run $id 'idle' $s $idle $p $c
    Require ($i.skipped_exists -eq 0 -and $i.traversal_workers -eq 4) 'Idle self-test failed.'
    $retryEngine=$idle.Replace('attempts=4 usable=4 unusable=0','attempts=4 usable=2 unusable=2')+"`nNAS_DIAG_R37 identity_failure kind=unknown code=0 source=other (no_paths)`nNAS_DIAG_R37 identity_failure kind=error code=64 source=other (no_paths)"
    $rejected=$false
    try{[void](Parse-Run $id 'idle' $s $retryEngine $p $c)}catch{$rejected=$true}
    Require $rejected 'R37 strict parser accepted failed identity.'
    $retryCandidate=Parse-Run $id 'idle' $s $retryEngine $p $c -UnverifiedAttempt
    Require ($retryCandidate.identity_reliability.unusable -eq 2 -and (Get-R37RetryDecision $retryCandidate.identity_reliability 1 0).action -eq 'retry') 'R37 integrated retry parser failed.'
    foreach($broken in @($retryEngine.Replace('read_dir_failures=0','read_dir_failures=1'),$retryEngine.Replace('candidate_files=4','candidate_files=5'),$retryEngine.Replace('NAS_RESULT_PARITY','MISSING_PARITY'))){
        $rejected=$false
        try{[void](Parse-Run $id 'idle' $s $broken $p $c -UnverifiedAttempt)}catch{$rejected=$true}
        Require $rejected 'R37 retry parser accepted incomplete scan evidence.'
    }
    # R39 accepts failure evidence for decision-making only, not a verified seed.
    $failedWarm=$retryEngine.Replace('queries=2 errors=0','queries=2 errors=1')
    $bad=$false
    try{[void](Parse-Run $id 'reference' $s $failedWarm $p $c -Warmup)}catch{$bad=$true}
    Require $bad 'R39 strict warm-up accepted failed identity.'
    $unverifiedWarm=Parse-Run $id 'reference' $s $failedWarm $p $c -Warmup -UnverifiedWarmup
    Require ($unverifiedWarm.directory_identity_errors -eq 1 -and $unverifiedWarm.identity_reliability.unusable -eq 2) 'R39 warm-up evidence parsing failed.'
    $bad=$false
    try{[void](Parse-Run $id 'reference' $s ($failedWarm.Replace('read_dir_failures=0','read_dir_failures=1')) $p $c -Warmup -UnverifiedWarmup)}catch{$bad=$true}
    Require $bad 'R39 warm-up recovery accepted traversal failure.'
    $recovered=Parse-Run $id 'idle' $s $idle $p $c
    Require ((Get-R37RetryDecision $recovered.identity_reliability 2 1).action -eq 'accept' -and $recovered.fingerprint -ceq $retryCandidate.fingerprint) 'R37 verified replacement failed.' 
    $p38=Parse-Run $id 'r38-audit-idle' $s ($idle+"`n"+(Get-R38SyntheticEvidence 'audit')) $p $c
    Require ($p38.prefix_profile.matches -eq 2 -and -not $p38.prefix_profile.prefix_authority) 'R38 integrated parser failed.'
    $bad=$false
    try{[void](Parse-Run $id 'idle' $s ($idle+"`n"+(Get-R38SyntheticEvidence 'audit')) $p $c)}catch{$bad=$true}
    Require $bad 'R38 unrequested audit accepted.'
    $shadowEngine=$idle+"`nNAS_DIAG_R29 plan scope=verified dirs=2 candidates=4 (shadow_only; no_paths)`nNAS_DIAG_R29 directory status=match expected=2 matched=2 mismatched=0 missing=0 (shadow_only; no_paths)`nNAS_DIAG_R29 directory status=match expected=2 matched=2 mismatched=0 missing=0 (shadow_only; no_paths)"
    $sr=Parse-Run $id 'r29-shadow-idle' $s $shadowEngine $p $c
    Require ($sr.identity_shadow.all_match -and $sr.identity_shadow.candidates -eq 4 -and $sr.hardlink_workers -eq 2) 'R29 integrated parser failed.'
    $bad=$false
    try{[void](Parse-Run $id 'r29-base-idle' $s $shadowEngine $p $c)}catch{$bad=$true}
    Require $bad 'R29 control accepted unrequested shadow.'
    $bad=$false
    try{[void](Parse-Run $id 'r29-shadow-idle' $s ($shadowEngine.Replace('queries=2 errors=0','queries=3 errors=0')) $p $c)}catch{$bad=$true}
    Require $bad 'R29 inconsistent directory count accepted.'
    $r30Engine=$idle+"`nNAS_DIAG_R30 plan scope=verified (shadow_only; no_paths)`nNAS_DIAG_R30 traversal dirs=7 native_queries=7 matched=7 standard_errors=0 native_errors=0 unsupported=0 listing_mismatch=0 filtered_mismatch=0 capacity=0 standard_entries=14 native_entries=14 native_ns=123 compare_ns=45 (shadow_only; no_paths)`nNAS_DIAG_R30 identity queries=2 matched=2 no_snapshot=0 changed=0 errors=0 (shadow_only; no_paths)"
    $r30row=Parse-Run $id 'r30-shadow-idle' $s $r30Engine $p $c
    Require ($r30row.traversal_shadow.all_match -and $r30row.traversal_shadow.dirs -eq 7) 'R30 integrated parser failed.'
    $bad=$false
    try{[void](Parse-Run $id 'r30-base-idle' $s $r30Engine $p $c)}catch{$bad=$true}
    Require $bad 'R30 control accepted unrequested shadow.'
    $bad=$false
    try{[void](Parse-Run $id 'r30-shadow-idle' $s ($r30Engine.Replace('standard_entries=14 native_entries=14','standard_entries=12 native_entries=12')) $p $c)}catch{$bad=$true}
    Require $bad 'R30 inconsistent listing count accepted.'
    $r31Engine=$idle+"`nNAS_DIAG_R31 plan scope=verified (opt_in; independent_hardlinks; no_paths)`nNAS_DIAG_R31 traversal dirs=7 native_queries=7 native_dirs=7 standard_dirs=0 query_errors=0 unsupported=0 blocked=0 native_entries=14 standard_entries=0 native_files=10 selected_files=4 selected_dirs=4 native_ns=123 filter_ns=45 (independent_hardlinks; no_paths)"
    $r31row=Parse-Run $id 'r31-native-idle' $s $r31Engine $p $c
    Require ($r31row.native_traversal.native_enabled -and $r31row.native_traversal.dirs -eq 7 -and $r31row.identity_queries -eq 2) 'R31 integrated parser failed.'
    $bad=$false
    try{[void](Parse-Run $id 'r31-base-idle' $s $r31Engine $p $c)}catch{$bad=$true}
    Require $bad 'R31 control accepted unrequested native traversal.'
    $bad=$false
    try{[void](Parse-Run $id 'r31-native-idle' $s ($r31Engine.Replace('native_entries=14','native_entries=13')) $p $c)}catch{$bad=$true}
    Require $bad 'R31 inconsistent listing count accepted.'
    $r32Engine=$r31Engine+"`nNAS_DIAG_R32 plan scope=verified (shadow_only; independent_identity; no_paths)`nNAS_DIAG_R32 evidence accepted=7 retained=7 retained_entries=14 token_missing=0 token_unstable=0 capacity=0 capture_ns=100 queries=2 no_capture=0 unavailable=0 changed=0 equal=1 false_identity=1 false_metadata=0 ref_error=0 probe_calls=2 probe_ns=30 equal_probe_ns=20 equal_reference_ns=1000 reference_ns=2000 (shadow_only; reused=0; no_paths)"
    $r32row=Parse-Run $id 'r32-shadow-idle' $s $r32Engine $p $c
    Require ($r32row.freshness_shadow.false_unchanged -eq 1 -and $r32row.identity_queries -eq 2) 'R32 integrated evidence parser failed.'
    $bad=$false
    try{[void](Parse-Run $id 'r32-base-idle' $s $r32Engine $p $c)}catch{$bad=$true}
    Require $bad 'R32 control accepted unrequested probe.'
    $bad=$false
    try{[void](Parse-Run $id 'r32-shadow-idle' $s ($r32Engine.Replace('accepted=7','accepted=8').Replace('retained=7','retained=8')) $p $c)}catch{$bad=$true}
    Require $bad 'R32 inconsistent native coverage accepted.'
    $r33Engine=$idle+"`nNAS_DIAG_R33 plan scope=verified candidates=4 dirs=2 singletons=0 workers=2 (fresh_stage; no_paths)`nNAS_DIAG_R33 evidence candidates=4 planned_dirs=2 planned_singletons=0 dir_queries=2 dir_errors=0 singleton_queries=0 singleton_errors=0 dir_uses=4 singleton_uses=0 lazy_dir_queries=0 extra_direct_calls=0 plan_ns=20 prefetch_wall_ns=2000 dir_ns=3000 singleton_ns=0 (fresh_stage; no_paths)"
    $r33row=Parse-Run $id 'r33-scheduled-idle' $s $r33Engine $p $c
    Require ($r33row.directory_schedule.dir_queries -eq 2 -and $r33row.identity_queries -eq 2) 'R33 integrated parser failed.'
    $bad=$false
    try{[void](Parse-Run $id 'r33-base-idle' $s $r33Engine $p $c)}catch{$bad=$true}
    Require $bad 'R33 control accepted unrequested schedule.'
    $bad=$false
    try{[void](Parse-Run $id 'r33-scheduled-idle' $s ($r33Engine.Replace('dir_uses=4','dir_uses=3')) $p $c)}catch{$bad=$true}
    Require $bad 'R33 incomplete coverage accepted.'
    $r34Engine=$idle+"`n"+(Get-R34SyntheticEvidence)
    # The synthetic legacy fixture has no singleton; check integrated absence
    # and independent query accounting separately from live coverage.
    $bad=$false
    try{[void](Parse-Run $id 'r34-baseline-idle' $s $r34Engine $p $c)}catch{$bad=$true}
    Require $bad 'R34 accepted a performance sample without singleton coverage.'
    $r34Positive=$r34Engine.Replace('file_hits=4 per_file_fallbacks=0','file_hits=3 per_file_fallbacks=1').Replace('direct_single_candidate_files=0','direct_single_candidate_files=1').Replace('singleton files=0 unknown=0 legacy_ns=0 legacy_max_ns=0','singleton files=1 unknown=0 legacy_ns=10 legacy_max_ns=10')
    $r34Row=Parse-Run $id 'r34-baseline-idle' $s $r34Positive $p $c
    Require ($r34Row.query_profile.active -and $r34Row.query_profile.singleton.files -eq 1 -and $r34Row.query_profile.directory.batch_calls -eq 5) 'R34 integrated parser failed.'
    $r35Engine=$idle.Replace('file_hits=4 per_file_fallbacks=0','file_hits=3 per_file_fallbacks=1').Replace('direct_single_candidate_files=0','direct_single_candidate_files=1')+"`n"+(Get-R35SyntheticEvidence)
    $r35Row=Parse-Run $id 'r35-baseline-idle' $s $r35Engine $p $c
    Require ($r35Row.singleton_profile.active -and $r35Row.singleton_profile.singleton.files -eq 1) 'R35 integrated parser failed.'


    $bad=$false
    try{[void](Parse-Run $id 'r33-base-idle' $s $r34Engine $p $c)}catch{$bad=$true}
    Require $bad 'R34 ran without opt-in.'     

    $tuned=$idle -replace 'requested=default scope=not-requested workers=4','requested=6x4 scope=verified workers=6' -replace 'requested=default scope=not-requested workers=2','requested=6x4 scope=verified workers=4' -replace 'traversal_effective workers=4','traversal_effective workers=6' -replace 'hardlink_effective workers=2','hardlink_effective workers=4' -replace 'workers=4 entries=14','workers=6 entries=14' -replace 'stage=traversal request=default scope=not-requested count=4','stage=traversal request=default scope=not-requested count=6' -replace 'stage=hardlink request=default scope=not-requested count=2','stage=hardlink request=default scope=not-requested count=4'
    $t=Parse-Run $id 'tuned-idle' $s $tuned $p $c
    $reviewBase=Parse-Run $id 'r40-worker-base-idle' $s $idle $p $c
    $reviewTuned=Parse-Run $id 'r40-worker-tuned-idle' $s $tuned $p $c
    Require ($reviewBase.traversal_workers -eq 4 -and $reviewBase.hardlink_workers -eq 2 -and $reviewTuned.traversal_workers -eq 6 -and $reviewTuned.hardlink_workers -eq 4) 'R40 integrated worker parser failed.'
    $rejected=$false
    try{[void](Parse-Run $id 'r40-worker-tuned-idle' $s $idle $p $c)}catch{$rejected=$true}
    Require $rejected 'R40 candidate accepted default pool.' 
    Require ($t.traversal_workers -eq 6 -and $t.hardlink_workers -eq 4) 'Tuned self-test failed.'
    $bad=$false
    try{[void](Parse-Run $id 'tuned-idle' $s ($tuned.Replace('scope=verified','scope=fallback')) $p $c)}catch{$bad=$true}
    Require $bad 'Unverified tuning accepted.'
    $bad=$false
    try{[void](Parse-Run $id 'tuned-idle' $s ($tuned.Replace('hardlink_effective workers=4','hardlink_effective workers=2')) $p $c)}catch{$bad=$true}
    Require $bad 'Wrong effective pool accepted.'
    $standard=$idle -replace '(?m)^.*NAS_DIAG_R23 (?:selection|result) cache=.*\r?\n','' -replace 'mode=fast request_pending=false','mode=standard'
    $si=Parse-Run $id 'standard-idle' $s $standard $p $c
    Require ($si.skipped_exists -eq 0) 'Standard idle self-test failed.'
    $paired=$idle -replace 'requested=default scope=not-requested pair_dirs=0','requested=pair scope=verified pair_dirs=1' -replace 'attempts=0 successes=0 fallbacks=0 direct_calls=0 direct_ns=0','attempts=1 successes=1 fallbacks=0 direct_calls=2 direct_ns=20000000' -replace 'directory_identity queries=2','directory_identity queries=1' -replace 'timed_queries=2','timed_queries=1'
    $pairResult=Parse-Run $id 'pair-idle' $s $paired $p $c
    Require ($pairResult.pair_successes -eq 1 -and $pairResult.identity_queries -eq 1 -and $pairResult.pair_direct_calls -eq 2) 'R26 pair parser self-test failed.'
    $bad=$false
    try{[void](Parse-Run $id 'pair-idle' $s ($paired.Replace('direct_calls=2','direct_calls=1')) $p $c)}catch{$bad=$true}
    Require $bad 'Invalid pair probe accounting was accepted.'
    $bad=$false
    try{[void](Parse-Run $id 'pair-idle' $s ($paired.Replace('scope=verified pair_dirs=1','scope=fallback pair_dirs=1')) $p $c)}catch{$bad=$true}
    Require $bad 'Invalid pair scope was accepted.'
    $chunked=$idle.Replace('schedule requested=default scope=not-requested chunk=2','schedule requested=single scope=verified chunk=1')
    $ch=Parse-Run $id 'chunk-idle' $s $chunked $p $c
    Require ($ch.traversal_profile.chunk -eq 1 -and $ch.traversal_profile.directories -eq 7) 'R27 chunk parser failed.'
    $bad=$false
    try{[void](Parse-Run $id 'chunk-idle' $s $idle $p $c)}catch{$bad=$true}
    Require $bad 'Unexercised R27 chunk profile accepted.'
    $mock=@()
    for($b=1;$b -le 6;$b++){
        $mock+=[pscustomobject]@{benchmark_block=$b;mode='idle';total_ms=100;traversal_ms=50}
        $mock+=[pscustomobject]@{benchmark_block=$b;mode='chunk-idle';total_ms=90;traversal_ms=40}
    }
    $cmp=Compare-Blocks $mock 'chunk-idle' 'traversal_ms'
    Require ($cmp.wins -eq 6 -and $cmp.meets_review_gate -and $cmp.median_gain_pct -eq 10) 'R27 matched-block self-test failed.'
    $mock[1].total_ms=120;$mock[3].total_ms=120
    $cmp=Compare-Blocks $mock 'chunk-idle' 'traversal_ms'
    Require (-not $cmp.meets_review_gate) 'R27 four-win candidate accepted.'
    foreach($label in @('3x2','4x3','4x4','5x2','6x2')){
        $counts=Get-R28Workers $label
        $tw8=$counts.traversal;$hw8=$counts.hardlinks
        $r28engine=$idle.Replace('stage=traversal request=default scope=not-requested count=4 reason=not-requested',"stage=traversal request=$label scope=verified count=$tw8 reason=verified").Replace('stage=hardlink request=default scope=not-requested count=2 reason=not-requested',"stage=hardlink request=$label scope=verified count=$hw8 reason=verified").Replace('stage=traversal requested=default scope=not-requested workers=4',"stage=traversal requested=default scope=not-requested workers=$tw8").Replace('stage=hardlink requested=default scope=not-requested workers=2',"stage=hardlink requested=default scope=not-requested workers=$hw8").Replace('traversal_effective workers=4',"traversal_effective workers=$tw8").Replace('hardlink_effective workers=2',"hardlink_effective workers=$hw8").Replace('workers=4 entries=14',"workers=$tw8 entries=14")
        $testMode=if($label -in @('5x2','6x2')){"r36-$label-idle"}else{"r28-$label-idle"}
        $r28row=Parse-Run $id $testMode $s $r28engine $p $c
        Require ($r28row.independent_worker_profile.request -eq $label -and $r28row.traversal_workers -eq $tw8 -and $r28row.hardlink_workers -eq $hw8) 'R28 synthetic parser failed.'
    }
    $base28=Parse-Run $id 'r28-base-idle' $s $idle $p $c
    Require ($base28.independent_worker_profile.request -eq 'default') 'R28 baseline parser failed.'
    $mock28=@()
    for($b=1;$b -le 8;$b++){
        $mock28+=[pscustomobject]@{r28_block=$b;mode='r28-base-idle';total_ms=100;hardlinks_ms=50}
        $mock28+=[pscustomobject]@{r28_block=$b;mode='r28-4x3-idle';total_ms=90;hardlinks_ms=40}
    }
    $cmp28=Compare-R28Blocks $mock28 'r28-4x3-idle' 'hardlinks_ms'
    Require ($cmp28.wins -eq 8 -and $cmp28.meets_review_gate -and $cmp28.median_gain_pct -eq 10) 'R28 eight-block gate failed.'
    $mock28[1].total_ms=120;$mock28[3].total_ms=120
    $cmp28=Compare-R28Blocks $mock28 'r28-4x3-idle' 'hardlinks_ms'
    Require (-not $cmp28.meets_review_gate) 'R28 six-win candidate incorrectly accepted.'
    $st=Stats @($r,$ref) 'total_ms' 
    Require (($st.n -eq 2) -and ($st.median_s -eq 10)) 'Synthetic median test failed.'
    Write-Host 'SELFTEST PASS'
    exit 0
}

$here=Assert-LocalFolder (Split-Path -Parent $PSCommandPath)
$exe=Join-Path $here 'krokiet.exe'
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$results=if($SuiteRoot){Join-Path (Assert-LocalFolder $SuiteRoot) 'performance'}else{Join-Path $here ("R41-Performance-results-"+$stamp+"-"+[Guid]::NewGuid().ToString('N').Substring(0,8))}
[void](New-Item -ItemType Directory -Path $results)
$summaryPath=Join-Path $results 'R41-Performance-summary.json'
$progressPath=Join-Path $results 'R41-Performance-progress.txt'
$state=[ordered]@{
    status='STARTED'; runner_version='R41-cache-audit'; timing_source='engine_find_duplicates'; started=(Get-Date).ToString('o'); ended=$null; sequence=@('reference','fast','fast','reference','standard-idle','idle','tuned-idle','chunk-idle','idle','chunk-idle','tuned-idle','tuned-idle','idle','chunk-idle','tuned-idle','chunk-idle','idle','chunk-idle','idle','tuned-idle','chunk-idle','tuned-idle','idle','standard-idle','pair-reference-idle','pair-idle','pair-idle','pair-reference-idle','r28-base-idle','r28-3x2-idle','r28-4x4-idle','r28-4x3-idle','r28-3x2-idle','r28-4x3-idle','r28-base-idle','r28-4x4-idle','r28-4x3-idle','r28-4x4-idle','r28-3x2-idle','r28-base-idle','r28-4x4-idle','r28-base-idle','r28-4x3-idle','r28-3x2-idle','r28-4x4-idle','r28-base-idle','r28-4x3-idle','r28-3x2-idle','r28-4x3-idle','r28-4x4-idle','r28-3x2-idle','r28-base-idle','r28-3x2-idle','r28-4x3-idle','r28-base-idle','r28-4x4-idle','r28-base-idle','r28-3x2-idle','r28-4x4-idle','r28-4x3-idle','r29-base-idle','r29-shadow-idle','r29-shadow-idle','r29-base-idle','r29-base-idle','r29-shadow-idle','r29-shadow-idle','r29-base-idle','r30-base-idle','r30-shadow-idle','r30-shadow-idle','r30-base-idle','r30-base-idle','r30-shadow-idle','r30-shadow-idle','r30-base-idle','r31-base-idle','r31-native-idle','r31-native-idle','r31-base-idle','r31-base-idle','r31-native-idle','r31-native-idle','r31-base-idle','r31-base-idle','r31-native-idle','r31-native-idle','r31-base-idle','r32-base-idle','r32-shadow-idle','r32-shadow-idle','r32-base-idle','r32-base-idle','r32-shadow-idle','r32-shadow-idle','r32-base-idle','r33-base-idle','r33-scheduled-idle','r33-scheduled-idle','r33-base-idle','r33-base-idle','r33-scheduled-idle','r33-scheduled-idle','r33-base-idle','r33-base-idle','r33-scheduled-idle','r33-scheduled-idle','r33-base-idle','r34-baseline-idle','r34-b128-idle','r34-attrs-idle','r34-b256-idle','r34-b128-idle','r34-b256-idle','r34-baseline-idle','r34-attrs-idle','r34-b256-idle','r34-attrs-idle','r34-b128-idle','r34-baseline-idle','r34-attrs-idle','r34-baseline-idle','r34-b256-idle','r34-b128-idle','r34-b128-idle','r34-b256-idle','r34-baseline-idle','r34-attrs-idle','r34-baseline-idle','r34-b128-idle','r34-attrs-idle','r34-b256-idle','r34-attrs-idle','r34-baseline-idle','r34-b256-idle','r34-b128-idle','r34-b256-idle','r34-attrs-idle','r34-b128-idle','r34-baseline-idle','r35-baseline-idle','r35-exact-idle','r35-audit-idle','r35-exact-idle','r35-audit-idle','r35-baseline-idle','r35-audit-idle','r35-baseline-idle','r35-exact-idle','r35-baseline-idle','r35-audit-idle','r35-exact-idle','r35-exact-idle','r35-baseline-idle','r35-audit-idle','r35-audit-idle','r35-exact-idle','r35-baseline-idle','r35-baseline-idle','r35-exact-idle','r35-audit-idle','r35-exact-idle','r35-audit-idle','r35-baseline-idle','r36-baseline-idle','r36-5x2-idle','r36-6x2-idle','r36-5x2-idle','r36-6x2-idle','r36-baseline-idle','r36-6x2-idle','r36-baseline-idle','r36-5x2-idle','r36-baseline-idle','r36-6x2-idle','r36-5x2-idle','r36-5x2-idle','r36-baseline-idle','r36-6x2-idle','r36-6x2-idle','r36-5x2-idle','r36-baseline-idle','r36-baseline-idle','r36-5x2-idle','r36-6x2-idle','r36-6x2-idle','r36-5x2-idle','r36-baseline-idle','r38-baseline-idle','r38-audit-idle','r38-audit-idle','r38-baseline-idle','r38-baseline-idle','r38-audit-idle','r38-audit-idle','r38-baseline-idle','r38-baseline-idle','r38-audit-idle','r38-audit-idle','r38-baseline-idle','r38-baseline-idle','r38-audit-idle','r38-audit-idle','r38-baseline-idle')+@(Get-R39PairSequence)+@(Get-R40WorkerSequence)+@(Get-R41Sequence)
    scan_source='W:\Incoming'; policy='Bounded warm-up recovery followed by 268 fresh processes, identical copied saved preset and warmed BLAKE3 cache snapshot; R24 persisted settings in isolated config; no NAS writes.'
    preset_index=$null; executable_sha256=$null; warmup=$null; scans=@(); statistics=$null; priority_statistics=$null; r36_priority_statistics=$null; r38_priority_statistics=$null; r39_priority_statistics=$null; r40_priority_statistics=$null; r41_priority_statistics=$null; warmup_recovery=[ordered]@{max_failed_attempts=2;max_invocations=4;attempts_started=0;failed_attempts=@();confirmation=$null;confirmed=$false;accepted_attempt=0}; disk_preflight=$null; error=$null; error_location=$null; reporting_revision='R41'; scratch_cache_retirement=[ordered]@{completed_runs=0;removed_files=0;removed_bytes=[long]0;locked_files=0;logs_retained=$true}; active_mode=$null; active_attempt=$null; diagnostic_lines=@(); retry_policy=[ordered]@{max_attempts_per_slot=3;max_total_retries=8;retries_started=0;recovered_slots=0;timing_adoption_eligible=$true;failed_attempts=@()}
}
function Note([string]$message){Write-R34LocalProgress $progressPath $message}
function Save-Summary{Write-R34LocalReport $summaryPath ($state | ConvertTo-Json -Depth 10)}
function Retire-VerifiedRun([string]$run,[string]$runName,[string]$token){
    # Caller must have completed parsing, parity, cache-state checks and a
    # durable report save. Verify no application process remains active.
    Require ((@(Get-Process -Name 'krokiet' -ErrorAction SilentlyContinue)).Count -eq 0) 'Krokiet still running; disposable cache retirement refused.'
    $retired=Remove-R34CompletedCache $results $run $runName $token
    $state.scratch_cache_retirement.completed_runs++
    $state.scratch_cache_retirement.removed_files+=$retired.files
    $state.scratch_cache_retirement.removed_bytes+=$retired.bytes
    $state.scratch_cache_retirement.locked_files+=$retired.locked
    Save-Summary
}
function Assert-R34RollingSpace([long]$seedBytes){
    $available=[long]([IO.DriveInfo]::new([IO.Path]::GetPathRoot($results))).AvailableFreeSpace
    $estimated=Get-R34WorkingSpace $seedBytes
    if($null -eq $state.disk_preflight){
        $state.disk_preflight=[ordered]@{seed_bytes=$seedBytes;available_bytes=$available;estimated_required_bytes=$estimated;reserve='two working cache copies plus one GiB; check before each warm-up and timed scan';mode='rolling';minimum_available_bytes=$available;last_available_bytes=$available;checks=0}
    }
    $state.disk_preflight.last_available_bytes=$available
    $state.disk_preflight.minimum_available_bytes=[Math]::Min([long]$state.disk_preflight.minimum_available_bytes,$available)
    $state.disk_preflight.checks++
    Save-Summary
    Require ($available -ge $estimated) 'Insufficient free local disk space for the next isolated scan and reserve. Previous verified results and logs retained; no further timed scans started.'
}
$original=@{}
$envKeys=@('LOCALAPPDATA','CZKAWKA_CONFIG_PATH','CZKAWKA_CACHE_PATH','DISABLE_FILE_LOGGING')
$existing=@(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_*' -or $_.Name -in $envKeys})
foreach($entry in $existing){$original[$entry.Name]=$entry.Value}
$originalLocal=$env:LOCALAPPDATA
try{
    Note "R41: 268 measured scans (16 new full-cache audit timings first, then all 252 retained R40 timings)."
    $principal=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    Require (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) 'Run normally from Explorer, not as administrator.'
    Require (Test-Path -LiteralPath $exe -PathType Leaf) 'Extract the complete R34 release next to krokiet.exe.'
    Require ((@(Get-Process -Name 'krokiet' -ErrorAction SilentlyContinue)).Count -eq 0) 'Close all Krokiet windows before running the benchmark.'
    Assert-Share
    $state.executable_sha256=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $config=if([string]::IsNullOrWhiteSpace($env:CZKAWKA_CONFIG_PATH)){Join-Path $env:APPDATA 'Qarmin\Krokiet\config'}else{$env:CZKAWKA_CONFIG_PATH}
    $cache=if([string]::IsNullOrWhiteSpace($env:CZKAWKA_CACHE_PATH)){Join-Path $originalLocal 'Qarmin\Czkawka\cache'}else{$env:CZKAWKA_CACHE_PATH}
    $config=Assert-LocalFolder $config; $cache=Assert-LocalFolder $cache
    $general=Join-Path $config 'config_general.json'
    $base=Read-Log $general | ConvertFrom-Json
    $idx=[int]$base.default_preset
    Require (($idx -ge 0) -and ($idx -le 9)) 'Saved preset is not a normal user preset.'
    $presetName="config_preset_$idx.json"
    $presetPath=Join-Path $config $presetName
    $preset=Read-Log $presetPath | ConvertFrom-Json
    $included=@($preset.included_paths)
    $referenced=@($preset.included_paths_referenced)
    Require (($included.Count -eq 1) -and (([string]$included[0]).Replace('/','\').TrimEnd('\') -ieq 'W:\Incoming')) 'Saved preset must include only W:\Incoming. Select and save it in Krokiet first.'
    Require ($referenced.Count -eq 0) 'Saved preset contains referenced folders; refusing different scan settings.'
    Require (($preset.duplicates_sub_check_method -eq 'hash') -and ($preset.duplicates_sub_available_hash_type -eq 'blake3')) 'Saved preset must use Content (BLAKE3).'
    Require (($preset.recursive_search -eq $true) -and ($preset.use_cache -eq $true) -and ($preset.delete_outdated_cache_entries -eq $true) -and ($preset.hide_hard_links -eq $true) -and ($preset.duplicate_use_prehash -eq $true)) 'Saved preset must enable recursive search, BLAKE3 prehash, cache, hide hard links and automatic outdated-cache cleaning.'
    $state.preset_index=$idx
    $seedConfig=Join-Path $results 'seed-config';$seedCache=Join-Path $results 'seed-cache'
    [void](New-Item -ItemType Directory -Path $seedConfig,$seedCache)
    Copy-PlainFile $general (Join-Path $seedConfig 'config_general.json')
    Copy-PlainFile $presetPath (Join-Path $seedConfig $presetName)
    $required=@('cache_duplicates_Blake3_prehash_120.bin','cache_duplicates_Blake3_120.bin')
    $optional=@('cache_duplicates_Blake3_prehash_120.json','cache_duplicates_Blake3_120.json','duplicate_full_hash_checkpoints.sqlite3','duplicate_full_hash_checkpoints.sqlite3-wal')
    foreach($name in $required){$source=Join-Path $cache $name;if(Test-Path -LiteralPath $source -PathType Leaf){Copy-PlainFile $source (Join-Path $seedCache $name)}}
    foreach($name in $optional){$source=Join-Path $cache $name;if(Test-Path -LiteralPath $source -PathType Leaf){Copy-PlainFile $source (Join-Path $seedCache $name)}}
    Note "Verified share and saved preset $($idx+1). Original config and cache will remain untouched."
    Save-Summary
    $seedBytes=[long](Get-ChildItem -LiteralPath $seedCache -File | Measure-Object -Property Length -Sum).Sum
    # R35 evidence goes first, so a late NAS change cannot erase the new
    # comparison. Legacy statistics still use canonical sequence order.
    $owned35=[pscustomobject]@{rd_denied=$false;rea_denied=$false;sharing_denied=$false;reparse=$false;exact_parity=$false}
    $owned38=$null;$owned39=$null;$owned40=$null;$owned41=$null
    if($SuiteRoot){
        $safetyPath=Join-Path (Join-Path $SuiteRoot 'safety') 'R41-Safety-summary.json'
        $proof=Read-R34LocalReport $safetyPath | ConvertFrom-Json
        Require ($proof.status -eq 'PASS_ALL_CASES' -and $proof.cleanup -eq 'PASS') 'R35 safety proof missing.'
        $owned35=$proof.owned_access
        $owned38=$proof.owned_prefix;$owned39=$proof.owned_pair
        $owned40=Get-R40WorkerFixture $proof.persistent_scans
        $owned41=$proof.owned_cache_audit
    }
    foreach($i in (@(-1)+@(252..267)+@(228..251)+@(204..227)+@(188..203)+@(164..187)+@(140..163)+@(0..139))){
        $warmup=$i -eq -1
        $mode=if($warmup){'reference'}else{[string]$state.sequence[$i]};$n=$i+1
        $maxAttempts=if($warmup){4}else{3}
        for($attempt=1;$attempt -le $maxAttempts;$attempt++){
        $state.active_attempt=$attempt
        $state.active_mode=if($warmup){'warmup'}else{$mode};$state.diagnostic_lines=@();Save-Summary
        Assert-R34RollingSpace $seedBytes
        if($warmup){$state.warmup_recovery.attempts_started++;Save-Summary}
        Assert-Share
        Require ((@(Get-Process -Name 'krokiet' -ErrorAction SilentlyContinue)).Count -eq 0) 'Another Krokiet process is running; refusing concurrent scans.'
        $id="R41-auto-$stamp-$n-$mode-a$attempt"
        $runName="$n-$mode-a$attempt";$run=Join-Path $results $runName;$runConfig=Join-Path $run 'config';$runCache=Join-Path $run 'cache';$runApp=Join-Path $run 'localappdata'
        [void](New-Item -ItemType Directory -Path $run)
        [void](New-Item -ItemType Directory -Path $runConfig,$runCache,$runApp)
        $runOwner=New-R34RunOwner $results $run $runName
        foreach($item in Get-ChildItem -LiteralPath $seedConfig -File){Copy-PlainFile $item.FullName (Join-Path $runConfig $item.Name)}
        foreach($item in Get-ChildItem -LiteralPath $seedCache -File){Copy-PlainFile $item.FullName (Join-Path $runCache $item.Name)}
        foreach($item in @(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_*'})){Remove-Item "Env:$($item.Name)" -ErrorAction SilentlyContinue}
        Remove-Item Env:DISABLE_FILE_LOGGING -ErrorAction SilentlyContinue
        $env:CZKAWKA_CONFIG_PATH=$runConfig;$env:CZKAWKA_CACHE_PATH=$runCache;$env:LOCALAPPDATA=$runApp
        $env:KROKIET_V26K_DIRECT_FALLBACK_ROOT='W:\Incoming';$env:KROKIET_V26L_DIRECTORY_ID_ROOT='W:\Incoming'
        $env:KROKIET_V26W_SINGLE_CANDIDATE_DIRECT='1';$env:KROKIET_V26O_TRAVERSAL_DIAG='1';$env:KROKIET_V26V_ID_TIMING='1'
        $env:KROKIET_TRAVERSAL_WORKERS='4';$env:KROKIET_HARDLINK_WORKERS='2'
        if($mode -in @('tuned-idle','r40-worker-tuned-idle')){$env:KROKIET_R25_WORKER_PROFILE='6x4'}
        if($mode -in @('pair-idle','r39-pair-direct-idle')){$env:KROKIET_R26_IDENTITY_PROFILE='pair'}
        $env:KROKIET_R27_PROFILE='1'
        if($mode -eq 'chunk-idle'){$env:KROKIET_R27_SCHEDULE='single'}
        if($mode -match '^(?:r28-(3x2|4x3|4x4)|r36-(5x2|6x2))-idle$'){$env:KROKIET_R28_WORKER_PROFILE=if($mode -like 'r36-*'){$Matches[2]}else{$Matches[1]}}
        if($mode -eq 'r29-shadow-idle'){$env:KROKIET_R29_IDENTITY_SHADOW='1'}
        if($mode -eq 'r30-shadow-idle'){$env:KROKIET_R30_TRAVERSAL_SHADOW='1'}
        if($mode -in @('r31-native-idle','r32-base-idle','r32-shadow-idle')){$env:KROKIET_R31_NATIVE_TRAVERSAL='1'}
        if($mode -eq 'r32-shadow-idle'){$env:KROKIET_R32_FRESHNESS_SHADOW='1'}
        if($mode -eq 'r33-scheduled-idle'){$env:KROKIET_R33_HARDLINK_SCHEDULE='directory'}
        if($mode -match '^r34-(baseline|b128|b256|attrs)-idle$'){$env:KROKIET_R34_QUERY_PROFILE=$Matches[1]}
        if($mode -match '^r38-(baseline|audit)-idle$'){$env:KROKIET_R38_PREFIX_PROFILE=$Matches[1]}
        if($mode -match '^r35-(baseline|exact|audit)-idle$'){$env:KROKIET_R35_SINGLETON_PROFILE=$Matches[1]}
        if($mode -match '^r41-cache-(baseline|audit)-full$'){$env:KROKIET_R41_CACHE_PROFILE=$Matches[1]}
        $env:KROKIET_PARITY_FINGERPRINT='1';$env:KROKIET_BENCHMARK_RUN_ID=$id;$env:KROKIET_BENCHMARK_MODE='directory'
        # Use the actual R24 persistent policy, not the old R23 force environment.
        $request=if($mode -in @('reference','r41-cache-baseline-full','r41-cache-audit-full')){[Guid]::NewGuid().ToString('N')}else{$null}
        @{schema=1;fast_enabled=($mode -ne 'standard-idle');full_request=$request} | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $runConfig 'r24-nas-maintenance.json') -Encoding ascii
        $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        foreach($f in $required){Set-Content -LiteralPath (Join-Path $runCache "r23-full-$f.stamp") -Value $now -Encoding ascii}
        $weeklyPath=Join-Path $runCache 'cleaning_timestamps.json'
        $weeklyBefore=$null
        if($mode -like '*idle'){
            $ts=@($required | ForEach-Object {@{cache_file_name=$_;last_cleaned_timestamp=$now}})
            @{timestamps=$ts} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $weeklyPath -Encoding ascii
            $weeklyBefore=Read-Log $weeklyPath
        }
        if($warmup){Note "Starting automatic unmeasured warm-up (attempt $attempt). Do not click any actions."}else{Note "Starting scan $($state.scans.Count+1)/$($state.sequence.Count) (sequence slot $n, attempt $attempt): $mode. Krokiet will start and close itself; do not click any actions."}
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $argsList=@('--tool','duplicates','--preset',[string]($idx+1),'--scan','--exit')
        $process=Start-Process -FilePath $exe -WorkingDirectory $here -ArgumentList $argsList -PassThru
        $stageDuringRun=Join-Path $runApp 'KrokietClassic\logs\scan_stages.log'
        $endedSeen=$null
        while(-not $process.WaitForExit(2000)){
            if(Test-Path -LiteralPath $stageDuringRun -PathType Leaf){
                $stageNow=[string](Get-Content -LiteralPath $stageDuringRun -Raw -Encoding UTF8)
                if($stageNow -match 'SCAN_ENDED' -and $null -eq $endedSeen){$endedSeen=Get-Date}
            }elseif($timer.Elapsed.TotalSeconds -gt 90){
                throw 'No scan-stage log appeared within 90 seconds. Auto-start may be unsupported; close the remaining Krokiet window manually.'
            }
            if($null -ne $endedSeen -and ((Get-Date)-$endedSeen).TotalSeconds -gt 30){
                throw 'Scan finished but Krokiet did not exit automatically. Close the window manually; no further scans were started.'
            }
            if($timer.Elapsed.TotalMinutes -gt 30){throw 'Scan exceeded 30 minutes. No further scans started; close the running Krokiet window manually.'}
        }
        $timer.Stop()
        Require ($process.ExitCode -eq 0) "Krokiet exited with code $($process.ExitCode)."
        Assert-Share
        $logs=Join-Path $runApp 'KrokietClassic\logs'
        $engine=Read-Log (Join-Path $runCache 'krokiet.log')
        $state.diagnostic_lines=@($engine -split '\r?\n' | Where-Object {$_ -match 'NAS_DIAG_R41 |NAS_DIAG_R38 |NAS_DIAG_R37 |NAS_DIAG_R35 |NAS_DIAG_R34 |NAS_DIAG_R33 |NAS_DIAG_R32 |NAS_DIAG_R31 |NAS_DIAG_R30 |NAS_DIAG_R29 plan|NAS_DIAG_R28 |NAS_DIAG_R27 |NAS_DIAG_R26 (plan|pair_summary)|NAS_DIAG_V26[OVKLWJ] |NAS_DIAG_R25 profile|NAS_DIAG_V26C (traversal|hardlink)_effective|NAS_DIAG_R23 (selection|result|committed)|NAS_DIAG_R24 (policy|full_request_ack)|NAS_RESULT_PARITY|find_duplicates: Done in'} | Select-Object -Last 65)
        Save-Summary
        $stages=Read-Log (Join-Path $logs 'scan_stages.log')
        $parity=Read-Log (Join-Path $logs 'duplicate_parity.log')
        $checkpoint=Read-Log (Join-Path $runCache 'duplicate_checkpoint_events.log')
        $entry=Parse-Run $id $mode $stages $engine $parity $checkpoint -Warmup:$warmup -UnverifiedAttempt:(-not $warmup) -UnverifiedWarmup:$warmup
        if($warmup){
            $recovery=$state.warmup_recovery
            $decision=Get-R39WarmupDecision $entry $recovery.failed_attempts.Count ($null -ne $recovery.confirmation)
            if($decision.action -in @('retry','stop')){
                $recovery.failed_attempts+= [pscustomobject]@{attempt=$attempt;run_id=$id;run_folder=$runName;verified=$false;decision=$decision;evidence=$entry}
                $state.retry_policy.timing_adoption_eligible=$false
                Save-Summary
                if($decision.action -ne 'retry'){throw "R39 warm-up stopped: $($decision.reason). No seed accepted."}
                Note "R39 warm-up $attempt unverified; waiting $($decision.delay_seconds)s before fresh scan from pristine seed."
                Start-Sleep -Seconds $decision.delay_seconds
                continue
            }
            if($decision.action -eq 'confirm'){
                $recovery.confirmation=$entry
                Save-Summary
                Retire-VerifiedRun $run $runName $runOwner
                Note 'R39 first clean recovery warm-up completed; confirming independently from the unchanged original seed.'
                continue
            }
            Require ($decision.action -eq 'accept' -and $entry.identity_reliability.unusable -eq 0 -and $entry.directory_identity_errors -eq 0) 'R39 unverified warm-up seed refused.'
            if($null -ne $recovery.confirmation){
                Assert-R39WarmupMatch $recovery.confirmation $entry
                $recovery.confirmed=$true
            }
            $recovery.accepted_attempt=$attempt
            $state.warmup=$entry
            # Replace only the local seed copies with the warm-up cache.
            foreach($file in Get-ChildItem -LiteralPath $seedCache -File){Remove-Item -LiteralPath $file.FullName}
            foreach($name in $required){Copy-PlainFile (Join-Path $runCache $name) (Join-Path $seedCache $name)}
            foreach($name in $optional){$source=Join-Path $runCache $name;if(Test-Path -LiteralPath $source -PathType Leaf){Copy-PlainFile $source (Join-Path $seedCache $name)}}
            # The immutable warmed seed is copied before each fresh process.
            # Persist warm-up evidence, then retire only its disposable hash
            # cache files. Logs, configuration and marker files remain.
            $seedBytes=[long](Get-ChildItem -LiteralPath $seedCache -File | Measure-Object -Property Length -Sum).Sum
            Save-Summary
            Retire-VerifiedRun $run $runName $runOwner
            Assert-R34RollingSpace $seedBytes
            Note "Warm-up complete: groups=$($entry.groups), members=$($entry.members), new hashes=$($entry.new_hashes)."
            break
        }
        Require ($null -ne $state.warmup -and $state.warmup_recovery.accepted_attempt -gt 0) 'R39 measured scan cannot run without an accepted warm-up.'
        if($mode -like '*idle'){
            Require ((Read-Log $weeklyPath) -ceq $weeklyBefore) 'Ordinary scan unexpectedly changed weekly record.'
        }else{
            $weekly=Read-Log $weeklyPath | ConvertFrom-Json
            foreach($f in $required){
                $records=@($weekly.timestamps | Where-Object {$_.cache_file_name -eq $f})
                Require ($records.Count -eq 1 -and [long]$records[0].last_cleaned_timestamp -ge $now) 'Scheduled maintenance did not persist its weekly record.'
            }
        }
        Require ($entry.fingerprint -ceq $state.warmup.fingerprint) "Dataset membership changed after warm-up."
        foreach($f in $required){
            $p=Join-Path $runCache "r23-full-$f.stamp"
            $marker=[long]([string](Get-Content -LiteralPath $p -Raw)).Trim()
            if($mode -in @('reference','r41-cache-baseline-full','r41-cache-audit-full')){
                Require ($marker -ge $now -and $marker -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) 'Full marker not refreshed.'
                $ack=Join-Path $runCache "r24-ack-$f.stamp"
                Require (([string](Get-Content -LiteralPath $ack -Raw)).Trim() -ceq $request) 'Persisted acknowledgement did not match queued request.'
            }
            else{
                Require ($marker -eq $now) 'Non-full scan changed full marker.'
                Require (-not (Test-Path -LiteralPath (Join-Path $runCache "r24-ack-$f.stamp"))) 'Non-full scan wrote an acknowledgement.'
            }
        }
        $block=if($i -ge 5 -and $i -le 22){[int][Math]::Floor(($i-5)/3)+1}else{0}
        $entry | Add-Member -NotePropertyName benchmark_block -NotePropertyValue $block
        $r28block=if($i -ge 28 -and $i -le 59){[int][Math]::Floor(($i-28)/4)+1}else{0}
        $entry | Add-Member -NotePropertyName r28_block -NotePropertyValue $r28block
        $entry | Add-Member -NotePropertyName wall_ms -NotePropertyValue $timer.ElapsedMilliseconds
        $entry | Add-Member -NotePropertyName sequence_index -NotePropertyValue $i
        Require ($entry.identity_candidate_files -eq $state.warmup.identity_candidate_files -and $entry.read_dir_calls -eq $state.warmup.read_dir_calls -and $entry.traversal_profile.entries -eq $state.warmup.traversal_profile.entries) 'Measured scan traversal changed after accepted warm-up.'
        if($state.scans.Count -gt 0){
            $first=$state.scans[0]
            Require (($entry.fingerprint -ceq $first.fingerprint) -and ($entry.groups -eq $first.groups) -and ($entry.members -eq $first.members)) 'Duplicate membership mismatch. No further scans started.'
            Require ($entry.identity_candidate_files -eq $first.identity_candidate_files -and $entry.read_dir_calls -eq $first.read_dir_calls -and $entry.traversal_profile.entries -eq $first.traversal_profile.entries -and $entry.traversal_profile.waves -eq $first.traversal_profile.waves) 'Dataset traversal/identity candidate count changed.'
            Require ($entry.identity_queries+$entry.pair_successes -eq $first.identity_queries) 'Native query reduction is not explained by successful direct pairs.'
            if($entry.mode -in @('r31-native-idle','r32-base-idle','r32-shadow-idle','r33-base-idle','r33-scheduled-idle','r34-baseline-idle','r34-b128-idle','r34-b256-idle','r34-attrs-idle','r35-baseline-idle','r35-exact-idle','r35-audit-idle','r36-baseline-idle','r36-5x2-idle','r36-6x2-idle','r38-baseline-idle','r38-audit-idle','r40-worker-base-idle','r40-worker-tuned-idle')){
                Require ($entry.identity_queries -eq $first.identity_queries -and $entry.shared_identity_hits -eq $first.shared_identity_hits -and $entry.per_file_fallbacks -eq $first.per_file_fallbacks -and $entry.singleton_direct_files -eq $first.singleton_direct_files) 'R31 changed the independent hardlink source accounting.'
            }
            for($j=0;$j -lt $entry.cache_records.Count;$j++){Require ($entry.cache_records[$j].entries_before -eq $first.cache_records[$j].entries_before) 'Cache seed entry counts changed between scans.'}
        }
        $entry | Add-Member -NotePropertyName attempt -NotePropertyValue $attempt
        $entry | Add-Member -NotePropertyName retry_count -NotePropertyValue ($attempt-1)
        $decision=Get-R37RetryDecision $entry.identity_reliability $attempt $state.retry_policy.retries_started
        if($decision.action -ne 'accept'){
            $state.retry_policy.timing_adoption_eligible=$false
            $state.retry_policy.failed_attempts+= [pscustomobject]@{sequence_index=$i;attempt=$attempt;run_id=$id;run_folder=$runName;decision=$decision;verified=$false;evidence=$entry}
            Save-Summary
            if($decision.action -ne 'retry'){throw "R37 scan slot $n stopped: $($decision.reason). Failed scan preserved."}
            Note "R37 scan slot ${n}: $($entry.identity_reliability.unusable) unverified identities; retrying in $($decision.delay_seconds)s from the immutable warm seed."
            Start-Sleep -Seconds $decision.delay_seconds
            $state.retry_policy.retries_started++
            Save-Summary
            continue
        }
        if($attempt -gt 1){$state.retry_policy.recovered_slots++}
        $state.scans+= $entry
        Save-Summary
        Retire-VerifiedRun $run $runName $runOwner
        if($state.scans.Count -eq 16){
            $state.r41_priority_statistics=Compare-R41Cache $state.scans $owned41 $state.retry_policy.timing_adoption_eligible
            Save-Summary
            Note 'R41 grouped-directory cache audit complete; continuing all retained R40 regressions.'
        }
        if($state.scans.Count -eq 40){
            $state.r40_priority_statistics=Compare-R40Workers @($state.scans[16..39]) $owned40 $state.retry_policy.timing_adoption_eligible
            Save-Summary
            Note 'R40 matched worker and latency comparison complete; continuing all retained R39 regressions.'
        }
        if($state.scans.Count -eq 64){
            $state.r39_priority_statistics=Compare-R39Pairs @($state.scans[40..63]) $owned39 $state.retry_policy.timing_adoption_eligible
            Save-Summary
            Note 'R39 matched pair comparison complete; continuing all R38 regressions.'
        }
        if($state.scans.Count -eq 80){
            $state.r38_priority_statistics=Compare-R38Priority @($state.scans[64..79]) $owned38
            Save-Summary
            Note 'R38 independent prefix audit complete; continuing all retained R37 regressions.'
        }
        if($state.scans.Count -eq 104){
            $state.r36_priority_statistics=Compare-R36Priority @($state.scans[80..103])
            Save-Summary
            Note 'R36 priority evidence complete; continuing all retained R35 regressions.'
        }
        if($state.scans.Count -eq 128){
            $state.priority_statistics=Compare-R35Priority @($state.scans[104..127]) $owned35
            Save-Summary
            Note 'R35 priority regression complete.'
        }
        Note "Scan $n complete: $([Math]::Round($entry.total_ms/1000.0,3))s engine time; skipped=$($entry.skipped_exists); groups=$($entry.groups); members=$($entry.members); parity passed."
        break
        }
    }
    $state.scans=@($state.scans | Sort-Object -Property sequence_index)
    Require ($state.scans.Count -eq 268 -and @($state.scans | Where-Object {$_.identity_reliability.unusable -ne 0}).Count -eq 0) 'R37 verified scan coverage incomplete.'
    Require ($state.retry_policy.retries_started -eq ($state.scans | Measure-Object -Property retry_count -Sum).Sum -and $state.retry_policy.retries_started -eq $state.retry_policy.failed_attempts.Count) 'R37 retry accounting incomplete.' 
    $fast=@($state.scans | Where-Object {$_.mode -eq 'fast'});$reference=@($state.scans | Where-Object {$_.mode -eq 'reference'})
    Require (($fast.Count -eq 2) -and ($reference.Count -eq 2)) 'Incomplete four-scan sequence.'
    $standard=@($state.scans | Where-Object {$_.mode -eq 'standard-idle'})
    $idle=@($state.scans | Where-Object {$_.mode -eq 'idle'})
    $tuned=@($state.scans | Where-Object {$_.mode -eq 'tuned-idle'})
    $chunk=@($state.scans | Where-Object {$_.mode -eq 'chunk-idle'})
    Require ($standard.Count -eq 2 -and $idle.Count -eq 6 -and $tuned.Count -eq 6 -and $chunk.Count -eq 6) 'Incomplete balanced ordinary-scan sequence.' 
    $pairRef=@($state.scans | Where-Object {$_.mode -eq 'pair-reference-idle'})
    $pairRows=@($state.scans | Where-Object {$_.mode -eq 'pair-idle'})
    Require ($pairRef.Count -eq 2 -and $pairRows.Count -eq 2) 'Incomplete R26 pair comparison.'
    $byMode=[ordered]@{}
    foreach($mode in @('reference','fast','standard-idle','idle','tuned-idle','chunk-idle','pair-reference-idle','pair-idle','r28-base-idle','r28-3x2-idle','r28-4x3-idle','r28-4x4-idle','r29-base-idle','r29-shadow-idle','r30-base-idle','r30-shadow-idle','r31-base-idle','r31-native-idle','r32-base-idle','r32-shadow-idle','r33-base-idle','r33-scheduled-idle','r34-baseline-idle','r34-b128-idle','r34-b256-idle','r34-attrs-idle','r35-baseline-idle','r35-exact-idle','r35-audit-idle','r36-baseline-idle','r36-5x2-idle','r36-6x2-idle','r38-baseline-idle','r38-audit-idle','r40-worker-base-idle','r40-worker-tuned-idle')){
        $rows=@($state.scans | Where-Object {$_.mode -eq $mode})
        $byMode[$mode]=[ordered]@{total=(Stats $rows 'total_ms');traversal=(Stats $rows 'traversal_ms');hardlinks=(Stats $rows 'hardlinks_ms');metadata=(Stats $rows 'metadata_ms');cache=(Stats $rows 'cache_total_ms')}
    }
    $gain=100.0*(1.0-$byMode['tuned-idle'].total.median_s/$byMode['idle'].total.median_s)
    $metaGain=100.0*(1.0-$byMode['tuned-idle'].metadata.median_s/$byMode['idle'].metadata.median_s)
    $workerBlocks=Compare-Blocks $state.scans 'tuned-idle' 'metadata_ms'
    $chunkBlocks=Compare-Blocks $state.scans 'chunk-idle' 'traversal_ms'
    $chunkGain=100.0*(1.0-$byMode['chunk-idle'].total.median_s/$byMode['idle'].total.median_s)
    $chunkTraversalGain=100.0*(1.0-$byMode['chunk-idle'].traversal.median_s/$byMode['idle'].traversal.median_s)
    $recommend=if($workerBlocks.meets_review_gate -and $gain -ge 5 -and $metaGain -gt 0){'REVIEW_6x4_CANDIDATE'}else{'KEEP_4x2_DEFAULT'}
    $chunkRecommendation=if($chunkBlocks.meets_review_gate -and $chunkGain -ge 5 -and $chunkTraversalGain -gt 0){'REVIEW_SINGLE_CHUNK_CANDIDATE'}else{'KEEP_CHUNK_2_DEFAULT'}
    $pairGain=100.0*(1.0-$byMode['pair-idle'].total.median_s/$byMode['pair-reference-idle'].total.median_s)
    $hardGain=100.0*(1.0-$byMode['pair-idle'].hardlinks.median_s/$byMode['pair-reference-idle'].hardlinks.median_s)
    $allExercised=@($pairRows | Where-Object {$_.pair_successes -gt 0 -and $_.pair_fallbacks -eq 0}).Count -eq 2
    $pairRecommendation=if(-not $allExercised){'KEEP_DIRECTORY_NOT_FULLY_EXERCISED'}elseif($pairGain -ge 5 -and $hardGain -gt 0 -and ($pairRows | Measure-Object total_ms -Maximum).Maximum -lt ($pairRef | Measure-Object total_ms -Minimum).Minimum){'REVIEW_PAIR_CANDIDATE'}else{'KEEP_DIRECTORY_DEFAULT'}
    $independent=[ordered]@{}
    Require ($byMode['r28-base-idle'].total.n -eq 8) 'R28 baseline count incomplete.'
    foreach($label in @('3x2','4x3','4x4')){
        $mode="r28-$label-idle";$profileSpec=Get-R28Workers $label
        Require ($byMode[$mode].total.n -eq 8) 'R28 candidate count incomplete.'
        $matched=Compare-R28Blocks $state.scans $mode $profileSpec.stage
        $stageKey=if($label -eq '3x2'){'traversal'}else{'hardlinks'}
        $totalGain=100.0*(1.0-$byMode[$mode].total.median_s/$byMode['r28-base-idle'].total.median_s)
        $stageGain=100.0*(1.0-$byMode[$mode][$stageKey].median_s/$byMode['r28-base-idle'][$stageKey].median_s)
        $decision=if($matched.meets_review_gate -and $totalGain -ge 5 -and $stageGain -gt 0){"REVIEW_${label}_CANDIDATE"}else{'KEEP_4x2_DEFAULT'}
        $independent[$label]=[ordered]@{traversal_workers=$profileSpec.traversal;hardlink_workers=$profileSpec.hardlinks;stage=$stageKey;overall_median_gain_pct=[Math]::Round($totalGain,2);stage_median_gain_pct=[Math]::Round($stageGain,2);matched=$matched;recommendation=$decision}
    }
    $shadowRows=@($state.scans | Where-Object {$_.mode -eq 'r29-shadow-idle'})
    Require ($shadowRows.Count -eq 4 -and $byMode['r29-base-idle'].total.n -eq 4) 'R29 balanced sequence incomplete.'
    $allMatch=@($shadowRows | Where-Object {$_.identity_shadow.all_match}).Count -eq 4
    $matchedPairs=@()
    for($k=60;$k -lt 68;$k+=2){
        $pair=@($state.scans[$k],$state.scans[$k+1])
        $base=@($pair | Where-Object {$_.mode -eq 'r29-base-idle'})[0]
        $candidate=@($pair | Where-Object {$_.mode -eq 'r29-shadow-idle'})[0]
        $matchedPairs+=[pscustomobject]@{base_ms=$base.total_ms;shadow_ms=$candidate.total_ms;overhead_pct=[Math]::Round(100.0*($candidate.total_ms/[double]$base.total_ms-1),2)}
    }
    $shadowStats=[ordered]@{all_candidate_metadata_matches=$allMatch;shadow_scans=$shadowRows.Count;matched_pairs=$matchedPairs;median_overhead_pct=[Math]::Round(100.0*($byMode['r29-shadow-idle'].total.median_s/$byMode['r29-base-idle'].total.median_s-1),2);recommendation=$(if($allMatch){'REVIEW_TRAVERSAL_FEASIBILITY_ONLY'}else{'KEEP_SEPARATE_ENUMERATIONS'});identity_reuse_enabled=$false;additional_native_queries=0}
    $traversalRows=@($state.scans | Where-Object {$_.mode -eq 'r30-shadow-idle'})
    Require ($traversalRows.Count -eq 4 -and $byMode['r30-base-idle'].total.n -eq 4) 'R30 balanced sequence incomplete.'
    $r30Pairs=@()
    for($k=68;$k -lt 76;$k+=2){
        $pair=@($state.scans[$k],$state.scans[$k+1])
        $base=@($pair | Where-Object {$_.mode -eq 'r30-base-idle'})[0]
        $candidate=@($pair | Where-Object {$_.mode -eq 'r30-shadow-idle'})[0]
        $r30Pairs+=[pscustomobject]@{base_ms=$base.total_ms;shadow_ms=$candidate.total_ms;overhead_pct=[Math]::Round(100.0*($candidate.total_ms/[double]$base.total_ms-1),2);base_standard_listing_cumulative_ms=$base.read_dir_cumulative_ms;shadow_native_listing_cumulative_ms=$candidate.traversal_shadow.native_ns/1000000.0;identity_matches=$candidate.traversal_shadow.identity_matched}
    }
    $r30Match=@($traversalRows | Where-Object {$_.traversal_shadow.all_match}).Count -eq 4
    $r30Stats=[ordered]@{all_shadow_matches=$r30Match;shadow_scans=4;matched_pairs=$r30Pairs;median_overhead_pct=[Math]::Round(100.0*($byMode['r30-shadow-idle'].total.median_s/$byMode['r30-base-idle'].total.median_s-1),2);recommendation=$(if($r30Match){'REVIEW_FUSED_CANDIDATE_NOT_REUSE'}else{'KEEP_STANDARD_AND_INVESTIGATE_FALLBACKS'});identity_reuse_enabled=$false;native_traversal_enabled=$false}
    $r31Rows=@($state.scans | Where-Object {$_.mode -eq 'r31-native-idle'})
    Require ($r31Rows.Count -eq 6 -and $byMode['r31-base-idle'].total.n -eq 6) 'R31 matched sequence incomplete.'
    $r31Pairs=@()
    for($k=76;$k -lt 88;$k+=2){
        $pair=@($state.scans[$k],$state.scans[$k+1])
        $base=@($pair | Where-Object {$_.mode -eq 'r31-base-idle'})
        $candidate=@($pair | Where-Object {$_.mode -eq 'r31-native-idle'})
        Require ($base.Count -eq 1 -and $candidate.Count -eq 1 -and $base[0].total_ms -gt 0 -and $base[0].traversal_ms -gt 0) 'Invalid R31 matched pair.'
        $a=$base[0];$b=$candidate[0]
        $r31Pairs+=[pscustomobject]@{base_ms=$a.total_ms;native_ms=$b.total_ms;base_traversal_ms=$a.traversal_ms;native_traversal_ms=$b.traversal_ms;gain_pct=100.0*(1.0-$b.total_ms/[double]$a.total_ms);traversal_gain_pct=100.0*(1.0-$b.traversal_ms/[double]$a.traversal_ms);coverage_pct=$b.native_traversal.coverage_pct;native_dirs=$b.native_traversal.native_dirs;standard_dirs=$b.native_traversal.standard_dirs;identity_queries=$b.identity_queries}
    }
    $gate=Compare-R31Pairs $r31Pairs
    $overall=100.0*(1.0-$byMode['r31-native-idle'].total.median_s/$byMode['r31-base-idle'].total.median_s)
    $stageGain=100.0*(1.0-$byMode['r31-native-idle'].traversal.median_s/$byMode['r31-base-idle'].traversal.median_s)
    $r31Stats=[ordered]@{matched_pairs=$r31Pairs;matched=$gate;overall_median_gain_pct=[Math]::Round($overall,2);traversal_median_gain_pct=[Math]::Round($stageGain,2);recommendation=$(if($gate.meets_review_gate -and $overall -ge 5 -and $stageGain -gt 0){'REVIEW_NATIVE_TRAVERSAL_CANDIDATE'}else{'KEEP_STANDARD_TRAVERSAL'});identity_reuse_enabled=$false;automatic_rollout=$false}
    $r32Rows=@($state.scans | Where-Object {$_.mode -eq 'r32-shadow-idle'})
    Require ($r32Rows.Count -eq 4 -and $byMode['r32-base-idle'].total.n -eq 4) 'R32 matched sequence incomplete.'
    $r32Pairs=@()
    for($k=88;$k -lt 96;$k+=2){
        $pair=@($state.scans[$k],$state.scans[$k+1])
        $a=@($pair | Where-Object {$_.mode -eq 'r32-base-idle'})
        $b=@($pair | Where-Object {$_.mode -eq 'r32-shadow-idle'})
        Require ($a.Count -eq 1 -and $b.Count -eq 1 -and $a[0].total_ms -gt 0) 'Invalid R32 matched pair.'
        $r32Pairs+=[pscustomobject]@{base_ms=$a[0].total_ms;shadow_ms=$b[0].total_ms;overhead_pct=100.0*($b[0].total_ms/[double]$a[0].total_ms-1);queries=$b[0].freshness_shadow.queries;equal=$b[0].freshness_shadow.equal;false_unchanged=$b[0].freshness_shadow.false_unchanged;potential_cumulative_ms=($b[0].freshness_shadow.hypothetical_cumulative_ns/1000000.0)}
    }
    $bad=($r32Rows | ForEach-Object {$_.freshness_shadow.false_unchanged} | Measure-Object -Sum).Sum
    $coverage=($r32Rows | ForEach-Object {$_.freshness_shadow.equal_coverage_pct} | Measure-Object -Minimum).Minimum
    $r32Stats=[ordered]@{matched_pairs=$r32Pairs;false_unchanged=$bad;minimum_equal_coverage_pct=$coverage;median_overhead_pct=[Math]::Round(100.0*($byMode['r32-shadow-idle'].total.median_s/$byMode['r32-base-idle'].total.median_s-1),2);recommendation=$(if($bad -gt 0){'REJECT_DIRECTORY_TOKEN_AS_REUSE_GUARD'}else{'KEEP_INDEPENDENT_FRESHNESS_NOT_PROVEN'});identity_reuse_enabled=$false;automatic_rollout=$false}
    $r33Rows=@($state.scans | Where-Object {$_.mode -eq 'r33-scheduled-idle'})
    Require ($r33Rows.Count -eq 6 -and $byMode['r33-base-idle'].total.n -eq 6) 'R33 matched sequence incomplete.'
    $r33Pairs=@()
    for($k=96;$k -lt 108;$k+=2){
        $pair=@($state.scans[$k],$state.scans[$k+1])
        $base=@($pair | Where-Object {$_.mode -eq 'r33-base-idle'})
        $candidate=@($pair | Where-Object {$_.mode -eq 'r33-scheduled-idle'})
        Require ($base.Count -eq 1 -and $candidate.Count -eq 1 -and $base[0].total_ms -gt 0 -and $base[0].hardlinks_ms -gt 0) 'Invalid R33 matched pair.'
        $a=$base[0];$b=$candidate[0]
        Require ($a.identity_queries -eq $b.identity_queries -and $a.singleton_direct_files -eq $b.singleton_direct_files -and $a.per_file_fallbacks -eq $b.per_file_fallbacks -and $a.shared_identity_hits -eq $b.shared_identity_hits) 'R33 changed required identity work.'
        $r33Pairs+=[pscustomobject]@{base_ms=$a.total_ms;scheduled_ms=$b.total_ms;base_hardlinks_ms=$a.hardlinks_ms;scheduled_hardlinks_ms=$b.hardlinks_ms;gain_pct=100.0*(1.0-$b.total_ms/[double]$a.total_ms);hardlink_gain_pct=100.0*(1.0-$b.hardlinks_ms/[double]$a.hardlinks_ms);dir_queries=$b.directory_schedule.dir_queries;singleton_queries=$b.directory_schedule.singleton_queries;prefetch_wall_ms=$b.directory_schedule.prefetch_wall_ns/1000000.0;extra_direct_calls=$b.directory_schedule.extra_direct_calls}
    }
    $r33Gate=Compare-R33Pairs $r33Pairs
    $r33Gain=100.0*(1.0-$byMode['r33-scheduled-idle'].total.median_s/$byMode['r33-base-idle'].total.median_s)
    $r33Hard=100.0*(1.0-$byMode['r33-scheduled-idle'].hardlinks.median_s/$byMode['r33-base-idle'].hardlinks.median_s)
    $r33Stats=[ordered]@{matched_pairs=$r33Pairs;matched=$r33Gate;overall_median_gain_pct=[Math]::Round($r33Gain,2);hardlink_median_gain_pct=[Math]::Round($r33Hard,2);recommendation=$(if($r33Gate.meets_review_gate -and $r33Gain -ge 5 -and $r33Hard -gt 0){'REVIEW_DIRECTORY_SCHEDULER_CANDIDATE'}else{'KEEP_SIZE_GROUP_SCHEDULER'});identity_reuse_enabled=$false;automatic_rollout=$false}
    $r25Gain=$gain
    $r34Stats=[ordered]@{buffers=[ordered]@{};attribute_shadow=$null;automatic_rollout=$false;identity_reuse_enabled=$false}
    foreach($label in @('b128','b256','attrs')){
        $r34Mode="r34-$label-idle"
        Require ($byMode['r34-baseline-idle'].total.n -eq 8 -and $byMode[$r34Mode].total.n -eq 8) 'R34 matched sequence incomplete.'
        $r34Pairs=@()
        for($k=108;$k -lt 140;$k+=4){
            $block=@($state.scans[$k],$state.scans[$k+1],$state.scans[$k+2],$state.scans[$k+3])
            $base=@($block | Where-Object {$_.mode -eq 'r34-baseline-idle'})
            $candidate=@($block | Where-Object {$_.mode -eq $r34Mode})
            Require ($base.Count -eq 1 -and $candidate.Count -eq 1 -and $base[0].total_ms -gt 0 -and $base[0].hardlinks_ms -gt 0) 'Invalid R34 matched block.'
            $a=$base[0];$b=$candidate[0];$ad=$a.query_profile.directory;$bd=$b.query_profile.directory;$bs=$b.query_profile.singleton
            Require ($a.identity_queries -eq $b.identity_queries -and $a.singleton_direct_files -eq $b.singleton_direct_files -and $a.per_file_fallbacks -eq $b.per_file_fallbacks -and $a.shared_identity_hits -eq $b.shared_identity_hits -and $ad.batch_calls -gt 0) 'R34 changed required identity work.'
            if($bd.retries -eq 0){Require ($ad.entries -eq $bd.entries) 'R34 complete directory entry coverage differs.'}
            $r34Pairs+=[pscustomobject]@{base_ms=$a.total_ms;candidate_ms=$b.total_ms;base_hardlinks_ms=$a.hardlinks_ms;candidate_hardlinks_ms=$b.hardlinks_ms;gain_pct=100.0*(1.0-$b.total_ms/[double]$a.total_ms);hardlink_gain_pct=100.0*(1.0-$b.hardlinks_ms/[double]$a.hardlinks_ms);base_batches=$ad.batch_calls;candidate_batches=$bd.batch_calls+$bd.retry_batch_calls;batch_gain_pct=100.0*(1.0-($bd.batch_calls+$bd.retry_batch_calls)/[double]$ad.batch_calls);retries=$bd.retries;base_open_ns=$ad.open_ns;candidate_open_ns=$bd.open_ns;base_info_ns=$ad.info_ns;candidate_info_ns=$bd.info_ns;base_query_ns=$ad.batch_ns;candidate_query_ns=$bd.batch_ns;legacy_ns=$bs.legacy_ns;attr_ns=$bs.attr_ns;attr_calls=$bs.attr_calls;attr_matches=$bs.attr_matches;attr_mismatches=$bs.attr_mismatches;attr_unknown=$bs.attr_unknown}
        }
        if($label -eq 'attrs'){
            $attrCalls=($r34Pairs | Measure-Object -Property attr_calls -Sum).Sum
            $attrMatches=($r34Pairs | Measure-Object -Property attr_matches -Sum).Sum
            $attrMismatches=($r34Pairs | Measure-Object -Property attr_mismatches -Sum).Sum
            $attrUnknown=($r34Pairs | Measure-Object -Property attr_unknown -Sum).Sum
            $legacyNs=($r34Pairs | Measure-Object -Property legacy_ns -Sum).Sum;$attrNs=($r34Pairs | Measure-Object -Property attr_ns -Sum).Sum
            Require ($attrCalls -gt 0 -and $legacyNs -gt 0 -and $attrMatches+$attrMismatches+$attrUnknown -eq $attrCalls) 'R34 attribute shadow incomplete.'
            $gain=100.0*(1.0-$attrNs/[double]$legacyNs)
            $r34Stats.attribute_shadow=[ordered]@{matched_blocks=$r34Pairs;calls=$attrCalls;matches=$attrMatches;mismatches=$attrMismatches;unknown=$attrUnknown;legacy_total_ms=$legacyNs/1000000.0;attribute_total_ms=$attrNs/1000000.0;attribute_call_gain_pct=[Math]::Round($gain,2);recommendation=$(if($attrMismatches -gt 0 -or $attrUnknown -gt 0){'REJECT_METADATA_ONLY_IDENTITY'}elseif($gain -ge 5){'REVIEW_ATTRIBUTE_SHADOW_ONLY'}else{'KEEP_ORDINARY_FILE_OPEN'});attributes_used_for_results=$false;automatic_rollout=$false}
        }else{
            $gate=Compare-R34Blocks $r34Pairs
            $gain=100.0*(1.0-$byMode[$r34Mode].total.median_s/$byMode['r34-baseline-idle'].total.median_s)
            $hard=100.0*(1.0-$byMode[$r34Mode].hardlinks.median_s/$byMode['r34-baseline-idle'].hardlinks.median_s)
            $r34Stats.buffers[$label]=[ordered]@{buffer_bytes=(Get-R34Buffer $label);matched_blocks=$r34Pairs;matched=$gate;overall_median_gain_pct=[Math]::Round($gain,2);hardlink_median_gain_pct=[Math]::Round($hard,2);recommendation=$(if($gate.meets_review_gate -and $gain -ge 5 -and $hard -gt 0){"REVIEW_${label}_BUFFER_CANDIDATE"}else{'KEEP_64K_BUFFER'});automatic_rollout=$false}
        }
    }
    $state.r39_priority_statistics=Compare-R39Pairs @($state.scans[204..227]) $owned39 $state.retry_policy.timing_adoption_eligible
    $state.r40_priority_statistics=Compare-R40Workers @($state.scans[228..251]) $owned40 $state.retry_policy.timing_adoption_eligible
    $state.r41_priority_statistics=Compare-R41Cache @($state.scans[252..267]) $owned41 $state.retry_policy.timing_adoption_eligible
    $state.statistics=[ordered]@{cache_audit=$state.r41_priority_statistics;worker_review=$state.r40_priority_statistics;direct_pair=$state.r39_priority_statistics;prefix_audit=$state.r38_priority_statistics;traversal_concurrency=$state.r36_priority_statistics;singleton_access=$state.priority_statistics;query_efficiency=$r34Stats;directory_schedule=$r33Stats;freshness_shadow=$r32Stats;native_traversal=$r31Stats;traversal_shadow=$r30Stats;identity_shadow=$shadowStats;by_mode=$byMode;independent_workers=$independent;tuned_total_gain_pct=[Math]::Round($r25Gain,2);tuned_metadata_gain_pct=[Math]::Round($metaGain,2);worker_recommendation=$state.r40_priority_statistics.recommendation;legacy_worker_recommendation=$recommend;worker_blocks=$workerBlocks;chunk_total_gain_pct=[Math]::Round($chunkGain,2);chunk_traversal_gain_pct=[Math]::Round($chunkTraversalGain,2);chunk_blocks=$chunkBlocks;chunk_recommendation=$chunkRecommendation;pair_total_gain_pct=[Math]::Round($pairGain,2);pair_hardlink_gain_pct=[Math]::Round($hardGain,2);pair_recommendation=$pairRecommendation;automatic_rollout=$false}
    if(-not $state.retry_policy.timing_adoption_eligible){
        $state.r38_priority_statistics.meets_review_gate=$false
        $state.r38_priority_statistics.recommendation='RETRY_FREE_RUN_REQUIRED'
    }
    $state.statistics.timing_adoption_eligible=$state.retry_policy.timing_adoption_eligible
    $state.statistics.timing_note=if($state.retry_policy.timing_adoption_eligible){'Warm-up and all measurements succeeded on the first attempt.'}else{'Recovered scans are correctness-verified, but timing recommendations are advisory only; a retry-free run is required before adoption.'}
    $state.active_mode=$null;$state.active_attempt=$null;$state.diagnostic_lines=@()
    Require ($state.scratch_cache_retirement.completed_runs -eq $state.sequence.Count+1+[int]$state.warmup_recovery.confirmed) 'Rolling cache retirement accounting incomplete.'
    $state.status='PASS_268_RUNS_PARITY'
    Note 'All 268 measured scans completed with matching fingerprints. All experimental profiles remain opt-in.'
}catch{
    $state.status='STOPPED_OR_NOT_VERIFIED'
    $state.error=$_.Exception.Message;$state.error_location=Get-R34ErrorLocation $_
    Note ("STOPPED: "+$state.error)
}finally{
    $state.ended=(Get-Date).ToString('o')
    Save-Summary
    foreach($item in @(Get-ChildItem Env: | Where-Object {$_.Name -like 'KROKIET_*' -or $_.Name -in $envKeys})){Remove-Item "Env:$($item.Name)" -ErrorAction SilentlyContinue}
    foreach($key in $original.Keys){Set-Item "Env:$key" $original[$key]}
    Note "Report: $summaryPath"
}
if($state.status -ne 'PASS_268_RUNS_PARITY'){exit 1}
exit 0


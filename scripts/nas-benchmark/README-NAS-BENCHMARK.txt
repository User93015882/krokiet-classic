Krokiet Classic v2.6AL-R12-NAS: result-parity validation candidate
============================================================
Purpose: Evaluate faster hard-link identity lookups on the Synology SMB
share W:\Incoming. This is a controlled test, NOT a validated performance
improvement. The underlying scanner, BLAKE3 hash and checkpoint logic
remain unchanged from R9.

Extract ALL files from the inner krokiet-classic-release.zip into the
same directory. Do not overwrite your known-good Krokiet executable.

Run one of these .cmd launchers from the extracted folder:
  01-baseline.cmd                      Previous Windows identity behaviour.
  02-direct-file-identity.cmd          Skip known-failing initial identity API
                                       for W:\Incoming; use existing per-file
                                       Win32 fallback.
  03-directory-identity-experimental.cmd
                                       Reuse directory identity listings for
                                       W:\Incoming, falling back to per-file
                                       lookups where needed. Experimental.

TEST PROTOCOL (do not run builds in parallel):
1. Keep exactly the same W:\Incoming included path, exclusion rules, size
   limits, and Duplicate Files / Content (BLAKE3) method for each test.
2. Make a backup of any settings important to you. DO NOT select/delete/move
   duplicate results during comparison.
3. Close Krokiet completely between runs. Launch each candidate separately.
4. Note the BENCHMARK_START run_id and requested/configured mode in scan_stages.log.
   Cross-check NAS_BENCHMARK_CONFIG in krokiet.log and the Benchmark
   configuration line in last_scan_report.txt. The run ID is shared across
   logs from the same launcher session; restart launcher for each run.
   A label_matches=false line indicates a wrongly configured test.
5. Record scan total, CollectingFiles(Size), Duplicate(HidingHardLinks),
   duplicate file/group counts and warnings, using scan_stages.log,
   krokiet.log, and last_scan_report.txt. Note whether W: was accessible.
6. Repeat each mode at least three times, preferably in alternating order. NAS
   caching, other NAS workloads and Windows SMB cache affect timings.
7. All three modes must produce the same duplicate grouping and candidate
   counts. If different, discontinue the experimental mode immediately.
8. Do not treat a shorter scan or successful Windows CI build as proof that
   hardlink identity on Synology SMB is correct.

Current baseline from 2026-12-15: 89,074 files collected; 10,740 hardlink
candidates; hardlink stage ~301.5 seconds; total ~344.3 seconds.
These are reference measurements, not hard-coded expectations.

Safety:
- These launchers configure only process environment variables; they do
  not change or write anything to W:\Incoming.
- Krokiet itself still has move/delete actions; do NOT use those until
  cross-mode parity is confirmed.
- Identity optimisation is restricted to W:\Incoming. All other paths use
  original identity behaviour.
- Diagnostic logs remain in the normal Krokiet application log location.
- Do not use the executable directly to benchmark accelerated modes; use
  the launchers so the test settings are applied.
- Windows local NTFS hardlink identity parity is tested by CI. Synology SMB
  parity can only be established against real NAS data with the above tests.

R11 logging additions:
- Every benchmark launcher identifies baseline / direct / directory.
- Each launcher generates a unique run ID; do one scan per launch.
- stage log: BENCHMARK_START with run ID, mode, PID and active switches.
- last_scan_report.txt: benchmark configuration near the top.
- krokiet.log: NAS_BENCHMARK_CONFIG with requested vs effective mode,
  candidate counts and whether identity lookup roots matched actual paths.
- Logs never include NAS filenames or absolute folder paths in these markers.
- last_scan_report.txt is overwritten after each scan. Save it before the next.

R12 RESULT-PARITY VALIDATION (first priority)
- Run only 01-baseline.cmd and 03-directory-identity-experimental.cmd
  once each with identical W:\Incoming source and scan settings.
- R12 logs a BLAKE3 digest of the FINAL groups AND their exact file membership
  to krokiet.log (NAS_RESULT_PARITY) and append-only duplicate_parity.log.
- The digest includes paths internally but NO filenames or paths are printed.
- Both runs MUST have identical group count, group-member count AND digest.
- If they differ, STOP: directory identity is not yet approved.
- Upload duplicate_parity.log and krokiet.log together with the two saved
  last_scan_report.txt files. The log includes launcher mode and run_id.
- No deletion, moves or hardlink actions until equivalence is proven.
- No re-run of all nine performance benchmarks is required for parity.

R13 ONE-CLICK SMB FIXTURE CHECK
- Extract the entire inner release ZIP to a local Windows folder.
- Double-click R13-Test.cmd with W:\Incoming mapped and reachable.
- It runs the R13 Rust duplicate engine test executable without opening the GUI.
- Two temporary fixture directories are created under W:\Incoming in sequence,
  and TempDir cleanup removes only those freshly created child directories.
- The fixture contains separate identical files, same-size different-content
  files, and, if SMB permits creating one, a real Windows hard link.
- Both baseline and directory-identity modes are tested independently with
  cache disabled, followed by a second scan after a controlled content change.
- R13-results\R13-*.txt and .json provide full pass/fail and SKIP reporting.
- Hardlink unsupported by the SMB server = SKIPPED, NOT a hardlink test pass.
- This version DOES NOT disconnect the share, modify ACLs or deterministically
  trigger a mid-enumeration race: those conditions remain NOT_TESTED.
- Such destructive/fault-injection cases require a separate isolated SMB share
  and test account. Never use production share credentials for ACL sabotage.
- Keep R12/R11 as a fallback; do not delete any user duplicates based on tests.

R14 AUTOMATED RESILIENCE CHECKS (DISPOSABLE ONLY)
- Double-click R14-Test.cmd after extracting the entire release ZIP.
- The runner automatically creates and deletes only its temporary fixtures
  beneath W:\Incoming. No user-created test files or manual GUI scans required.
- Runs the R13 true-hardlink/no-cache checks plus three new checks in both
  baseline and directory modes: file removed after path discovery, parent
  directory renamed after path discovery, and delete/recreate between scans.
- R14-results contains time-stamped TXT and JSON status outputs.
- The file/parent failures are deterministic missing-path simulations, NOT
  a real SMB network disconnect or SMB ACL permission-denied condition.
- Real network disconnect, ACL denial and a mid-enumeration race remain
  NOT_TESTED; require controlled isolated share and test account.
- Do not disconnect W: or alter the real share's ACLs for these tests.
- R13 and R12 remain available as already tested fallback builds.

R15 CONTROLLED LOCALHOST SMB FAULT TEST (ADMIN APPROVAL REQUIRED)
- Extract the release ZIP and double-click R15-Test.cmd; accept the UAC prompt.
- Creates an isolated, uniquely named Windows TEMP SMB share for the current account.
- Does not touch W:, Synology shares, existing mappings or production file ACLs.
- Exercises SMB access, duplicate scanning, concurrent-write smoke, share permission
  block and unblock, share removal and recreation, and a recovery scan.
- Results go to R15-results as timestamped TXT and JSON. Check cleanup=PASS.
- Permission denial that cannot be enforced must be labelled NOT_EXERCISED.
- This does NOT validate scan-wide UI warnings for interruptions that occur
  exactly during directory enumeration; those cases remain NOT_TESTED.
- This is a test-only candidate, not permission to delete any duplicates.

R16 DETERMINISTIC MID-ENUMERATION FAULT TEST
- Run R16-Test.cmd from the extracted complete Windows release package.
- Accept UAC administrator approval only for creating/removing a unique
  localhost KrokietR16_* share under Windows TEMP.
- The R16-specific native FileIdBothDirectoryInfo pause gate is compiled
  ONLY into the Rust unit-test executable (cfg(test)); it is absent from GUI.
- A successful first Windows directory query writes a gate marker. While
  paused, the launcher removes its own SMB share, changes permission only
  on that share, or rewrites disposable files; it then resumes the query.
- A real kernel-query error must be observed for interruption tests to PASS.
  If Windows retains buffered data, the case is NOT_VERIFIED, not PASS.
- Concurrent mutation during enumeration is a smoke test, NOT a proof that
  results remain stable for a dataset being changed concurrently.
- R16-results includes a timestamped JSON summary and TXT logs. Check
  cleanup=PASS. A second initial report can appear after UAC delegation.
- No action changes any NAS share, mapped W: drive, or user-owned directory.
- R15 remains independently validated; never overwrite the known-good build.

R17 SAFE SYNOLOGY MAPPED-DRIVE ENUMERATION TEST
- W: MUST be mapped to exactly \\192.168.45.21\data. The launcher checks
  the Win32_LogicalDisk ProviderName and refuses unknown mappings.
- Double-click R17-Test.cmd; NO administrative credentials or UAC needed.
- A disposable W:\Krokiet_R17_Test_<random> folder is created automatically,
  filled with 1,000 disposable files (20 duplicate groups of 10 files and 800 unique files), and owned by a unique marker token.
- Rust test executable uses the R16 test-only native directory-query gate,
  pausing after the first successful GetFileInformationByHandleEx batch.
- While paused, the launcher removes one disposable test file, then in a
  second run rewrites 100 disposable files, and resumes enumeration.
- These tests establish safety under controlled data changes, not complete
  duplicate-result parity during concurrent writes.
- The production Synology share is NEVER disconnected, removed, renamed,
  reconfigured or permission-modified, and W:\Incoming is never touched.
- Cleanup verifies the exact mapped share, direct-child folder name, marker
  token and absence of unexpected contents before removing the test folder.
- Report files are saved next to launcher in R17-results. If cleanup cannot
  be verified, the script refuses deletion and reports manual review.
- This does NOT test share-level outage/ACL changes on the production NAS.

R18 EXACT FULL DUPLICATE-GROUP PARITY (REAL SYNOLOGY DATA SHARE)
- Double-click R18-Test.cmd from an extracted release; no UAC needed.
- Refuses W: unless it maps to exactly \\192.168.45.21\data.
- Creates its own W:\Krokiet_R18_Test_<random> child and ownership marker.
- Creates exactly 1,000 files, 20 known groups of 10 identical copies
  plus 800 same-size unique-content files. All are BLAKE3-hashed.
- Runs the actual DuplicateFinder with hash/BLAKE3, hard-link hiding
  enabled, disk hash cache disabled, first with baseline identity, then
  with opt-in directory identity, without modifying any fixture in between.
- Compares the canonical R12 BLAKE3 fingerprint of full group membership,
  group count 20, member count 200, extra duplicate copies 180, and
  cross-checks each known 10-file group against the fixture oracle.
- If any group membership differs, reports FAIL. No result file paths are
  disclosed in TXT/JSON, only aggregate counts and the canonical digest.
- Saves R18-results\R18-*.txt/.json and optional engine stdout/stderr.
- Cleanup rechecks the original W: mapping, exact directory identity,
  original ownership token and lack of unexpected files or directory
  links. Refuses uncertain cleanup and requests manual review instead.
- This test is a static-fixture result-equivalence check; no permission
  changes, share removal, race injection, changes to production files,
  or performance conclusions. Directory Identity remains opt-in.

R19 REAL-WORLD SYNOLOGY READ-ONLY BENCHMARK / RELEASE-CANDIDATE CHECK
- W: MUST map to exactly \\192.168.45.21\data, with W:\Incoming
  accessible as a folder. Otherwise R19 refuses to run.
- Double-click R19-Test.cmd from the extracted complete release package.
- R19 does NOT create test files, directories or shares on the NAS. It does
  NOT modify, remove, rename, move or write any files under W:\Incoming.
- Runs exactly six real DuplicateFinder BLAKE3 scans with cache disabled:
  baseline, directory, directory, baseline, baseline, directory.
- Independent scanner process for every run. Settings are applied by the
  PowerShell host BEFORE each process starts.
- Scan includes W:\Incoming recursively, with minimal size 0 and hard-link
  hiding enabled; user GUI-specific exclusions and settings may differ.
- For each run, records full canonical duplicate-group membership digest,
  group counts, member counts, additional copy counts, scan and wall times.
- Stops on any scan error or parity mismatch (including a changed dataset).
  A mismatch is NOT proof the optimiser is wrong if production files changed.
- Only reports median speedup after all SIX results match exactly.
  Do not extrapolate one benchmark to the general population of NAS devices.
- Reports: R19-results\R19-*.txt and .json, plus per-run stdout/stderr.
- The scanner writes logs and results only to local Windows paths. Do not
  run deletion/move tools or deliberately modify the dataset during R19.
- This is independent, read-only performance evidence, NOT automatic approval
  to enable the directory optimisation globally or permanently.

R20 CONTROLLED SYNOLOGY DEFAULT (GUI RELEASE CANDIDATE)
- Extract the entire release ZIP, keeping krokiet.exe and all .cmd/.ps1
  launchers together. Keep the known-good previous executable separately.
- Launch normal R20 use with R20-Launch.cmd. The Windows PowerShell wrapper
  checks that W: is a network drive mapped EXACTLY to \\192.168.45.21\data
  and W:\Incoming is accessible and not a reparse-point directory.
- ONLY when verified, the wrapper enables Directory Identity exclusively
  for W:\Incoming. Every other path uses original identity semantics.
- If the mapping/source cannot be verified, the wrapper launches the GUI
  in baseline mode instead. The wrapper does NOT change NAS settings.
- Emergency rollback: close Krokiet and run R20-Baseline.cmd to launch
  the exact same executable with all optimised roots disabled.
- To collect more granular traversal/identity diagnostics, run
  R20-Profile.cmd instead of the normal launcher. Diagnostic switches
  may add overhead; do NOT compare this run's timing to normal mode.
- Existing logs are written LOCALLY under
  %LOCALAPPDATA%\KrokietClassic\logs (scan_stages.log,
  last_scan_report.txt, krokiet.log and duplicate_parity.log).
- Krokiet GUI can move/delete files if the user selects those actions.
  During R20 validation: NEVER select delete, move, hardlink or cleanup.
- R20 does not change the engine's global/default behaviour: the
  verified NAS-specific default is the R20-Launch.cmd configuration.
  Launching krokiet.exe directly still uses the original default.
- R19 read-only benchmark (all 12 runs across two sessions) validated
  duplicate result equivalence for W:\Incoming with cache disabled and
  0-byte min size. GUI-specific exclusions/caching must be checked in
  R20 before any broader claim or irreversible file operation.


R21 CONTROLLED CACHE MAINTENANCE A/B PROFILE (EXPERIMENT, NOT DEFAULT)
- R20 run on 2026-12-24 consumed 60.55 seconds in weekly existence-check
  maintenance over 46,156 cached records. R21 tests existing V26X policy.
- Extract the entire inner release ZIP. Keep R20 build #285 separately.
- Launch R21-Fast.cmd from NORMAL Windows Explorer, not as administrator.
  Only W: mapped exactly to \\192.168.45.21\data and non-reparse W:\Incoming
  is accepted. If verification fails, the experiment refuses to run and
  writes the reason locally to R21-results.
- Both R21 launchers use the same Directory Identity mode and force the
  BLAKE3 cache cleanup path for one scan ONLY when the GUI's Delete
  automatically outdated cache entries option is enabled.
- Select W:\Incoming only; Duplicate Files / Content (BLAKE3), Use cache,
  Delete automatically outdated cache entries, and identical other settings.
  Do not select any deletion, move, hardlink or cleanup operations on results.
- R21-Fast.cmd skips existence probes for cached paths within W:\Incoming
  using existing V26X. Stale records may remain in the local cache.
  Actual cache hits still require the original scanned-path/size/time match.
- R21-Reference.cmd exercises ordinary existence-check cleanup. Run it
  AFTER Fast, with no source/dataset changes, and save the logs after each.
  Both modes may modify local hash-cache metadata, never NAS files.
- Both profiles leave the normal maintenance timestamp unchanged; the
  next regular cleanup still follows its prior schedule.
- Compare NAS_DIAG_R21 cache_profile forced=true and cache_result,
  stage timings, and full duplicate-group membership fingerprint. Results
  must match exactly before considering broader opt-in use.
- A single pair is diagnostic, not a robust speed claim. Repeat alternating
  orders only if the data stays static, keeping local cache effects in mind.
- R20-Launch.cmd, R20-Baseline.cmd and direct launch retain normal cache
  maintenance behaviour; experimental environment variables are reset by
  the R20 and R21 launchers. No automatic activation in standard use.
- No change to scanner, hashing, SQLite checkpoint or deletion algorithms.

R21A CACHE PATH SCOPE CORRECTION (R21 Fast run on 25 December 2026)
- R21 Fast was configured correctly, but both caches reported skipped_exists=0.
- R21A uses a component-safe Windows scope check for the verified mapped drive
  W:\Incoming, recognising drive/folder case variations and verbatim drive paths.
  UNC aliases, siblings, relative paths, other drives, and parent traversal are
  not accepted. No cache keys or hash decisions are changed.
- NAS_DIAG_R21A cache_scope reports exact and normalized matches, outside-scope
  records, skipped existence probes and whether Fast was actually exercised.
- If exercised=false, the test is not useful as a Fast performance comparison.
- Repeat R21-Fast.cmd only after Windows CI has passed. Do not run Reference
  until nonzero skips have been confirmed. The ordinary maintenance path and
  verified NAS launch safeguards remain intact.

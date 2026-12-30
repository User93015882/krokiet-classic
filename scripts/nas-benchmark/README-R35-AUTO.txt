Krokiet Classic R35 - singleton access experiment
================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk, retain the known-good build.
Close all Krokiet processes and retain the existing saved W:\Incoming
duplicate scan preset (BLAKE3, hide hardlinks and cache enabled).
Double-click R35-AutoTest.cmd ONCE. Do not interact with scan windows.
Allow roughly 160-185 minutes, depending on NAS load.
Upload R35-Auto-summary.json from the new R35-Auto-results directory.
If the suite stops, upload that summary anyway. Do not manually repeat scans.

275 invocations: 25 original safety scans, 80 persistent safety scans,
four owned SMB tests, one local access test, one warm-up, 164 timed scans.
All 240 earlier R34 invocations retained. R35's 24 measurements run FIRST
after warm-up in eight matched three-profile blocks, then all 140 previous
timed scans. The new priority results are saved before old timings begin.
A changed workload still stops the suite; it never treats a changed dataset
as a valid performance comparison. Please pause background writes into the
scan source during the benchmark, if possible.
R34a atomic report and R34b rolling owned-cache storage are retained.

R35 exact uses a fresh handle with all FILE_GENERIC_READ rights, normal
sharing, no final reparse-following. On error, reparse, directory or unusable
ID it uses the existing ordinary file open. Reduced-rights (read-data +
attributes and attributes-only) candidates are shadow measurements only.
Audit results always use the ordinary open. Existing directory buffer,
traversal, hardlink workers, and default behavior remain unchanged.
Permission tests operate solely on newly created owned local/NAS files;
attempt explicit read-data and read-EA denials, restore them and verify
cleanup. SMB ACL or reparse creation may be unsupported: report this as
unverified, not a pass for candidate adoption. Local NTFS read-data and
sharing denial must be proved. Review only if all safety and full-rights
audit checks pass, at least 7/8 block wins, >=5% paired and overall median
gain, positive hardlink gain, no fallback, and live SMB permission,
sharing and reparse evidence. No automatic rollout.

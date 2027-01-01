Krokiet Classic R39 - paired identity benchmarking and warm-up recovery
=====================================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk. Keep the verified R38 build.
Close all Krokiet processes. Keep the saved W:\Incoming duplicate scan
preset (BLAKE3, hide hardlinks, cache and recursive search enabled).
Double-click R39-AutoTest.cmd ONCE; do not interact with scan windows.
Upload R39-Auto-summary.json from the new R39-Auto-results directory,
including if the suite stops. No manual scans required.

347 base invocations: 118 safety invocations plus one warm-up and 228
measured scans. New real local and SMB fixture assertions exercise direct
pair identity, hardlinks and same-name replacement, plus missing-name
refusal. Existing R26 missing-file fallback remains tested. Twelve
alternating baseline/direct-pair timing blocks run first, then all 204
R38 timings. The production defaults and 64 KiB enumeration remain
unchanged. Pair review needs 10/12 wins, >=5% paired median whole-scan
gain, positive hardlink-stage gain, zero pair fallback in all 12
candidates, verified fixture and retry-free timings. No automatic rollout.

If a completed warm-up has narrow qualifying identity failures (up to
64 and <=1% of identities for missing paths; existing narrower transient
allowlist), wait 20s then 60s and retry from the original untouched
local seed. At most two warm-up restarts after failure, and four total warm-up invocations (including confirmation).
After recovery, require two independent clean scans with identical
fingerprint and traversal counts before accepting the seed. No retry for
permissions, invalid diagnostics, traversal failure or lost share mapping.
Failed logs and caches retained; no partial seed accepted. Recovered
timings remain advisory only. Up to eight existing measured retries
remain; those rules are unchanged. Compact packaging, rolling cache
retirement and Defender verification retained. Do not bypass a browser
download warning. Allow approximately four hours, potentially longer.

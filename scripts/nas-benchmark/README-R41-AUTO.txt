Krokiet Classic R41 - grouped cache existence audit
===================================================
Open W:\Incoming in normal Explorer first. Do NOT run as administrator.
Extract both ZIP layers to a local fixed disk. Keep the verified R40 build.
Close all Krokiet processes. Keep the saved W:\Incoming duplicate preset
(BLAKE3, hide hardlinks, cache and recursive search enabled).
Double-click R41-AutoTest.cmd ONCE; do not interact with scan windows.
Upload R41-Auto-summary.json from the new R41-Auto-results directory,
including if the suite stops. No manual scans required.

389 base invocations: 120 safety invocations, an automatic warm-up and
268 measured scans. Run 8 balanced baseline/audit full-cleanup pairs
first, then all 252 R40 measurements. Local and owned SMB fixture tests
cover existing/missing files, replacement, directory and case aliases,
unavailable parents and disagreement accounting. Previous actual
permission, reparse, interruption and recovery tests are retained.

In BOTH new measured profiles every original per-file existence check
remains authoritative. Capture bounded scoped observations. The audit
profile then performs one complete listing per eligible parent where
possible, with guarded ancestor checks, conservative unknown results
and exact filename comparison. Nothing from the audit changes cache
entries, hashes, maintenance markers, or duplicate results. No audit
is performed by the normal application or other benchmark profiles.
Bounds: 100,000 captured rows, 12,000 groups, 500,000 entries overall,
100,000 entries per directory, separately per legacy cache.

Report known coverage, false present/missing, unknown, overflow,
listing/guard/entry metadata requests, original cumulative probe
time, original filter wall time and extra candidate wall time.
A candidate is advisory only: compare at least 90% known coverage,
zero disagreement, no caps/errors, both caches in all eight pairs,
matching scope and membership, and fewer guard/list requests than
scoped existence checks. This is not a predicted speed-up: the
audit is serial, additional work after the authoritative parallel
filter, and client request counts are not SMB packet counts.
Keep the individual-existence implementation and 4x2 worker default.

R39 warm-up retry/confirmation, R37 measured-scan retry limits,
all R40 safety cases, compact packaging with a single fixture test
executable, rolling scratch cleanup and Defender verification remain.
Retried timing is advisory only. Failed attempt evidence retained;
production caches untouched. Do not bypass browser download warnings.
Allow several hours, potentially longer depending on NAS response.

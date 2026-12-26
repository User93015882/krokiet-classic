R23 production-cache candidate (Windows)
========================================
Extract the entire release archive onto a local fixed disk; close Krokiet.
Double-click R23-AutoTest.cmd normally (NOT Run as administrator).
W: must already point to \\192.168.45.21\data and W:\Incoming must be accessible.

Automatically performs 25 exact-membership fixture scans (including the R22
cases plus weekly idle, missing/expired/future/malformed full marker,
manual full cleanup, multiple-root fallback and cleanup-disabled checks).
The only NAS writes are in unique token-owned temporary R22-named test
folders. These are automatically removed after verified cleanup.
No real NAS disconnect is performed. No existing NAS files or original
configuration/cache are modified. Same-size change test changes mtime.

Only after the safety stage passes, an automatic read-only warm-up scan
refreshes an isolated cache copy, followed by four measured full-dataset scans:
Full, Fast, Fast, Full. They use a copy of the saved single-root
W:\Incoming BLAKE3 recursive preset. If the preset is not eligible, new hashes
are required after warm-up, or membership differs,
the benchmark stops rather than reporting an invalid warm-cache speedup.
Keep the dataset unchanged during the run. Close all other Krokiet windows.
Upload only R23-Auto-summary.json from the newly created R23-Auto-results folder.

After validation:
R23-FastNAS.cmd       explicit opt-in (eligible scoped weekly Fast cleanup)
R23-FullCleanup.cmd   explicit full cleanup on eligible cached duplicate scan
R23-Baseline.cmd      standard behavior (opt out)
krokiet.exe           unchanged standard cache policy by default

The engine independently checks mapping, single recursive selected path
inside W:\Incoming, BLAKE3 cache names, and no reference paths. It falls
back to standard behavior on unverified scope, or when cleanup is disabled.
A successful full cleanup must be recorded in the last 28 days; otherwise
the next eligible cache load uses full maintenance even if weekly cleanup
is not yet due. Fast skips only existence checks for cache rows within
the actual selected root; outside rows use normal checks. Reuse still
requires current scanned path, size and modified time. Full-marker updates
are deferred until a successful corresponding cache write. This is a
candidate: do not use the Fast launcher for everyday scans until the live
suite has passed and its results have been reviewed.

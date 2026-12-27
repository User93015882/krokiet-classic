R29 — read-only native directory metadata feasibility shadow
===========================================================
Extract the entire release onto a fixed local drive. Close Krokiet.
Double-click R29-AutoTest.cmd normally (NOT as administrator).
W:\Incoming must be the existing mapped Synology Data share; do not
remap or disconnect it during testing. Keep the known-good R28 release.
The runner will start and close all processes. Do not click scan buttons.

64 safety invocations: all 59 R28 cases plus shadow idle, weekly Fast,
manual Full, invalid opt-in and conflicting worker profile. The existing
multi-root refusal is also verified with R29 requested.
One automatic warm-up and 68 measured scans: all 60 R28 runs plus four
matched baseline/shadow pairs in alternating AB/BA order.
The same isolated seed is copied for each scan; free disk is checked.
Only disposable owned fixtures are written to the NAS, not production
files or caches. Actual NAS disconnection is NOT performed.

R29 matches size and whole-second LastWriteTime for same-size candidates
in directories already queried by the existing FileIdBothDirectoryInfo
hardlink lookup. It counts missing, mismatched and fully matched candidate
metadata, and refuses out-of-scope/invalid/conflicting opt-in. No paths or
file IDs are logged by R29. It does not change filtering, use stale IDs,
remove any query, or claim a speedup. The native identity results are
unchanged. Full traversal equivalence (including non-candidates, directories,
reparse handling and freshness between stages) is NOT yet proven.
An exact match supports further investigation only, never auto-rollout.
The R28 4/2 default remains unchanged.

At the end, upload ONLY R29-Auto-summary.json from the newly created
R29-Auto-results-* directory, including if the suite stopped.

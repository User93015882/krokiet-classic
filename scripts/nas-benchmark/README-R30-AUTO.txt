R30 - Native traversal equivalence (read-only shadow)
====================================================
Extract the complete release on a fixed local disk. Close Krokiet.
Double-click R30-AutoTest.cmd normally (NOT as administrator).
W:\Incoming must be the verified existing mapped Synology Data share.
Do not remap, disconnect, alter source files, or start another Krokiet.
Keep the known-good R29 executable separate.

69 safety invocations: all 64 R29 cases plus traversal-shadow Idle,
Fast, Full, invalid request and conflicting profile. Existing multi-root
refusal also includes R30. One automatic warm-up and 76 measured scans:
all 68 R29 timings plus 4 matched pairs of control and R30 shadow.
The test runner starts and closes Krokiet, isolates configuration and
cache snapshots, and checks exact duplicate membership and hash parity.

R30 uses the existing FileIdBothDirectoryInfo directory API as an
additional read-only query during standard traversal. For each directory,
it compares raw name/type membership, rejects reparse/unknown entries,
then independently applies the scan filters and compares selected
subdirectories and file sizes/whole-second timestamps. Matched snapshots
are retained in scan-local memory (bounded to 20,000 dirs / 200,000
entries). At the existing later hardlink query, native snapshots are
compared in full, including volume, directory ID, file IDs, sizes,
raw timestamps, names and attributes. No snapshot is reused to filter
files. R30 always returns the validated original traversal/identity result.
Missing, mismatched, unavailable, reparse or capacity-limited directories
are reported as fallbacks, not matches. A diagnostic fallback can coexist
with a successful safety/parity test and will block a fused candidate
recommendation. R29 and R30 opt-ins are tested separately.
Additional queries make R30 shadow scans slower; this is not a speedup
claim. Full native listings may be unsupported on some NAS directories.
The 4/2 worker default is unchanged. Real local symlink testing requires
Windows support; synthetic reparse and denied-entry handling is mandatory.
NAS disconnection or access-control modification is NOT performed.

On finish (including if stopped), upload ONLY R30-Auto-summary.json
from the new R30-Auto-results-* directory.

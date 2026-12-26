R26 sparse-directory identity candidate (Windows)
=================================================
Keep the validated R25 separately. Extract the complete R26 release to a
fixed local disk. Close Krokiet and double-click R26-AutoTest.cmd normally,
NOT as administrator. W: must map to \\192.168.45.21\data and W:\Incoming
must be accessible. Use the same saved single-root recursive BLAKE3 preset,
with cache, prehash, hide hard links and outdated-cache cleanup enabled.

ONE CLICK: 62 scan invocations
- 25 original safety scans, including multi-root scope refusal for both
  the R25 worker candidate and the new R26 pair candidate.
- 22 persistent-state safety scans: all 19 R25 cases and three new R26
  idle, weekly Fast and queued Full cases. Each new case also probes the
  real identity filter on two owned fixture files; compares IDs against a
  complete directory enumeration, checks once-per-parent reuse, and
  simulates an absent candidate to verify fallback and conservative retention.
- One unmeasured warm-up of the actual read-only duplicate scan.
- Four timed scheduled maintenance scans (Full, Fast, Fast, Full).
- Six timed ordinary scan comparisons (R25 worker-profile regression).
- Four additional ordinary scans: directory, pair, pair, directory (4/2
  workers on both sides).

All timed scans use identical isolated warm cache/config snapshots and a
fresh process. Real files are not modified; only newly owned fixture folders
receive test writes, and the exact manifests are verified before cleanup.
No actual physical NAS or W: disconnection or power loss is performed.
Exact BLAKE3 duplicate membership, candidate counts, identity accounting,
cache hits, maintenance markers and request acknowledgements are checked.
A genuine verification failure stops later phases. Keep source data stable
and avoid other Krokiet processes. Upload the one report even if stopped:
  R26-Auto-results-...\R26-Auto-summary.json

Profile
-------
R26-NAS.cmd: same verified identity strategy and 4 traversal/2 hard-link
workers as R25-NAS.cmd; uses saved R24 maintenance preferences.
R26-PairNAS.cmd: experimental and explicit opt-in. Only when the engine
verifies the selected single recursive duplicate root under W:\Incoming,
without reference paths, and existing directory/singleton identity mode
is active, it may resolve exactly two same-size candidates in a parent
using two read-attributes-only, non-reparse file handles. Both identities
must succeed and share a nonzero volume; otherwise query the full directory
using the exact old method. No partial pair is accepted. The scan-local
cache and existing per-size-group hard-link comparison remain unchanged.
No file IDs persist between scans. The old single-candidate path is unchanged.
R26-Baseline.cmd: explicit standard baseline override.

R26 records the native directory query count/latency, direct pair call
count/latency, pair attempts, successes/fallbacks, legacy direct fallback,
directory traversal calls and cumulative read latency. Pair successes must
account for the reduction in native queries versus the same dataset.
If the SMB server refuses the attribute-only handle or the profile is not
exercised, the report keeps the standard directory path; this is not a
verified speed-up. The candidate is recommended for REVIEW only when the
live fixture verifies identity equality, both measured runs exercise pair
mode with no pair fallback, both beat both matched baseline scans, the total
median improves at least 5%, and the hard-link stage median improves.
Two timings per mode are exploratory. No automatic rollout. Windows CI
also tests real hard links and separate equal-content files on the local disk.

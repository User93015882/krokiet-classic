R27 traversal scheduling and exact latency diagnostics (Windows)
===============================================================
Keep the validated R26 separately. Extract the complete release onto a
fixed local disk. Close Krokiet and double-click R27-AutoTest.cmd normally,
NOT as administrator. W: must map to \\192.168.45.21\data and W:\Incoming
must be accessible. As before, use the saved single-root recursive BLAKE3
preset with prehash, cache, hide hard links and outdated-cache cleanup.

ONE CLICK: 79 scan invocations
- 25 original safety invocations, including controlled source/fault cases
  and refusing the new scheduler on a multi-root scan.
- 25 persistent-state safety invocations (all 22 R26 cases plus the new
  chunk=1 scheduler with idle, weekly Fast and manually queued Full).
- One unmeasured warm-up of the actual read-only duplicate scan.
- Four timed maintenance scans: Full, Fast, Fast, Full.
- Two timed ordinary Standard scans, before and after the balanced blocks.
- 18 timed ordinary Fast-idle scans, six three-way blocks, each of the six
  possible orders of A/B/C once:
    A: 4 traversal / 2 hard-link workers, Rayon max chunk 2 (default)
    B: 6 traversal / 4 hard-link workers, max chunk 2 (R25 candidate)
    C: 4 traversal / 2 hard-link workers, max chunk 1 (R27 candidate)
- Four timed R26 pair identity regression scans (directory, pair, pair,
  directory); these use 4/2 workers and max chunk 2.

All measured runs start fresh and copy the same warmed BLAKE3 caches
and saved preset to isolated local state; all use the same R27 profiler.
Live NAS data is read-only; only owned disposable fixture folders are
written and verified before cleanup. Production cache/config is untouched.
No physical NAS outage or power loss is performed. Test only when the source
is stable; avoid concurrent Krokiet scans or large NAS transfers. Fail closed
on result fingerprint, counts, new hashes, maintenance or diagnostic mismatch.
Upload this one report, even if stopped:
  R27-Auto-results-...\R27-Auto-summary.json

R27 profiles every standard directory listing (including collecting the
iterator), full per-directory task time, and breadth-first scheduling wave.
Histograms: <1, <5, <20, <100, <500, <2000, >=2000 milliseconds.
Wave report: directory count, wave count, largest frontier, longest wave,
time in waves narrower than the worker pool, approximate pool task
occupancy (summed task time / wave wall time / workers). Cumulative times
are not elapsed scan time. Occupancy does not measure CPU utilisation.
No directory names logged by these diagnostics; no additional filesystem
operations; overhead is identical in all timed profiles.

R27-NAS.cmd retains R26's production default: 4/2 workers, directory
identity, max scheduling chunk 2, saved R24 maintenance preference.
R27-ChunkNAS.cmd is experimental: max chunk 1, only for the same verified
single recursive NAS duplicate scope. It does not change the existing
breadth-first wave barrier, folder filtering, exclusion handling, file
metadata retrieval, hardlink identity, hashing or caching. Scope refusal
runs max chunk 2. R27-PairNAS.cmd remains explicit R26 opt-in.
R27-Baseline.cmd is the standard override.

Recommendations are review-only. Each new candidate needs >=5/6 matched
block wins, >=5% median matched gain (total), positive median matched
relevant stage gain, >=5% overall median gain and positive overall relevant
stage gain. No automatic rollout. The prior R26 pair gate remains intact.
This is an exploratory benchmark, not proof of speed on every NAS.

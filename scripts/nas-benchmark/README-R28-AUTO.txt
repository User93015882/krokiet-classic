R28 independent NAS worker profiles (Windows)
============================================
Keep the validated R27 release separately. Extract the entire R28 release to
a fixed local disk with adequate space. Close all Krokiet processes. Launch
R28-AutoTest.cmd normally, NOT as administrator. W: must be mapped to
\\192.168.45.21\data and W:\Incoming accessible. Keep the existing saved
single-root recursive BLAKE3 duplicate preset with prehash, cache,
hide hardlinks and outdated-cache cleanup enabled.

ONE CLICK: 120 invocations
- 25 original safety invocations (including multi-root refusal for R28).
- 34 persistent-state safety invocations: all 25 R27 cases, then each
  independent profile's idle, weekly Fast and manual Full cases (9).
- One automatic warm-up of the live read-only scan.
- All 28 timed R27 regression scans in their original order.
- 32 extra ordinary Fast-idle scans in eight matched four-way blocks:
    baseline 4 traversal / 2 hardlink workers
    candidate 3 traversal / 2 hardlink workers
    candidate 4 traversal / 3 hardlink workers
    candidate 4 traversal / 4 hardlink workers
  The two Williams-balanced cycles put each profile in every block position
  twice and each ordered within-block adjacent pair twice. New comparisons
  use only the eight matched R28 baseline observations, not R27 historical
  timings. The original R27 scheduling/pair comparisons remain separate.

Every timed run uses a fresh process and an identical isolated warm cache
and saved preset. The original live files and production cache/config are
not changed. Only owned disposable fixture folders receive writes; their
manifests and cleanup are verified. Physical NAS disconnection or power loss
is not performed. Test while the source is stable and avoid other NAS tasks.
All previous BLAKE3 exact duplicate membership, zero new hashes, candidate,
identity, cache and scope checks remain. The runner also checks requested AND
effective worker counts and the R27 exact traversal diagnostics; it stops on
validation failure. A timing or recommendation not meeting the performance
gate is not a safety failure. Upload this one report even on failure:
  R28-Auto-results-...\R28-Auto-summary.json

R28 requires >=7/8 matched block wins, >=5% median matched total gain and
positive median gain in the changed stage, plus >=5% overall total median
gain and positive changed-stage overall median gain. A qualifying candidate
is recommended for REVIEW only. No automatic rollout or combination of
multiple experimental optimisations.

R28-NAS.cmd retains production default 4/2 workers, directory identity and
chunk=2. R28-3x2-NAS.cmd, R28-4x3-NAS.cmd and R28-4x4-NAS.cmd explicitly opt in
to the corresponding bounded worker profile. These use exactly the same
verified NAS scope as R25, and change only the pool sizes; out-of-scope,
invalid or conflicting worker-profile requests fall back to 4/2.
R28-Baseline.cmd remains standard override; R28-ChunkNAS.cmd and
R28-PairNAS.cmd retain the older opt-in experiments.
All timed profiles use the same exact R27 profiling. Approximate pool task
occupancy is not CPU usage; parallel cumulative times can exceed wall time.

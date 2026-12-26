R25 NAS metadata-worker tuning candidate (Windows)
=================================================
Keep R24 separately. Extract the complete R25 release to a fixed local disk.
Close Krokiet; double-click R25-AutoTest.cmd normally (not as administrator).
W: must already map to \\192.168.45.21\data, and W:\Incoming must be available.
The saved default preset must be single-root recursive Content / BLAKE3,
prehash, cache, automatic outdated-cache cleanup and hide hard links enabled.

ONE CLICK: 55 scan invocations
- 25 existing R23 regression scans; multi-root scope fallback explicitly
  requests 6x4 and must actually use 4x2.
- 19 R24 persistent-state safety scans, including the original two controlled
  interruptions, and three tuned fixture scans (idle, weekly Fast, queued Full).
- One unmeasured warm-up on the actual read-only selected dataset.
- Ten measured scans: Full/Fast/Fast/Full (maintenance due), then
  Standard idle / Fast idle / tuned Fast idle / tuned Fast idle /
  Fast idle / Standard idle (weekly and full markers not due).

All timings use fresh processes and identical cloned warm-cache and config
snapshots. No production settings or cache files are modified. Only new,
owned fixture folders receive test writes; cleanup verifies their contents.
There is no physical NAS disconnect or power loss. The full-dataset scans
are read-only, with cache writes confined to local result folders.
The exact BLAKE3 group membership must match on every completed scan.
The runner checks worker counts, read/identity diagnostics, cache accounting,
weekly and full records and pending full-request acknowledgements.
A failure stops subsequent phases. Upload the single report (pass or fail):
R25-Auto-results-...\R25-Auto-summary.json
Avoid modifying the dataset or running other Krokiet processes during tests.

Worker profiles
---------------
R25-NAS.cmd: verified directory identity and the unchanged R24 persistent
maintenance preference; 4 traversal / 2 hard-link workers.
R25-TunedNAS.cmd: same behaviour, explicit candidate 6 / 4 workers only
when the engine verifies a single recursive duplicate-scan root under
W:\Incoming on the expected mapping with no reference paths.
R25-Baseline.cmd: explicit standard baseline; no Fast cache skipping.
The candidate does not change hashing, identity resolution, cache matching,
maintenance cadence or cancellation/commit behaviour. It does not use a
higher global hash thread count. If scope fails, existing worker counts
are used. The profile is not automatically applied after tests.
Report recommends review only if both tuned daily timings beat both
default daily timings, the total median improves by at least 5%, and
the combined traversal/hard-link median improves. Two samples per mode
are an exploratory comparison, not a universal performance guarantee.

The existing R24 settings controls and one-shot full request remain.
Ordinary Krokiet launches retain standard worker configuration.
Build and synthetic parser tests are not proof of real NAS runtime parity.
